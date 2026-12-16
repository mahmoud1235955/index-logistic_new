import { countryCode, countryInput } from '../directory/directory-input';
import { privateReviewEnabled } from '../config';
import { companyInput } from '../directory/directory-input';
import { Injectable } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { z } from 'zod';
import { Database } from '../database';
import { Prisma, type ImportBatch } from '../generated/prisma/client';
import { DirectoryAccess, directoryWrite } from '../directory/manage-directory.controller';
import { fail, parse, uuid } from '../identity/security';
import { validateCompanies } from './company-mapping';
import { readImportFile } from './import-file';

const metadata = z.strictObject({
  source: z.string().trim().min(1).max(200),
  sourceReference: z.string().trim().min(1).max(300),
  license: z.string().trim().min(1).max(300),
  allowPublication: z.enum(['true', 'false']).transform(value => value === 'true'),
});
export const approveInput = z.strictObject({
  reference: z.string().trim().min(1).max(300),
  publicSource: z.string().trim().min(1).max(200),
});
const evidenceReference = z.string().trim().min(8).max(300);
const listingMapping = companyInput.pick({ categoryIds: true, sectorIds: true, productIds: true }).extend({
  reference: evidenceReference,
});
const reconcileInput = listingMapping.extend({
  organizationId: uuid,
  representationEvidenceId: uuid,
  roles: z.array(z.enum(['supplier', 'importer'])).min(1).max(2).refine(roles => new Set(roles).size === roles.length),
});
const rightsInput = z.strictObject({
  rows: z.array(z.strictObject({ companyId: uuid, reference: evidenceReference })).min(1).max(5000),
});
const independent = (batch: ImportBatch, reviewer: string) => {
  if (batch.createdBy === reviewer || batch.appliedBy === reviewer) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
};
const privateDraft = (batch: ImportBatch, reviewer: string) => {
  independent(batch, reviewer);
  if (batch.status !== 'applied' || batch.allowPublication) fail(409, 'IMPORT_NOT_PRIVATE_DRAFT');
};
const hash = (bytes: string | Buffer) => createHash('sha256').update(bytes).digest('hex');
const previewToken = (batch: ImportBatch, mapping: unknown) =>
  hash(JSON.stringify([batch.requestHash, Object.entries(mapping as Record<string, number>).sort()]));
const applyInput = z.strictObject({ previewToken: z.string().regex(/^[0-9a-f]{64}$/) });
type Tenant = { organizationId: string; userId: string };

function summary({ rows: _rows, requestHash: _requestHash, ...visible }: ImportBatch) {
  return visible;
}

@Injectable()
export class ImportsService {
  constructor(private readonly db: Database, private readonly access: DirectoryAccess) {}

  async upload(tenant: Tenant, key: unknown, file: Express.Multer.File | undefined, body: unknown) {
    const idempotencyKey = parse(uuid, key);
    const fields = parse(metadata, body);
    const imported = await readImportFile(file);
    const contentHash = hash(file!.buffer);
    const requestHash = hash(JSON.stringify([contentHash, imported.name, fields]));
    return this.write(tenant, async tx => {
      const previous = await tx.importBatch.findUnique({
        where: { organizationId_idempotencyKey: { organizationId: tenant.organizationId, idempotencyKey } },
      });
      if (previous) {
        if (previous.requestHash !== requestHash) fail(409, 'IDEMPOTENCY_CONFLICT');
        return summary(previous);
      }
      return summary(await tx.importBatch.create({ data: {
        ...fields, idempotencyKey, requestHash, contentHash, fileName: imported.name, fileSize: file!.size,
        organizationId: tenant.organizationId, createdBy: tenant.userId,
        headers: imported.headers, rows: imported.rows,
        rowCount: imported.rows.filter(row => row.some(value => value.trim())).length,
      } }));
    });
  }

  async list(tenant: Tenant, after?: string) {
    const rows = await this.db.importBatch.findMany({
      where: {
        organizationId: tenant.organizationId, id: after ? { gt: after } : undefined,
        organization: { memberships: { some: { userId: tenant.userId, role: { in: ['owner', 'admin'] } } } },
      },
      orderBy: { id: 'asc' }, take: 21, omit: { rows: true, requestHash: true, errors: true },
    });
    return { data: rows.slice(0, 20), nextCursor: rows.length > 20 ? rows[19].id : null };
  }

