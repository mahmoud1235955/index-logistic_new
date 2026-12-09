import type { CommercialRole, MemberContact, Prisma } from '../generated/prisma/client';
import { fail } from '../identity/security';

const freeReplies = 2;
const noSuspendedCompany = { none: { suspendedAt: { not: null } } } satisfies Prisma.CompanyListRelationFilter;

export function commercialRole(role: CommercialRole, eligible = false): Prisma.CommercialProfileWhereInput {
  return { OR: [{ role }, { secondaryRole: role }],
    ...(eligible ? { revokedAt: null, approvedAt: { lte: new Date() } } : {}) };
}

export function containsContactDetails(value: string) {
  const text = value.normalize('NFKC').replace(/\p{Cf}/gu, '').replace(/[٠-٩۰-۹]/gu, digit =>
    String(digit.charCodeAt(0) - (digit.charCodeAt(0) >= 0x06f0 ? 0x06f0 : 0x0660)));
  return /@|https?\s*[:/]|www\s*\.|(?:[\p{L}\p{N}-]+\s*\.\s*)+(?:com|net|org|io|co|me|eg|uk|ae|sa)\b|(?:\d[\s()+./\-]*){7,}/iu.test(text);
}

export async function approvedImporter(tx: Prisma.TransactionClient, userId: string, organizationId?: string) {
  return !!await tx.membership.findFirst({ where: { userId, organizationId, organization: {
    commercialProfile: commercialRole('importer', true), companies: noSuspendedCompany,
  } }, select: { organizationId: true } });
}

export async function bindCommercialPair(tx: Prisma.TransactionClient, supplierId: string, importerOrganizationId: string, selected?: string) {
  const suppliers = await tx.membership.findMany({ where: { userId: supplierId, organizationId: { equals: selected, not: importerOrganizationId },
    organization: { commercialProfile: commercialRole('supplier', true), companies: noSuspendedCompany } }, select: { organizationId: true }, take: 2 });
  if (suppliers.length !== 1) fail(403, 'SUPPLIER_ORGANIZATION_REQUIRED');
  const key = { supplierOrganizationId: suppliers[0].organizationId, importerOrganizationId };
  await tx.commercialConversationPair.createMany({ data: key, skipDuplicates: true });
  return tx.commercialConversationPair.findUniqueOrThrow({ where: { supplierOrganizationId_importerOrganizationId: key } });
}

export async function chatAccess(tx: Prisma.TransactionClient, link: MemberContact, actor: string) {
  const other = link.firstId === actor ? link.secondId : link.firstId;
  if (!link.commercialPairId || !link.importerUserId) {
    if (await tx.membership.findFirst({ where: { userId: { in: [actor, other] }, organization: {
      commercialProfile: commercialRole('importer'),
    } }, select: { userId: true } })) fail(403, 'COMMERCIAL_CONTACT_REQUIRED');
    return null;
  }

  await tx.$queryRaw`SELECT id FROM "CommercialConversationPair" WHERE id = ${link.commercialPairId}::uuid FOR NO KEY UPDATE`;
  const pair = await tx.commercialConversationPair.findUniqueOrThrow({ where: { id: link.commercialPairId } });
  const importer = link.importerUserId === actor;
  if (!await approvedImporter(tx, link.importerUserId, pair.importerOrganizationId) ||
    !await tx.membership.findFirst({ where: { userId: importer ? other : actor, organizationId: pair.supplierOrganizationId,
      organization: { commercialProfile: commercialRole('supplier', true), companies: noSuspendedCompany } }, select: { userId: true } })) {
    fail(403, 'COMMERCIAL_CONTACT_UNAVAILABLE');
  }

  const now = new Date();
  const entitlement = await tx.subscriptionEntitlement.findFirst({ where: { organizationId: pair.supplierOrganizationId,
    state: 'active', startsAt: { lte: now }, expiresAt: { gt: now }, revokedAt: null },
    orderBy: { expiresAt: 'desc' }, select: { expiresAt: true } });
  return { pairId: pair.id, importer, entitled: !!entitlement, entitledUntil: entitlement?.expiresAt,
    importerOrganizationId: pair.importerOrganizationId,
    locked: !importer && !entitlement && pair.importerReplies > freeReplies,
    freeRepliesRemaining: Math.max(0, freeReplies - pair.importerReplies) };
}

export async function disclosedImporter(tx: Prisma.TransactionClient, organizationId: string) {
  const now = new Date();
  const shareable = { organizationId, published: true, suspendedAt: null, country: { published: true },
    OR: [{ importBatchId: null }, { importBatch: { status: 'approved', allowPublication: true } }],
  } satisfies Prisma.CompanyWhereInput;
  const grant = await tx.importerDisclosure.findFirst({ where: { organizationId, revokedAt: null, approvedAt: { lte: now },
    expiresAt: { gt: now }, company: shareable }, select: { companyId: true, companyRevision: true, authorizedBy: true, fields: true, expiresAt: true } });
  if (!grant || !await tx.membership.findFirst({ where: { userId: grant.authorizedBy, organizationId, role: { in: ['owner', 'admin'] } },
    select: { userId: true } })) return undefined;
  const fields = new Set(grant.fields);
  const company = await tx.company.findFirst({ where: { ...shareable, id: grant.companyId, revision: grant.companyRevision,
    importerDisclosure: { organizationId, revokedAt: null, expiresAt: { gt: now }, fields: { equals: grant.fields } } }, select: {
    nameAr: fields.has('companyName'), nameEn: fields.has('companyName'), contactEmail: fields.has('contactEmail'),
    contactPhone: fields.has('contactPhone'), website: fields.has('website'),
  } });
  return company ? { ...company, expiresAt: grant.expiresAt } : undefined;
}
