import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { CompanyVerification, Prisma } from '../generated/prisma/client';
import { Database } from '../database';
import { digest, fail, parse, token, uuid } from '../identity/security';

import { note, rights, sha256 } from './startup-publication-rights';
import { applyV2, prepareV2, v2Manifest, withdrawV2 } from './startup-publication-v2';

const company = z.strictObject({
  id: uuid, revision: z.number().int().positive(), sectorId: z.enum(['SEC-01']),
  rights, privacy: z.literal('publicExporterOnly'),
});
const product = z.strictObject({
  slug: z.enum(['alfalfa', 'maize', 'soybean-meal']),
  nameAr: z.string().trim().min(1).max(200),
  nameEn: z.string().trim().min(1).max(200),
  rights,
});
const manifest = z.strictObject({
  batchId: uuid, companies: z.array(company).min(1).max(8), products: z.array(product).max(3),
  countryRights: rights,
}).refine(value => new Set(value.companies.map(row => row.id)).size === value.companies.length &&
  new Set(value.products.map(row => row.slug)).size === value.products.length);
const command = z.discriminatedUnion('action', [
  z.strictObject({ action: z.literal('preview'), accessToken: token, manifest: z.union([manifest, v2Manifest]) }),
  z.strictObject({ action: z.literal('publish'), accessToken: token, manifest: z.union([manifest, v2Manifest]), approvalHash: sha256 }),
  z.strictObject({ action: z.literal('withdraw'), accessToken: token, approvalId: uuid, reason: note }),
]);

const allowedNames = new Set([
  'juhayna', 'beyti', 'faragalla', 'edita food industries', 'daltex corporation',
  'egast group', 'elwadi export co.', 'agro fresh',
]);
const actionPublished = 'startupOwnerPublished';
const actionWithdrawn = 'startupOwnerWithdrawn';
const policy = 'startup-owner-public-directory-v1';

const countrySelect = { code: true, nameAr: true, nameEn: true, published: true } as const;
const companySelect = {
  id: true, revision: true, countryCode: true, nameAr: true, nameEn: true, activityAr: true, activityEn: true,
  source: true, sourceReference: true, website: true, contactEmail: true, contactPhone: true,
  published: true, suspendedAt: true, reviewStatus: true,
  categories: { select: { id: true }, orderBy: { id: 'asc' } },
  sectors: { select: { id: true }, orderBy: { id: 'asc' } },
  products: { select: { id: true }, orderBy: { id: 'asc' } },
  _count: { select: { branches: true, claims: true, tradeEvidence: true, quoteInteractionReviews: true } },
  importerDisclosure: { select: { companyId: true } },
} satisfies Prisma.CompanySelect;

const withdrawalDetails = z.object({
  batchId: uuid, companies: z.array(z.object({ id: uuid })).min(1).max(8),
  products: z.array(z.object({ id: uuid })).max(3),
});

