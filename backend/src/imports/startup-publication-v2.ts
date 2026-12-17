import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import type { Prisma } from '../generated/prisma/client';
import { countryCode } from '../directory/directory-input';
import { fail, parse, uuid } from '../identity/security';
import { reference, rights } from './startup-publication-rights';

const policy = 'startup-owner-public-directory-v2';
const label = z.string().trim().min(1).max(200).refine(s => !/[\p{Cc}\p{Cf}@]/u.test(s));
const activity = z.string().trim().min(1).max(300)
  .refine(s => !/[\p{Cc}\p{Cf}@]/u.test(s) && !/https?:|(?:\d[ .()+-]*){7}/iu.test(s));
const serviceCategories = [
  'CAT-04', 'CAT-05', 'CAT-07', 'CAT-08', 'CAT-09', 'CAT-10', 'CAT-11', 'CAT-12',
  'CAT-13', 'CAT-14', 'CAT-15', 'CAT-17', 'CAT-18', 'CAT-21', 'CAT-35',
] as const;
const distinct = (values: string[]) => new Set(values).size === values.length;
const sectorIds = z.array(z.string().regex(/^SEC-0[1-8]$/)).max(8).refine(distinct);
const productSlug = z.string().regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/).max(120);
const profileFields = {
  countryCode, nameAr: label, nameEn: label, activityAr: activity, activityEn: activity,
  website: reference.refine(url => url.length <= 254), identityEvidence: reference,
  rights, privacy: z.literal('publicBusinessFactsOnly'),
};
const exportProfile = z.strictObject({
  ...profileFields, kind: z.enum(['exporterManufacturer', 'manufacturer']), sectorIds: sectorIds.refine(ids => ids.length > 0),
  products: z.array(z.strictObject({ slug: productSlug, rights })).max(12)
    .refine(rows => distinct(rows.map(row => row.slug))),
});
const serviceProfile = z.strictObject({
  ...profileFields, kind: z.literal('serviceProvider'),
  categoryIds: z.array(z.enum(serviceCategories)).min(1).max(serviceCategories.length).refine(distinct),
});
const feedNames = {
  alfalfa: { nameAr: 'البرسيم الحجازي', nameEn: 'Alfalfa' },
  maize: { nameAr: 'الذرة', nameEn: 'Maize' },
  'soybean-meal': { nameAr: 'كسب فول الصويا', nameEn: 'Soybean meal' },
} as const;
const product = z.strictObject({
  slug: z.enum(['alfalfa', 'maize', 'soybean-meal']), nameAr: label, nameEn: label, rights,
}).refine(row => row.nameAr === feedNames[row.slug].nameAr && row.nameEn === feedNames[row.slug].nameEn);
const country = z.strictObject({ code: countryCode, nameAr: label, nameEn: label, rights });
const normalize = (name: string) => name.normalize('NFKC').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();

export const v2Manifest = z.strictObject({
  version: z.literal(2), profiles: z.array(z.discriminatedUnion('kind', [exportProfile, serviceProfile])).max(12),
  products: z.array(product).max(3), countries: z.array(country).max(12),
}).refine(value => value.profiles.length + value.products.length > 0 &&
  distinct(value.profiles.map(row => row.countryCode + ':' + normalize(row.nameEn))) &&
  distinct(value.products.map(row => row.slug)) && distinct(value.countries.map(row => row.code)) &&
  value.countries.every(row => value.profiles.some(profile => profile.countryCode === row.code)));

type Tx = Prisma.TransactionClient;
type Mfa = { sessionId: string; authenticatedAt: string };
const withdrawal = z.object({
  profiles: z.array(z.object({ id: uuid })).max(12), products: z.array(z.object({ id: uuid })).max(3),
});