  async detail(tenant: Tenant, id: string) {
    const batch = await this.db.importBatch.findFirst({
      where: { id, organizationId: tenant.organizationId,
        organization: { memberships: { some: { userId: tenant.userId, role: { in: ['owner', 'admin'] } } } } },
    });
    if (!batch) fail(404, 'IMPORT_NOT_FOUND');
    return summary(batch);
  }

  async preview(tenant: Tenant, id: string, mapping: unknown) {
    return this.write(tenant, async tx => {
      const batch = await this.find(tx, tenant.organizationId, id);
      if ((batch.status !== 'uploaded' && batch.status !== 'validated') || !batch.rows) {
        fail(409, 'IMPORT_NOT_EDITABLE');
      }
      const { records, errors, mapping: parsed } = await validateCompanies(
        tx, tenant.organizationId, batch.rows as string[][], batch.headers.length, mapping);
      const updated = await tx.importBatch.update({
        where: { id }, data: { status: 'validated', mapping: parsed, errors },
      });
      return { ...summary(updated), validCount: records.length, preview: records.slice(0, 10),
        previewToken: previewToken(batch, parsed) };
    });
  }

  async apply(tenant: Tenant, id: string, body: unknown) {
    return this.write(tenant, async tx => {
      const batch = await this.find(tx, tenant.organizationId, id);
      if (!batch.mapping || !['validated', 'applied', 'approved'].includes(batch.status)) {
        fail(409, 'IMPORT_REQUIRES_PREVIEW');
      }
      if (parse(applyInput, body).previewToken !== previewToken(batch, batch.mapping)) {
        fail(409, 'IMPORT_PREVIEW_CHANGED');
      }
      if (batch.status === 'applied' || batch.status === 'approved') return summary(batch);
      if (!batch.rows) fail(409, 'IMPORT_REQUIRES_PREVIEW');
      const { records, errors } = await validateCompanies(
        tx, tenant.organizationId, batch.rows as string[][], batch.headers.length, batch.mapping);
      if (errors.length || records.length !== batch.rowCount) {
        return summary(await tx.importBatch.update({ where: { id }, data: { errors } }));
      }
      await tx.company.createMany({ data: records.map(({ data, row }) => ({
        ...data, organizationId: tenant.organizationId, importBatchId: id, importRowNumber: row,
        source: 'Imported company record', sourceReference: batch.sourceReference,
      })) });
      return summary(await tx.importBatch.update({ where: { id }, data: {
        status: 'applied', appliedAt: new Date(), appliedBy: tenant.userId,
        createdCount: records.length, rows: Prisma.DbNull, errors: [],
      } }));
    });
  }

  async reviewList(after?: string) {
    const rows = await this.db.importBatch.findMany({
      where: { status: { in: ['applied', 'approved'] }, allowPublication: privateReviewEnabled() ? undefined : true, id: after ? { gt: after } : undefined },
      orderBy: { id: 'asc' }, take: 21, omit: { rows: true, requestHash: true, errors: true },
    });
    return { data: rows.slice(0, 20), nextCursor: rows.length > 20 ? rows[19].id : null };
  }

  async reviewDetail(id: string) {
    const batch = await this.db.importBatch.findFirst({
      where: { id, status: { in: ['applied', 'approved'] }, allowPublication: privateReviewEnabled() ? undefined : true },
      include: { companies: {
        orderBy: { importRowNumber: 'asc' },
        select: { id: true, importRowNumber: true, nameAr: true, nameEn: true, countryCode: true, activityAr: true, activityEn: true },
      } },
    });
    if (!batch) fail(404, 'IMPORT_NOT_FOUND');
    const { companies, ...fields } = batch;
    const rights = privateReviewEnabled() ? await this.db.billingAuditEvent.findFirst({
      where: { subject: id, action: 'importSourceRightsCleared' },
      select: { actorId: true, details: true, createdAt: true },
    }) : undefined;
    return { ...summary(fields), companies, ...(rights ? { rights } : {}) };
  }

  async draftCompanies(tenant: Tenant, id: string) {
    if (!privateReviewEnabled()) fail(503, 'PRIVATE_REVIEW_REQUIRED');
    return this.write(tenant, async tx => {
      const batch = await this.find(tx, tenant.organizationId, id);
      this.assertDraft(batch);
      const companies = await tx.company.findMany({
        where: { importBatchId: id, organizationId: tenant.organizationId, published: false, suspendedAt: null },
        select: { id: true, countryCode: true, nameEn: true },
      });
      return { sourceReference: batch.sourceReference, companies };
    });
  }