export async function ownerPublication(db: Database, ownerId: string, input: unknown) {
  const request = parse(command, input);
  return db.$transaction(async tx => {
    const now = new Date();
    // Serialize privileged actions and coordinate with password reset and the existing import lock.
    await tx.$queryRaw`SELECT id FROM "User" WHERE id=${ownerId}::uuid FOR UPDATE`;
    const session = await tx.session.findFirst({
      where: { userId: ownerId, accessHash: digest(request.accessToken), revokedAt: null,
        expiresAt: { gt: now }, accessExpiresAt: { gt: now },
        staffMfaAt: { gt: new Date(now.getTime() - 300_000), lte: now },
        user: { emailVerifiedAt: { not: null }, staffFactor: { is: { enabledAt: { not: null } } } } },
      select: { id: true, staffMfaAt: true },
    });
    if (!session?.staffMfaAt) fail(403, 'FRESH_OWNER_MFA_REQUIRED');
    const mfa = { sessionId: session.id, authenticatedAt: session.staffMfaAt.toISOString() };
    if (request.action !== 'preview' && await tx.billingAuditEvent.findFirst({
      where: { actorId: ownerId, action: { in: [actionPublished, actionWithdrawn] },
        details: { path: ['mfa', 'sessionId'], equals: session.id } }, select: { id: true },
    })) fail(409, 'OWNER_MFA_ALREADY_USED');

    if (request.action === 'withdraw') {
      const audit = await tx.billingAuditEvent.findFirst({
        where: { subject: request.approvalId, action: actionPublished, actorId: ownerId }, select: { details: true },
      });
      if (!audit) fail(404, 'OWNER_APPROVAL_NOT_FOUND');

      if (await tx.billingAuditEvent.findFirst({
        where: { subject: request.approvalId, action: actionWithdrawn }, select: { id: true },
      })) fail(409, 'OWNER_PUBLICATION_ALREADY_WITHDRAWN');
      if (audit.details && typeof audit.details === 'object' && !Array.isArray(audit.details) &&
          audit.details.policy === 'startup-owner-public-directory-v2') {
        return withdrawV2(tx, ownerId, request.approvalId, request.reason, mfa, now, audit.details);
      }
      const { batchId, companies, products } = parse(withdrawalDetails, audit.details);
      const companyIds = companies.map(row => row.id);
      const productIds = products.map(row => row.id);
      const before = {
        companies: (await tx.company.findMany({ where: { id: { in: companyIds }, importBatchId: batchId },
          select: { id: true, published: true, suspendedAt: true, revision: true } }))
          .map(row => ({ ...row, suspendedAt: row.suspendedAt?.toISOString() ?? null })),
        products: await tx.product.findMany({ where: { id: { in: productIds } }, select: { id: true, published: true } }),
      };
      await tx.company.updateMany({ where: { id: { in: companyIds }, importBatchId: batchId },
        data: { published: false, suspendedAt: now, revision: { increment: 1 } } });
      await tx.product.updateMany({ where: { id: { in: productIds } }, data: { published: false } });
      await tx.billingAuditEvent.create({ data: { actorId: ownerId, action: actionWithdrawn, subject: request.approvalId,
        details: { policy, mfa, reason: request.reason, batchId, before,
          after: { published: false, suspendedAt: now.toISOString(), companyIds, productIds } } } });
      return { approvalId: request.approvalId, companiesSuspended: before.companies.length, productsUnpublished: before.products.length };
    }

    const proposed = request.manifest;
    if ('version' in proposed) {
      const payload = await prepareV2(tx, proposed);
      const approvalHash = digest(JSON.stringify(payload));
      if (request.action === 'preview') return { approvalHash, payload };
      if (approvalHash !== request.approvalHash) fail(409, 'OWNER_APPROVAL_PAYLOAD_CHANGED');
      return applyV2(tx, ownerId, mfa, now, approvalHash, payload);
    }
    const batch = await tx.importBatch.findUnique({ where: { id: proposed.batchId },
      select: { id: true, status: true, allowPublication: true, organizationId: true, contentHash: true,
        createdCount: true, sourceReference: true, license: true } });
    if (!batch || batch.status !== 'applied' || batch.allowPublication ||
        batch.createdCount !== proposed.companies.length) fail(409, 'OWNER_BATCH_MUST_BE_COMPLETE_PRIVATE_DRAFT');
    await tx.$queryRaw`SELECT id FROM "Organization" WHERE id=${batch.organizationId}::uuid FOR UPDATE`;
    if (await tx.commercialProfile.findUnique({ where: { organizationId: batch.organizationId }, select: { role: true } })) {
      fail(409, 'OWNER_BATCH_REQUIRES_INFORMATIONAL_LISTINGS');
    }
    const country = await tx.country.findUnique({ where: { code: 'EG' }, select: countrySelect });
    const category = await tx.serviceCategory.findUnique({ where: { id: 'CAT-02' }, select: { published: true } });
    if (!country || !category?.published || !await tx.sector.count({ where: { id: 'SEC-01' } })) {
      fail(409, 'OWNER_REFERENCE_PREREQUISITE');
    }
    const rows = await tx.company.findMany({ where: { importBatchId: batch.id }, select: companySelect });
    const companies = proposed.companies.map(entry => {
      const row = rows.find(candidate => candidate.id === entry.id);
      if (!row || row.revision !== entry.revision || row.published || row.suspendedAt || row.countryCode !== 'EG' ||
          !allowedNames.has(row.nameEn.toLowerCase()) || row.contactEmail || row.contactPhone || row.importerDisclosure ||
          row.categories.some(item => item.id !== 'CAT-02') || row.sectors.some(item => item.id !== entry.sectorId) ||
          row.products.length || Object.values(row._count).some(count => count !== 0)) {
        fail(409, 'OWNER_COMPANY_NOT_ELIGIBLE');
      }
      return { entry, before: row, after: { published: true, categoryId: 'CAT-02', sectorId: entry.sectorId,
        reviewStatus: CompanyVerification.reviewed, publicSource: 'Index Logistics owner-approved business facts' } };
    });
    if (rows.length !== companies.length) fail(409, 'OWNER_BATCH_MUST_BE_COMPLETE_PRIVATE_DRAFT');
    if (await tx.product.count({ where: { slug: { in: proposed.products.map(row => row.slug) } } })) {
      fail(409, 'OWNER_PRODUCT_SLUG_EXISTS');
    }
    const payload = { policy, batch, companies, country: { before: country, published: true, rights: proposed.countryRights },
      products: proposed.products.map(row => ({ ...row, sectorId: 'SEC-01', published: true,
        source: 'Index Logistics owner-approved product reference', hsClassifications: [] as string[] })) };
    const approvalHash = digest(JSON.stringify(payload));
    if (request.action === 'preview') return { approvalHash, payload };
    if (approvalHash !== request.approvalHash) fail(409, 'OWNER_APPROVAL_PAYLOAD_CHANGED');

    const approvalId = randomUUID();
    await tx.country.update({ where: { code: 'EG' }, data: { published: true } });
    await tx.importBatch.update({ where: { id: batch.id }, data: { status: 'approved', allowPublication: true,
      reviewedAt: now, reviewedBy: ownerId, reviewReference: approvalId,
      reviewPublicSource: 'Index Logistics startup owner approval' } });
    for (const { entry, after } of companies) {
      await tx.company.update({ where: { id: entry.id, revision: entry.revision }, data: {
        published: true, reviewedBy: ownerId, reviewedAt: now, reviewStatus: after.reviewStatus,
        publicReviewReference: approvalId, source: after.publicSource,
        revision: { increment: 1 }, sectors: { set: [{ id: entry.sectorId }] }, categories: { set: [{ id: 'CAT-02' }] },
      } });
    }
    const products = [];
    for (const row of payload.products) {
      products.push(await tx.product.create({ data: {
        slug: row.slug, nameAr: row.nameAr, nameEn: row.nameEn, published: true, reviewedAt: now,
        source: row.source, sourceReference: row.rights.source, sectors: { connect: { id: row.sectorId } },
      }, select: { id: true, slug: true } }));
    }
    await tx.billingAuditEvent.create({ data: { actorId: ownerId, action: actionPublished, subject: approvalId,
      details: { policy, approvalHash, mfa, batchId: batch.id, payload, products,
        companies: companies.map(row => ({ id: row.entry.id })) } } });
    return { approvalId, approvalHash, companiesPublished: companies.length, productsPublished: products.length };
  }, { isolationLevel: 'Serializable', timeout: 15_000 });
}
