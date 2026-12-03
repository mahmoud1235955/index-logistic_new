import { z } from 'zod';
import { uuid } from '../identity/security';

export const countryCode = z.string().regex(/^[A-Z]{2}$/);
const sectorId = z.string().regex(/^SEC-0[1-8]$/);
const categoryId = z.string().regex(/^CAT-(?:0[1-9]|[12][0-9]|3[0-5])$/);
const label = z.string().trim().min(1).max(200);
const description = z.string().trim().min(1).max(1500);
const reference = z.string().trim().min(1).max(300);
const date = z.iso.date().transform(value => new Date(value));
const pastDate = date.refine(value => value.getTime() <= Date.now());
const set = <T extends z.ZodType<string>>(item: T, count = 35) =>
  z.array(item).max(count).refine(values => new Set(values).size === values.length);

export const cursorLimit = z.string().regex(/^(?:[1-9]|[1-4][0-9]|50)$/).transform(Number).optional();
export const search = z.strictObject({
  after: uuid.optional(),
  limit: cursorLimit,
  q: z.string().trim().max(120).optional(),
  sector: sectorId.optional(),
  country: countryCode.optional(),
  category: categoryId.optional(),
});

export const companyInput = z.strictObject({
  countryCode, nameAr: label, nameEn: label,
  registrationId: z.string().trim().min(1).max(120).nullable().optional(),
  activityAr: description, activityEn: description, source: label, sourceReference: reference,
  sectorIds: set(sectorId, 8), categoryIds: set(categoryId), productIds: set(uuid, 50),
});

export const reviewInput = z.strictObject({
  reviewStatus: z.enum(['reviewed', 'verified']),
  publicReviewReference: reference,
  published: z.boolean(),
  revision: z.number().int().positive(),
});

export const branchInput = z.strictObject({
  countryCode, nameAr: label, nameEn: label, cityAr: label, cityEn: label,
  branchKey: z.string().trim().min(1).max(100).regex(/^[a-z0-9-]+$/),
  sourceReference: reference,
});

export const tradeInput = z.strictObject({
  productId: uuid, originCode: countryCode, destinationCode: countryCode,
  observedOn: pastDate, source: label, sourceReference: reference,
}).refine(value => value.originCode !== value.destinationCode);

export const countryInput = z.strictObject({ nameAr: label, nameEn: label, published: z.boolean() });

const productFields = {
  slug: z.string().trim().max(120).regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/),
  nameAr: label, nameEn: label, aliases: set(label, 30),
  published: z.boolean(), source: label, sourceReference: reference,
  reviewedAt: pastDate.nullable(),
  sectorIds: set(sectorId, 8),
};

export const productInput = z.strictObject({ ...productFields, parentId: uuid.nullable().optional() });
export const productUpdate = z.strictObject(productFields);
const hsFields = {
  system: z.string().trim().min(1).max(60),
  edition: z.string().trim().min(1).max(40),
  code: z.string().regex(/^\d{2}(?:\d{2}){0,5}$/),
  countryCode, nameAr: label, nameEn: label,
  effectiveFrom: date, effectiveUntil: date.nullable(),
  source: label, sourceReference: reference, published: z.boolean(),
};
export const hsKeyInput = z.strictObject({
  system: hsFields.system, edition: hsFields.edition, countryCode, code: hsFields.code,
  effectiveFrom: hsFields.effectiveFrom,
});
export const hsInput = z.strictObject(hsFields)
  .refine(value => value.effectiveUntil === null || value.effectiveFrom <= value.effectiveUntil,
    { path: ['effectiveUntil'] });

export const classificationInput = z.strictObject({
  sourceReference: reference,
  reviewedAt: pastDate.nullable(),
  confirmed: z.boolean(),
}).refine(value => !value.confirmed || value.reviewedAt !== null);