  async classifyDraft(tenant: Tenant, id: string, companyId: string, body: unknown) {
    if (!privateReviewEnabled()) fail(503, 'PRIVATE_REVIEW_REQUIRED');
    const fields = parse(listingMapping, body);
    return this.write(tenant, async tx => {
      this.assertDraft(await this.find(tx, tenant.organizationId, id));
      const company = await tx.company.findFirst({
        where: { id: companyId, importBatchId: id, organizationId: tenant.organizationId, published: false, suspendedAt: null },
        select: { revision: true, categories: { select: { id: true } }, sectors: { select: { id: true } },
          products: { select: { id: true } } },
      });
      if (!company) fail(404, 'RECORD_NOT_FOUND');
      if (company.categories.some(category => category.id === 'CAT-01') && !fields.categoryIds.includes('CAT-01')) {
        fail(409, 'IMPORTER_PRIVACY_CLASSIFICATION_REQUIRED');
      }
      const matches = (links: { id: string }[], ids: string[]) =>
        links.length === ids.length && links.every(link => ids.includes(link.id));
      if (matches(company.categories, fields.categoryIds) && matches(company.sectors, fields.sectorIds) &&
          matches(company.products, fields.productIds)) return { changed: false };
      const result = await tx.company.update({ where: { id: companyId }, data: {
        categories: { set: fields.categoryIds.map(id => ({ id })) },
        sectors: { set: fields.sectorIds.map(id => ({ id })) },
        products: { set: fields.productIds.map(id => ({ id })) },
        revision: { increment: 1 },
      }, select: { revision: true } });
      await tx.billingAuditEvent.create({ data: {
        actorId: tenant.userId, action: 'importDraftListingClassified', subject: id,
        details: { ...fields, companyId, revision: result.revision },
      } });
      return { changed: true };
    });
  }

  async prepareCountry(tenant: Tenant, code: unknown, body: unknown) {
    const id = parse(countryCode, code);
    const { reference, ...fields } = parse(countryInput.omit({ published: true }).extend({ reference: evidenceReference }), body);
    return this.preparePrivateReference(tenant, async tx => {
      const existing = await tx.country.findUnique({ where: { code: id } });
      if (existing) return { created: false, published: existing.published };
      await tx.country.create({ data: { code: id, ...fields, published: false } });
      await tx.billingAuditEvent.create({ data: { actorId: tenant.userId, action: 'importCountryDraftPrepared',
        subject: id, details: { ...fields, reference } } });
      return { created: true, published: false };
    });
  }

  async preparePrivateReference<T>(tenant: Tenant, action: (tx: Prisma.TransactionClient) => Promise<T>) {
    if (!privateReviewEnabled()) fail(503, 'PRIVATE_REVIEW_REQUIRED');
    return this.write(tenant, async tx => {
      const batch = await tx.importBatch.findFirst({ where: { organizationId: tenant.organizationId,
        appliedBy: tenant.userId, status: 'applied', allowPublication: false }, select: { id: true } });
      if (!batch) fail(403, 'IMPORT_PERMISSION_REQUIRED');
      return action(tx);
    });
  }

  private assertDraft(batch: ImportBatch) {
    if (batch.status !== 'applied' || batch.allowPublication) fail(409, 'IMPORT_NOT_PRIVATE_DRAFT');
  }