export async function prepareV2(tx: Tx, proposed: z.infer<typeof v2Manifest>) {
  const countries = await Promise.all(proposed.countries.map(async entry => {
    const before = await tx.country.findUnique({ where: { code: entry.code },
      select: { code: true, nameAr: true, nameEn: true, published: true } });
    if (before && (before.nameAr !== entry.nameAr || before.nameEn !== entry.nameEn)) fail(409, 'OWNER_COUNTRY_CONFLICT');
    if (!before?.published && (
      await tx.company.count({ where: { countryCode: entry.code, published: true } }) ||
      await tx.hsCode.count({ where: { countryCode: entry.code, published: true } }) ||
      await tx.publicBusinessProfile.count({ where: { countryCode: entry.code, suspendedAt: null } })
    )) {
      fail(409, 'OWNER_COUNTRY_WOULD_EXPOSE_EXISTING_LISTINGS');
    }
    return { entry, before, after: { code: entry.code, nameAr: entry.nameAr, nameEn: entry.nameEn, published: true } };
  }));
  const profiles = [];
  for (const row of proposed.profiles) {
    const normalizedName = normalize(row.nameEn);
    if (!normalizedName || normalizedName.length > 200) fail(409, 'OWNER_INVALID_PUBLIC_NAME');
    if (await tx.publicBusinessProfile.count({ where: { normalizedName, countryCode: row.countryCode } })) {
      fail(409, 'OWNER_PUBLIC_PROFILE_EXISTS');
    }
    const legacyPublic = await tx.company.count({ where: {
      countryCode: row.countryCode, published: true, suspendedAt: null,
      OR: [{ nameEn: { equals: row.nameEn, mode: 'insensitive' } }, { normalizedName }],
      organization: { OR: [{ commercialProfile: null }, { commercialProfile: { is: {
        role: { not: 'importer' }, OR: [{ secondaryRole: null }, { secondaryRole: { not: 'importer' } }],
      } } }] },
    } });
    if (legacyPublic) fail(409, 'OWNER_PUBLIC_PROFILE_EXISTS');
    const publicCountry = countries.find(entry => entry.entry.code === row.countryCode)?.after ??
      await tx.country.findFirst({ where: { code: row.countryCode, published: true },
        select: { code: true, nameAr: true, nameEn: true, published: true } });
    if (!publicCountry) fail(409, 'OWNER_REFERENCE_PREREQUISITE');
    const categoryIds = row.kind === 'serviceProvider' ? row.categoryIds : row.kind === 'manufacturer' ? [] : ['CAT-02'];
    const sectors = row.kind === 'serviceProvider' ? [] : row.sectorIds;
    if (await tx.serviceCategory.count({ where: { id: { in: categoryIds }, published: true } }) !== categoryIds.length ||
        await tx.sector.count({ where: { id: { in: sectors } } }) !== sectors.length) fail(409, 'OWNER_REFERENCE_PREREQUISITE');
    const linkedProducts = [];
    for (const link of row.kind === 'serviceProvider' ? [] : row.products) {
      const existing = await tx.product.findFirst({ where: { slug: link.slug, published: true },
        select: { id: true, nameAr: true, nameEn: true, slug: true } });
      if (!existing) fail(409, 'OWNER_PRODUCT_LINK_NOT_PUBLIC');
      linkedProducts.push(existing);
    }
    const { nameAr, nameEn, countryCode, activityAr, activityEn, website } = row;
    profiles.push({ evidence: row, after: { normalizedName, nameAr, nameEn, countryCode, activityAr, activityEn, website,
      categoryIds, sectors, linkedProducts, publicCountry } });
  }

  const products = [];
  if (proposed.products.length && !await tx.sector.count({ where: { id: 'SEC-01' } })) fail(409, 'OWNER_REFERENCE_PREREQUISITE');
  for (const entry of proposed.products) {
    const before = await tx.product.findUnique({ where: { slug: entry.slug }, select: {
      id: true, slug: true, nameAr: true, nameEn: true, published: true, source: true, sourceReference: true,
      aliases: true, parentId: true, reviewedAt: true, sectors: { select: { id: true }, orderBy: { id: 'asc' } },
      _count: { select: { hsClassifications: true, companies: true, publicBusinessProfiles: true,
        tradeEvidence: true, nationalTrade: true, children: true } },
    } });
    if (before && (before.published || before.aliases.length || before.parentId ||
        Object.values(before._count).some(count => count !== 0))) fail(409, 'OWNER_PRODUCT_SLUG_EXISTS');
    products.push({ evidence: entry.rights, before: before && { ...before, reviewedAt: before.reviewedAt?.toISOString() ?? null }, after: {
      slug: entry.slug, nameAr: entry.nameAr, nameEn: entry.nameEn, published: true, sectorId: 'SEC-01',
      source: 'Index Logistics owner-approved product reference', sourceReference: entry.rights.source,
      hsClassifications: [], companyLinks: [],
    } });
  }
  return { policy, countries, profiles, products };
}

