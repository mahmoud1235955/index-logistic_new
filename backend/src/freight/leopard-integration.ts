import { createHash } from 'node:crypto';
import { z } from 'zod';

const ref = z.string().regex(/^[A-Z0-9][A-Z0-9-]{2,63}$/);
const time = z.iso.datetime({ offset: true });
const mode = z.enum(['sea', 'air', 'road']);
const message = z.string().trim().min(1).max(1000);
const amount = z.string().regex(/^(?:0|[1-9]\d{0,11})(?:\.\d{1,4})?$/);
export const shipmentStatuses = ['booked', 'inTransit', 'arrived', 'delivered', 'exception'] as const;
const shipmentStatus = z.enum(shipmentStatuses);
const supportStatus = z.enum(['open', 'waiting', 'resolved']);
export const customerMapping = z.strictObject({
  customerRef: ref, authorizedName: message.optional(), authorizedCompany: message.optional(),
  consentedEmail: z.email().optional(), consentedTelephone: z.string().regex(/^\+\d{7,15}$/).optional(),
  country: z.string().regex(/^[A-Z]{2}$/).optional(), acquisitionSource: ref.optional(),
});
export const rfqMapping = z.strictObject({
  rfqRef: ref, customerRef: ref, mode, origin: message, destination: message, commodity: message,
  weightKg: amount.optional(), volumeM3: amount.optional(),
  dimensions: z.array(z.strictObject({ count: z.number().int().positive(), length: amount, width: amount,
    height: amount, unit: z.enum(['centimetre', 'metre', 'inch']) })).max(20).optional(),
  incoterm: z.enum(['EXW', 'FCA', 'CPT', 'CIP', 'DAP', 'DPU', 'DDP', 'FAS', 'FOB', 'CFR', 'CIF']).optional(),
  readyDate: z.iso.date().optional(), status: z.enum(['submitted', 'reviewing', 'informationRequested', 'closed']),
});
export const supportInput = z.strictObject({
  eventKey: z.uuid(), subject: z.string().trim().min(1).max(120), message,
});
export const inbound = z.discriminatedUnion('kind', [
  z.strictObject({ kind: z.literal('shipment'), eventKey: z.uuid(), payload: z.strictObject({
    shipmentRef: ref, rfqRef: ref, mode, trackingRef: ref.optional(), etd: time.optional(), eta: time.optional(),
    status: shipmentStatus, milestones: z.array(z.strictObject({ status: shipmentStatus, at: time })).max(24),
  }) }),
  z.strictObject({ kind: z.literal('quotation'), eventKey: z.uuid(), payload: z.strictObject({
    rfqRef: ref, quotationRef: ref, amount, currency: z.string().regex(/^[A-Z]{3}$/),
    validUntil: time, terms: message, status: z.enum(['offered', 'withdrawn', 'expired']),
  }) }),
  z.strictObject({ kind: z.literal('supportReply'), eventKey: z.uuid(), payload: z.strictObject({
    ticketRef: z.uuid(), message, status: supportStatus,
  }) }),
]);

export type LeopardInbound = z.infer<typeof inbound>;
export type MockEnvelope = { requestId: string; eventKey: string; kind: string };

export const reference = (prefix: string, id: string) => `${prefix}-${id.toUpperCase()}`;

export interface LeopardIntegrationAdapter {
  acknowledge(envelope: MockEnvelope): string;
}

export class LocalZohoMock implements LeopardIntegrationAdapter {
  acknowledge({ kind, requestId, eventKey }: MockEnvelope) {
    if (!['customer', 'rfq', 'support'].includes(kind) || !z.uuid().safeParse(requestId).success ||
        !/^[a-z0-9:-]{1,80}$/i.test(eventKey)) throw new Error('LEOPARD_MOCK_EVENT_INVALID');
    return createHash('sha256').update(JSON.stringify([kind, requestId, eventKey])).digest('hex');
  }
}