  async reconcile(id: string, companyId: string, reviewer: string, body: unknown) {
    if (!privateReviewEnabled()) fail(503, 'PRIVATE_REVIEW_REQUIRED');
    const fields = parse(z.union([listingMapping, reconcileInput]), body);
    return this.reviewWrite(id, async (tx, batch) => {
      privateDraft(batch, reviewer);
      const company = await tx.company.findFirst({ where: { id: companyId, importBatchId: id, published: false,
        suspendedAt: null }, include: { organization: { include: { commercialProfile: true } } } });
      if (!company) fail(404, 'RECORD_NOT_FOUND');
      const links = {
        categories: { set: fields.categoryIds.map(id => ({ id })) },
        sectors: { set: fields.sectorIds.map(id => ({ id })) },
        products: { set: fields.productIds.map(id => ({ id })) },
      };
      if (!('organizationId' in fields)) {
        const result = await tx.company.update({ where: { id: companyId }, data: {
          ...links, revision: { increment: 1 },
        }, select: { id: true, revision: true } });
        await tx.billingAuditEvent.create({ data: {
          actorId: reviewer, action: 'importDraftListingClassified', subject: id,
          details: { ...fields, companyId, revision: result.revision },
        } });
        return result;
      }
      if (fields.organizationId === batch.organizationId) fail(409, 'VERIFIED_ORGANIZATION_REQUIRED');
      await tx.$queryRaw`SELECT id FROM "Organization" WHERE id = ${fields.organizationId}::uuid FOR UPDATE`;
      const profile = await tx.commercialProfile.findUnique({ where: { organizationId: fields.organizationId } });
      if (!profile?.approvedAt || profile.revokedAt || profile.role !== fields.roles[0] ||
          profile.secondaryRole !== (fields.roles[1] ?? null)) fail(409, 'VERIFIED_COMMERCIAL_ROLES_REQUIRED');
      const previous = company.organization.commercialProfile;
      if ([previous?.role, previous?.secondaryRole].includes('importer') && !fields.roles.includes('importer')) {
        fail(409, 'IMPORTER_PRIVACY_CLASSIFICATION_REQUIRED');
      }
      const representation = await tx.representationEvidence.findFirst({ where: {
        id: fields.representationEvidenceId, companyId, revokedAt: null, expiresAt: { gt: new Date() },
        claim: { is: { state: 'approved' } },
      } });
      const membership = representation && await tx.membership.findUnique({ where: { organizationId_userId: {
        organizationId: fields.organizationId, userId: representation.applicantId,
      } } });
      if (!representation || !membership || membership.role === 'member') fail(409, 'VERIFIED_ORGANIZATION_REQUIRED');
      if (representation.applicantId === reviewer || await tx.membership.findUnique({ where: {
        organizationId_userId: { organizationId: fields.organizationId, userId: reviewer },
      } })) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
      const result = await tx.company.update({ where: { id: companyId }, data: {
        ...links, organizationId: fields.organizationId, revision: { increment: 1 },
      }, select: { id: true, revision: true } });
      await tx.billingAuditEvent.create({ data: { actorId: reviewer, action: 'importDraftReconciled',
        subject: id, details: { ...fields, companyId, previousOrganizationId: company.organizationId,
          revision: result.revision } } });
      return result;
    });
  }

  async determineSourceRights(id: string, reviewer: string, body: unknown) {
    if (!privateReviewEnabled()) fail(503, 'PRIVATE_REVIEW_REQUIRED');
    const { rows } = parse(rightsInput, body);
    return this.reviewWrite(id, async (tx, batch) => {
      privateDraft(batch, reviewer);
      const companies = await tx.company.findMany({ where: { importBatchId: id, published: false },
        select: { id: true, revision: true } });
      const covered = new Set(rows.map(row => row.companyId));
      if (rows.length !== covered.size || covered.size !== batch.createdCount || companies.length !== covered.size ||
          companies.some(company => !covered.has(company.id))) fail(409, 'IMPORT_RIGHTS_COVERAGE_REQUIRED');
      if (companies.some(company => company.revision < 2)) fail(409, 'IMPORT_RECONCILIATION_REQUIRED');
      await tx.billingAuditEvent.create({ data: { actorId: reviewer, action: 'importSourceRightsCleared',
        subject: id, details: { rows } } });
      return summary(await tx.importBatch.update({ where: { id }, data: { allowPublication: true } }));
    });
  }