export async function applyV2(tx: Tx, ownerId: string, mfa: Mfa, now: Date, approvalHash: string,
  payload: Awaited<ReturnType<typeof prepareV2>>) {
  const approvalId = randomUUID();
  for (const { after, before } of payload.countries) {
    if (!before) await tx.country.create({ data: after });
    else if (!before.published) await tx.country.update({ where: { code: after.code }, data: { published: true } });
  }
  const profiles = [];
  for (const { after } of payload.profiles) {
    const { categoryIds, sectors, linkedProducts, publicCountry: _country, ...fields } = after;
    profiles.push(await tx.publicBusinessProfile.create({ data: {
      ...fields, approvalId, approvedAt: now,
      categories: { connect: categoryIds.map(id => ({ id })) }, sectors: { connect: sectors.map(id => ({ id })) },
      products: { connect: linkedProducts.map(({ id }) => ({ id })) },
    }, select: { id: true } }));
  }
  const products = [];
  for (const { after, before } of payload.products) {
    const { slug, nameEn, nameAr, source, sourceReference, published, sectorId } = after;
    const fields = { nameEn, nameAr, source, sourceReference, published, reviewedAt: now };
    const select = { id: true, slug: true } as const;
    products.push(before
      ? await tx.product.update({ where: { id: before.id },
        data: { ...fields, sectors: { set: [{ id: sectorId }] } }, select })
      : await tx.product.create({ data: { slug, ...fields, sectors: { connect: [{ id: sectorId }] } }, select }));
  }
  await tx.billingAuditEvent.create({ data: { actorId: ownerId, action: 'startupOwnerPublished', subject: approvalId,
    details: { policy, approvalHash, mfa, payload, profiles, products } } });
  return { approvalId, approvalHash, profilesPublished: profiles.length, productsPublished: products.length };
}

export async function withdrawV2(tx: Tx, ownerId: string, approvalId: string, reason: string, mfa: Mfa, now: Date,
  details: Prisma.JsonValue) {
  const { profiles, products } = parse(withdrawal, details);
  const profileIds = profiles.map(row => row.id);
  const productIds = products.map(row => row.id);
  const before = {
    profiles: (await tx.publicBusinessProfile.findMany({ where: { id: { in: profileIds }, approvalId },
      select: { id: true, suspendedAt: true } })).map(row => ({ id: row.id, suspendedAt: row.suspendedAt?.toISOString() ?? null })),
    products: await tx.product.findMany({ where: { id: { in: productIds } }, select: { id: true, published: true } }),
  };
  await tx.publicBusinessProfile.updateMany({ where: { id: { in: profileIds }, approvalId }, data: { suspendedAt: now } });
  await tx.product.updateMany({ where: { id: { in: productIds } }, data: { published: false } });
  await tx.billingAuditEvent.create({ data: { actorId: ownerId, action: 'startupOwnerWithdrawn', subject: approvalId,
    details: { policy, mfa, reason, before,
      after: { profileIds, productIds, suspendedAt: now.toISOString(), productsPublished: false } } } });
  return { approvalId, profilesSuspended: before.profiles.length, productsUnpublished: before.products.length };
}
