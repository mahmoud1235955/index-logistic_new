import { parsePhoneNumberFromString, isSupportedCountry, type CountryCode } from 'libphonenumber-js';
import { z } from 'zod';
import { email, parse } from '../identity/security';
import type { Prisma } from '../generated/prisma/client';

const index = z.number().int().min(0).max(29);
export const mappingSchema = z.strictObject({
  nameAr: index, nameEn: index, country: index, activityAr: index, activityEn: index,
  registrationId: index.optional(), contactEmail: index.optional(),
  contactPhone: index.optional(), website: index.optional(),
}).refine(mapping => new Set(Object.values(mapping)).size === Object.values(mapping).length);
export type Mapping = z.infer<typeof mappingSchema>;

export type RowIssue = { row: number; code: string; field?: keyof Mapping };
const clean = (value: string) => value.normalize('NFKC').replace(/\p{Cf}/gu, '').trim().replace(/\s+/gu, ' ');
const arabicDigits = (value: string) => value.replace(/[٠-٩۰-۹]/gu, digit =>
  String(digit.charCodeAt(0) - (digit >= '۰' ? 0x06f0 : 0x0660)));
const key = (value: string) => clean(value).toLowerCase();
const countryKey = (value: string) => key(value)
  .replace(/[\u0640\u064b-\u065f\u0670]/gu, '').replace(/[أإآٱ]/gu, 'ا').replace(/ى/gu, 'ي');

type CompanyFields = {
  nameAr: string; nameEn: string; normalizedName: string; countryCode: string;
  activityAr: string; activityEn: string; registrationId: string | null;
  contactEmail: string | null; contactPhone: string | null; website: string | null;
};

function website(value: string) {
  const url = URL.parse(value.includes('://') ? value : 'https://' + value);
  if (!url || !['http:', 'https:'].includes(url.protocol) || !url.hostname.includes('.') ||
      url.username || url.password || url.href.length > 254) return null;
  url.hash = '';
  return url.href;
}

function normalizedPhone(value: string, country: string) {
  const chars = arabicDigits(value);
  if (!/^\+?[0-9 ().-]+$/.test(chars)) return null;
  const code = country as CountryCode;
  const phone = parsePhoneNumberFromString(chars, { defaultCountry: isSupportedCountry(code) ? code : undefined, extract: false });
  return phone?.isValid() ? phone.number : null;
}

const companySelect = {
  organizationId: true,
  countryCode: true, normalizedName: true, registrationId: true, nameAr: true, nameEn: true,
  activityAr: true, activityEn: true, contactEmail: true, contactPhone: true, website: true,
} as const;

function identity(row: CompanyFields) {
  return [`${row.countryCode}:name:${row.normalizedName}`,
    ...(row.registrationId ? [`${row.countryCode}:registration:${row.registrationId}`] : [])];
}

function fingerprint(row: CompanyFields) {
  return JSON.stringify([row.countryCode, key(row.nameEn), countryKey(row.nameAr), key(row.activityEn),
    countryKey(row.activityAr), row.registrationId, row.contactEmail, row.contactPhone, row.website]);
}

export async function validateCompanies(
  db: Prisma.TransactionClient, organizationId: string, raw: string[][], columnCount: number, input: unknown,
) {
  const mapping = parse(mappingSchema.refine(values =>
    Object.values(values).every(value => value < columnCount)), input);
  const countries = await db.country.findMany({ select: { code: true, nameAr: true, nameEn: true } });
  const lookup = new Map<string, string | null>();
  for (const country of countries) {
    for (const label of [country.code, country.nameAr, country.nameEn]) {
      const name = countryKey(label);
      if (!lookup.has(name)) lookup.set(name, country.code);
      else if (lookup.get(name) !== country.code) lookup.set(name, null);
    }
  }

  const errors: RowIssue[] = [];
  const records: {row: number; data: CompanyFields}[] = [];
  for (const [offset, cells] of raw.entries()) {
    if (!cells.some(value => value.trim())) continue;
    const row = offset + 2;
    const previousCount = errors.length;
    const issue = (code: string, field: keyof Mapping) => errors.push({ row, code, field });
    const cell = (field: keyof Mapping) => clean(cells[mapping[field] ?? -1] ?? '');
    const required = (field: keyof Mapping, max: number) => {
      const value = cell(field);
      if (!value || value.length > max || /\p{Cc}/u.test(value)) issue('INVALID_REQUIRED_FIELD', field);
      return value;
    };
    const nameAr = required('nameAr', 200);
    const nameEn = required('nameEn', 200);
    const countryInput = cell('country');
    const direct = countries.find(country => country.code === countryInput.toUpperCase());
    const country = direct?.code ?? lookup.get(countryKey(countryInput));
    if (!country) issue('UNKNOWN_OR_AMBIGUOUS_COUNTRY', 'country');
    const activityAr = required('activityAr', 512);
    const activityEn = required('activityEn', 512);
    const registration = arabicDigits(key(cell('registrationId')));
    if (registration.length > 120 || /\p{Cc}/u.test(registration)) issue('INVALID_REGISTRATION', 'registrationId');
    const mail = cell('contactEmail');
    const address = email.safeParse(mail);
    if (mail && !address.success) issue('INVALID_EMAIL', 'contactEmail');
    const phoneInput = cell('contactPhone');
    const phone = phoneInput && country ? normalizedPhone(phoneInput, country) : null;
    if (phoneInput && !phone) issue('INVALID_PHONE', 'contactPhone');
    const web = cell('website');
    const link = web ? website(web) : null;
    if (web && !link) issue('INVALID_WEBSITE', 'website');
    if (errors.length !== previousCount || !country) continue;
    records.push({ row, data: {
      nameAr, nameEn, countryCode: country, activityAr, activityEn, normalizedName: key(nameEn),
      registrationId: registration || null, contactEmail: address.success ? address.data : null,
      contactPhone: phone, website: link,
    } });
  }

  const seen = new Map<string, CompanyFields>();
  for (const { row, data } of records) {
    const keys = [...identity(data), `${data.countryCode}:ar:${countryKey(data.nameAr)}`];
    const matches = keys.flatMap(value => seen.get(value) ?? []);
    if (matches.length) errors.push({
      row, code: matches.every(other => fingerprint(other) === fingerprint(data)) ? 'DUPLICATE_ROW' : 'CONFLICTING_ROW',
    });
    for (const value of keys) if (!seen.has(value)) seen.set(value, data);
  }

  if (records.length) {
    const existing = await db.company.findMany({
      where: { OR: records.flatMap(({ data }) => [
        { countryCode: data.countryCode, normalizedName: data.normalizedName },
        ...(data.registrationId ? [{ countryCode: data.countryCode, registrationId: data.registrationId }] : []),
      ]) },
      select: companySelect,
    });
    const existingByKey = new Map(existing.flatMap(data => identity(data).map(value => [value, data] as const)));
    for (const { row, data } of records) {
      const matches = identity(data).flatMap(value => existingByKey.get(value) ?? []);
      if (matches.length) errors.push({
        row, code: matches.every(other => other.organizationId === organizationId && fingerprint(other) === fingerprint(data))
          ? 'EXISTING_DUPLICATE' : 'EXISTING_CONFLICT',
      });
    }
  }
  const rejected = new Set(errors.map(issue => issue.row));
  return { mapping, errors: errors.sort((a, b) => a.row - b.row),
    records: records.filter(record => !rejected.has(record.row)) };
}
