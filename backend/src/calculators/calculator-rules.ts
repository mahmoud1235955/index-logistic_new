import { createHash } from 'node:crypto';
import { z } from 'zod';
import { Prisma } from '../generated/prisma/client';

export const decimal = z.string().regex(/^\d{1,12}(?:\.\d{1,6})?$/);
const signed = z.string().regex(/^-?\d{1,3}(?:\.\d{1,6})?$/);
const positive = decimal.refine(value => /[1-9]/.test(value));
const text = (limit: number) => z.string().trim().min(1).max(limit);
const identifier = z.string().regex(/^[A-Za-z0-9][A-Za-z0-9_-]{0,49}$/);
const country = z.string().regex(/^[A-Z]{2}$/);
const currency = z.string().regex(/^[A-Z]{3}$/);
const transport = z.enum(['sea', 'air', 'road']);
const hs = z.string().regex(/^(?:\d{4}(?:[ .-]?\d{2}){1,3})$/).transform(value => value.replace(/[ .-]/g, ''));
export const date = z.iso.date().refine(value => value >= '1900-01-01');

const vehicle = z.strictObject({
  destination: country, origin: country, exportCountry: country,
  tariffCode: hs.optional(),
  category: z.enum(['passenger', 'commercial', 'truck', 'bus', 'motorcycle', 'other']),
  fuel: z.enum(['petrol', 'diesel', 'electric', 'hybrid']),
  condition: z.enum(['newVehicle', 'used']),
  manufacturer: text(70), model: text(70),
  manufacturingYear: z.number().int().min(1900).max(2100), modelYear: z.number().int().min(1900).max(2100),
  engineCc: z.number().int().positive().max(100_000).optional(), powerKw: decimal.optional(),
  payloadKg: decimal.optional(), seatCount: z.number().int().positive().max(1000).optional(),
  importer: z.enum(['individual', 'company']), use: z.enum(['personal', 'commercial']),
  regime: z.enum(['standard', 'temporary', 'preferential', 'other']),
  residency: z.enum(['resident', 'nonResident', 'unspecified']).optional(),
  temporaryDays: z.number().int().positive().max(10000).optional(), preferenceProgram: text(80).optional(),
  preference: z.enum(['none', 'potentialExemption', 'potentialPreference', 'unsure']).optional(),
  documents: z.enum(['ready', 'partial', 'unavailable']).optional(), specification: text(120).optional(),
}).refine(value => value.fuel === 'electric' ? !!value.powerKw : !!value.engineCc);

const trade = z.strictObject({
  destination: country, origin: country, hs, currency,
  basis: identifier, arrangement: identifier,
});
const freight = z.strictObject({
  origin: identifier, destination: identifier, transport, currency, service: identifier,
});
const framework = z.enum(['icao', 'iata', 'imdg', 'adr', 'nationalRoad']);
const dg = z.strictObject({ framework, jurisdiction: country, operator: identifier, mode: transport,
  classificationRef: identifier }).refine(value => ({
    icao: 'air', iata: 'air', imdg: 'sea', adr: 'road', nationalRoad: 'road',
  })[value.framework] === value.mode);
const cold = z.strictObject({ jurisdiction: country, commodity: identifier, form: identifier, packaging: identifier, protocol: identifier });
const cbam = z.strictObject({ origin: country, cnCode: z.string().regex(/^\d{8}$/), method: identifier, boundary: identifier });
const request = <T extends z.ZodType>(scope: T) => z.strictObject({ asOf: date, scope });
const adjustments = z.strictObject({
  origin: decimal, freight: decimal, insurance: decimal, terminal: decimal, clearance: decimal,
  storageInspection: decimal, inland: decimal, bank: decimal, other: decimal,
});

export const queries = {
  'vehicle-eligibility': request(vehicle),
  'vehicle-customs': request(vehicle),
  customs: request(trade).extend({ customsValue: decimal }),
  'freight-cost': request(freight).extend({ grossKg: positive.optional(), volumeM3: positive.optional(), distanceKm: positive.optional(), equipmentCount: z.number().int().min(1).max(1000).optional() }),
  'landed-cost': request(trade).extend({ customsValue: decimal, invoice: decimal, additional: adjustments }),
  'dangerous-goods': request(dg),
  'cold-chain': request(cold).extend({ targetMinC: signed, targetMaxC: signed }),
  cbam: request(cbam).extend({ tonnes: positive }),
} as const;
export type Provider = keyof typeof queries;

export const eligibilityRule = z.strictObject({
  status: z.enum(['eligible', 'notEligible', 'conditional']),
  documents: z.array(z.enum(['purchaseEvidence', 'vehicleSpecification', 'originEvidence', 'regimeEvidence'])).max(4),
  reason: z.strictObject({ english: text(350), arabic: text(350) }),
});

const costBase = z.enum(['purchase', 'freight', 'insurance', 'otherCosts', 'handling']);
const charge = z.enum(['duty', 'development', 'schedule', 'vat', 'other']);
const status = z.enum(['zeroRated', 'exempt', 'notApplicable', 'unknown']);
const rate = decimal.refine(value => /[1-9]/.test(value));
const arrayOfUnique = <T extends z.ZodType<string>>(schema: T, min = 0) =>
  z.array(schema).min(min).max(6).refine(rows => new Set(rows).size === rows.length);
const vehicleLine = z.discriminatedUnion('status', [
  z.strictObject({ charge, status: z.literal('rated'), rate, bases: arrayOfUnique(z.enum([...costBase.options, 'customsValue'])),
    dependencies: arrayOfUnique(charge) }).refine(row => row.bases.length + row.dependencies.length > 0),
  z.strictObject({ charge, status }),
]);
export const vehicleCustomsRule = z.strictObject({
  valuation: arrayOfUnique(costBase, 1), charges: z.array(vehicleLine).length(5),
}).refine(rule => new Set(rule.charges.map(line => line.charge)).size === 5 && rule.charges.every((line, index) =>
  line.status !== 'rated' || line.dependencies.every(dependency => rule.charges.slice(0, index).some(prior => prior.charge === dependency))));

const tradeLine = z.discriminatedUnion('status', [
  z.strictObject({ status: z.literal('rated'), rate, basis: z.enum(['customsValue', 'customsValuePlusDuty']) }),
  z.strictObject({ status }),
]);
export const tariffRule = z.strictObject({ duty: tradeLine, taxes: tradeLine }).refine(value =>
  value.duty.status !== 'rated' || value.duty.basis === 'customsValue');

export const freightRule = z.strictObject({
  basis: z.enum(['flat', 'grossKg', 'volumeM3', 'distanceKm', 'equipmentCount']),
  amount: positive, minimum: decimal.optional(), included: z.array(text(70)).max(12), excluded: z.array(text(70)).max(12),
});
export const dgRule = z.strictObject({ guidanceType: z.literal('referenceOnly') });
export const coldRule = z.strictObject({ minC: signed, maxC: signed }).refine(row => exact(row.minC).lte(exact(row.maxC)));
export const cbamRule = z.strictObject({ factor: decimal, unit: z.literal('tCO2e/t'), methodology: text(150) });

// Every operand has at most 18 digits. These providers only multiply two
// operands and add a bounded number of terms. Keep intermediate values exact.
const Exact = Prisma.Decimal.clone({ precision: 80 });
export const exact = (value: string | number) => new Exact(value);

export function scopeHash(scope: Record<string, unknown>) {
  return createHash('sha256').update(JSON.stringify(Object.entries(scope).sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0))).digest('hex');
}