  async approve(id: string, reviewer: string, body: unknown) {
    const { reference, publicSource } = parse(approveInput, body);
    return this.reviewWrite(id, async (tx, batch) => {
      independent(batch, reviewer);
      const determination = await tx.billingAuditEvent.findFirst({ where: { subject: id, action: 'importSourceRightsCleared' } });
      if (determination?.actorId === reviewer) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
      if (!batch.allowPublication) fail(409, 'LICENSE_FORBIDS_PUBLICATION');
      if (batch.status === 'approved') {
        if (batch.reviewedBy !== reviewer || batch.reviewReference !== reference || batch.reviewPublicSource !== publicSource) {
          fail(409, 'IMPORT_ALREADY_REVIEWED');
        }
        return summary(batch);
      }
      if (batch.status !== 'applied') fail(409, 'IMPORT_NOT_AWAITING_REVIEW');
      if (determination && await tx.billingAuditEvent.findFirst({ where: {
        subject: id, action: { in: ['importDraftReconciled', 'importDraftListingClassified'] }, actorId: reviewer,
      } })) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
      if (determination && await tx.company.count({ where: { importBatchId: id, OR: [
        { revision: 1 },
        { organization: { commercialProfile: { is: null } } },
        { organization: { commercialProfile: { is: { revokedAt: { not: null } } } } },
      ] } })) fail(409, 'IMPORT_RECONCILIATION_REQUIRED');
      const now = new Date();
      const candidates = { importBatchId: id, revision: determination ? undefined : 1,
        suspendedAt: null, country: { published: true }, published: false } satisfies Prisma.CompanyWhereInput;
      const protectedImporter = { OR: [
        { categories: { some: { id: 'CAT-01' } } },
        { organization: { commercialProfile: { is: { OR: [{ role: 'importer' }, { secondaryRole: 'importer' }] } } } },
      ] } satisfies Prisma.CompanyWhereInput;
      const protectedCount = determination ? await tx.company.count({ where: { ...candidates, ...protectedImporter } }) : 0;
      const reviewed = await tx.company.updateMany({
        where: { ...candidates, ...(determination ? { NOT: protectedImporter } : {}) },
        data: { published: true, reviewedAt: now, reviewStatus: 'reviewed', reviewedBy: reviewer,
          publicReviewReference: reference, source: publicSource, revision: { increment: 1 } },
      });
      if (reviewed.count === 0 || reviewed.count + protectedCount !== batch.createdCount) fail(409, 'IMPORT_CANNOT_PUBLISH');
      return summary(await tx.importBatch.update({ where: { id }, data: {
        status: 'approved', reviewedAt: now, reviewedBy: reviewer, reviewReference: reference, reviewPublicSource: publicSource,
      } }));
    });
  }

  async rollback(tenant: Tenant, id: string) {
    return this.write(tenant, async tx => {
      const batch = await this.find(tx, tenant.organizationId, id);
      if (batch.status === 'approved') fail(403, 'DIRECTORY_REVIEW_REQUIRED');
      return this.reverse(tx, batch, tenant.userId);
    });
  }

  async rollbackApproved(id: string, reviewer: string) {
    return this.reviewWrite(id, async (tx, batch) => {
      if (batch.status !== 'approved' && !(batch.status === 'rolledBack' && batch.reviewedAt)) {
        fail(409, 'IMPORT_NOT_APPROVED');
      }
      return this.reverse(tx, batch, reviewer);
    });
  }

  private async reverse(tx: Prisma.TransactionClient, batch: ImportBatch, userId: string) {
    if (batch.status === 'rolledBack') return summary(batch);
    if (batch.status === 'applied' || batch.status === 'approved') {
      const deleted = await tx.company.deleteMany({ where: {
        importBatchId: batch.id,
        revision: batch.status === 'approved' ? 2 : 1,
        branches: { none: {} }, tradeEvidence: { none: {} },
      } });
      if (deleted.count !== batch.createdCount) fail(409, 'IMPORT_CHANGED_ROLLBACK_BLOCKED');
    }
    return summary(await tx.importBatch.update({ where: { id: batch.id }, data: {
      status: 'rolledBack', rolledBackAt: new Date(), rolledBackBy: userId, rows: Prisma.DbNull,
    } }));
  }

  private write<T>(tenant: Tenant, action: (tx: Prisma.TransactionClient) => Promise<T>) {
    return directoryWrite(() => this.db.$transaction(async tx => {
      await this.access.member(tx, tenant.userId, tenant.organizationId, true);
      return action(tx);
    }, { timeout: 15_000 }));
  }

  private reviewWrite<T>(id: string, action: (tx: Prisma.TransactionClient, batch: ImportBatch) => Promise<T>) {
    return directoryWrite(() => this.db.$transaction(async tx => {
      const batch = await tx.importBatch.findUnique({ where: { id }, select: { organizationId: true } });
      if (!batch) fail(404, 'IMPORT_NOT_FOUND');
      await tx.$queryRaw`SELECT id FROM "Organization" WHERE id = ${batch.organizationId}::uuid FOR UPDATE`;
      return action(tx, await this.find(tx, batch.organizationId, id));
    }, { timeout: 15_000 }));
  }

  private async find(tx: Prisma.TransactionClient, organizationId: string, id: string) {
    const batch = await tx.importBatch.findFirst({ where: { id, organizationId } });
    if (!batch) fail(404, 'IMPORT_NOT_FOUND');
    return batch;
  }
}
