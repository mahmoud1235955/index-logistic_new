import { randomUUID } from 'node:crypto';
import {
  Body, Controller, Get, Header, Headers, HttpCode, Injectable, Param, Post,
  StreamableFile, UploadedFile, UseGuards, UseInterceptors,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { z } from 'zod';
import { prepareAttachment, uploadLimit } from '../community/attachment-validation';
import { containsContactDetails } from '../community/commercial-chat';
import { commercialWorkflowsEnabled, functionalTesting } from '../config';
import { Database } from '../database';
import { DirectoryAccess, directoryWrite } from '../directory/manage-directory.controller';
import type { Prisma } from '../generated/prisma/client';
import { AuthService } from '../identity/auth.service';
import { openPrivate, seal } from '../identity/private-content';
import { fail, parse, uuid } from '../identity/security';
import { notify } from '../notifications/notification-events';
import { inbound, LocalZohoMock, reference, supportInput } from './leopard-integration';

@Injectable()
export class LeopardCustomerGuard {
  canActivate() {
    if (!commercialWorkflowsEnabled()) fail(503, 'FREIGHT_LOCAL_ONLY');
    return true;
  }
}

@Injectable()
class LeopardDocumentGuard {
  private active = false;
  constructor(private readonly auth: AuthService) {}

  async canActivate(context: import('@nestjs/common').ExecutionContext) {
    if (process.env.NODE_ENV === 'production') fail(503, 'DOCUMENTS_UNAVAILABLE');
    const http = context.switchToHttp();
    const { userId } = await this.auth.identifyStaff(http.getRequest().headers.authorization, true);
    requireReviewer(userId);
    if (this.active) fail(429, 'LEOPARD_DOCUMENT_BUSY');
    this.active = true;
    http.getResponse().once('close', () => { this.active = false; });
    return true;
  }
}

function requireReviewer(actor: string) {
  if (!(process.env.LEOPARD_REVIEWER_IDS ?? '').split(',').map(value => value.trim()).includes(actor)) {
    fail(403, 'LEOPARD_REVIEW_REQUIRED');
  }
}

export async function queueLeopardRequest(tx: Prisma.TransactionClient, id: string, revision: number) {
  await tx.leopardMockOutbox.createMany({ data: [
    { requestId: id, eventKey: 'customer', kind: 'customer' },
    { requestId: id, eventKey: `rfq:${revision}`, kind: 'rfq' },
  ], skipDuplicates: true });
}

@Injectable()
export class LeopardCustomerService {
  private readonly mock = new LocalZohoMock();
  constructor(private readonly db: Database, private readonly access: DirectoryAccess) {}

  private tx<T>(operation: (tx: Prisma.TransactionClient) => Promise<T>) {
    return directoryWrite(() => this.db.$transaction(operation));
  }

  private async request(tx: Prisma.TransactionClient, id: string, lock = false) {
    if (lock) await tx.$queryRaw`SELECT id FROM "FreightRequest" WHERE id = ${id}::uuid FOR UPDATE`;
    const row = await tx.freightRequest.findFirst({ where: {
      id, leopardService: { not: null }, status: { not: 'draft' }, leopardReviewConsentAt: { not: null },
      consentAt: { not: null }, consentBy: { not: null },
    }, select: { ownerId: true, consentBy: true, status: true } });
    if (!row) fail(404, 'FREIGHT_REQUEST_NOT_FOUND');
    return row;
  }

  private async customer(tx: Prisma.TransactionClient, actor: string, org: string, id: string, write = false) {
    await this.access.member(tx, actor, org, write);
    const row = await this.request(tx, id, write);
    if (row.ownerId !== org || row.consentBy !== actor) fail(404, 'FREIGHT_REQUEST_NOT_FOUND');
    return row;
  }

  detail(actor: string, org: string, id: string) {
    return this.tx(async tx => {
      await this.customer(tx, actor, org, id);
      const [shipment, quotation, support, documents, history] = await Promise.all([
        tx.leopardCustomerEvent.findFirst({ where: { requestId: id, kind: 'shipment' },
          orderBy: [{ createdAt: 'desc' }, { id: 'desc' }], select: { payload: true } }),
        tx.leopardCustomerEvent.findFirst({ where: { requestId: id, kind: 'quotation' },
          orderBy: [{ createdAt: 'desc' }, { id: 'desc' }], select: { payload: true } }),
        tx.leopardCustomerEvent.findMany({ where: { requestId: id, kind: { in: ['supportCustomer','supportReply'] } },
          orderBy: [{ createdAt: 'desc' }, { id: 'desc' }], take: 50, select: { kind: true, eventKey: true, payload: true } }),
        tx.leopardCustomerDocument.findMany({ where: { requestId: id, withdrawnAt: null }, orderBy: { createdAt: 'desc' },
          take: 20, select: { id: true, kind: true, createdAt: true } }),
        tx.leopardRequestUpdate.findMany({ where: { requestId: id }, orderBy: { revision: 'desc' },
          take: 50, select: { status: true, createdAt: true } }),
      ]);
      const quote = quotation?.payload ? inbound.options[1].shape.payload.safeParse(quotation.payload) : undefined;
      const status = quote?.success && quote.data.status === 'offered' && new Date(quote.data.validUntil) <= new Date()
        ? 'expired' : quote?.success ? quote.data.status : undefined;
      const customerQuote = quote?.success
        ? status === 'offered' ? quote.data : { quotationRef: quote.data.quotationRef, status }
        : undefined;
      return { reference: reference('RFQ', id), shipment: shipment?.payload, quotation: customerQuote, support, documents, history };
    });
  }

  support(actor: string, org: string, id: string, raw: unknown) {
    const { eventKey, ...payload } = parse(supportInput, raw);
    if (containsContactDetails(payload.subject) || containsContactDetails(payload.message)) fail(400, 'LEOPARD_CONTACT_DETAILS');
    return this.tx(async tx => {
      await this.customer(tx, actor, org, id, true);
      const duplicate = await tx.leopardCustomerEvent.findUnique({ where: { requestId_eventKey: { requestId: id, eventKey } } });
      if (duplicate) {
        if (duplicate.kind !== 'supportCustomer' || duplicate.actorId !== actor ||
            (duplicate.payload as Prisma.JsonObject).subject !== payload.subject ||
            (duplicate.payload as Prisma.JsonObject).message !== payload.message) fail(409, 'LEOPARD_EVENT_CONFLICT');
        return { ticketRef: eventKey };
      }
      if (await tx.leopardCustomerEvent.count({ where: { requestId: id, kind: 'supportCustomer' } }) >= 25) {
        fail(429, 'LEOPARD_SUPPORT_LIMIT');
      }
      await tx.leopardCustomerEvent.create({ data: { requestId: id, actorId: actor, eventKey, kind: 'supportCustomer',
        payload: { ...payload, status: 'open' } } });
      await tx.leopardMockOutbox.create({ data: { requestId: id, eventKey: `support:${eventKey}`, kind: 'support' } });
      return { ticketRef: eventKey };
    });
  }

  publish(actor: string, id: string, raw: unknown) {
    requireReviewer(actor);
    const { kind, eventKey, payload } = parse(inbound, raw);
    if (('rfqRef' in payload && payload.rfqRef !== reference('RFQ', id)) ||
        ('terms' in payload && containsContactDetails(payload.terms)) ||
        ('message' in payload && containsContactDetails(payload.message))) fail(400, 'LEOPARD_PROJECTION_INVALID');
    return this.tx(async tx => {
      const row = await this.request(tx, id, true);
      if (await tx.membership.count({ where: { organizationId: row.ownerId, userId: actor } })) fail(403, 'LEOPARD_REVIEW_CONFLICT');
      const existing = await tx.leopardCustomerEvent.findUnique({ where: { requestId_eventKey: { requestId: id, eventKey } } });
      if (existing) {
        const current = inbound.safeParse({ kind: existing.kind, eventKey, payload: existing.payload });
        if (!current.success || JSON.stringify(current.data.payload) !== JSON.stringify(payload)) fail(409, 'LEOPARD_EVENT_CONFLICT');
        return { id: existing.id };
      }
      if ('ticketRef' in payload && !await tx.leopardCustomerEvent.count({
        where: { requestId: id, eventKey: payload.ticketRef, kind: 'supportCustomer' },
      })) fail(404, 'LEOPARD_TICKET_UNAVAILABLE');
      const record = await tx.leopardCustomerEvent.create({ data: { requestId: id, actorId: actor, eventKey, kind, payload },
        select: { id: true } });
      if (row.consentBy && await tx.membership.count({ where: { organizationId: row.ownerId, userId: row.consentBy } })) {
        await notify(tx, row.consentBy, 'leopardRequestUpdate', `leopard:customer:${record.id}`, 'inApp');
      }
      return record;
    });
  }

  drainMock(actor: string) {
    requireReviewer(actor);
    if (!functionalTesting() || process.env.NODE_ENV !== 'test') fail(503, 'LEOPARD_MOCK_UNAVAILABLE');
    return this.tx(async tx => {
      const pending = await tx.$queryRaw<{ requestId: string; eventKey: string; kind: string }[]>`
        SELECT "requestId", "eventKey", kind FROM "LeopardMockOutbox"
        WHERE "deliveredAt" IS NULL AND "attemptCount" < 5 ORDER BY "createdAt" LIMIT 25 FOR UPDATE SKIP LOCKED`;
      let delivered = 0;
      for (const row of pending) {
        let acknowledged = false;
        try { acknowledged = Boolean(this.mock.acknowledge(row)); } catch { /* leave it queued for a bounded retry */ }
        await tx.leopardMockOutbox.update({ where: { requestId_eventKey: { requestId: row.requestId, eventKey: row.eventKey } },
          data: { attemptCount: { increment: 1 }, attemptedBy: actor, deliveredAt: acknowledged ? new Date() : undefined } });
        if (acknowledged) delivered++;
      }
      return { attempted: pending.length, delivered };
    });
  }

  async releaseDocument(actor: string, id: string, kind: string, file?: Express.Multer.File) {
    requireReviewer(actor);
    const category = parse(z.enum(['shipping', 'commercial', 'supporting']), kind);
    if (!file || file.mimetype !== 'application/pdf') fail(400, 'LEOPARD_PDF_REQUIRED');
    const authorized = async (tx: Prisma.TransactionClient, lock: boolean) => {
      const row = await this.request(tx, id, lock);
      if (await tx.membership.count({ where: { organizationId: row.ownerId, userId: actor } })) fail(403, 'LEOPARD_REVIEW_CONFLICT');
    };
    await this.tx(tx => authorized(tx, false));
    const bytes = await prepareAttachment(file.buffer, file.mimetype, false);
    return this.tx(async tx => {
      await authorized(tx, true);
      if (await tx.leopardCustomerDocument.count({ where: { requestId: id, withdrawnAt: null } }) >= 20) fail(429, 'LEOPARD_DOCUMENT_LIMIT');
      const documentId = randomUUID();
      return tx.leopardCustomerDocument.create({ data: { requestId: id, uploaderId: actor, id: documentId, kind: category,
        content: seal(bytes, `leopard-document:${documentId}`),
        accessAudit: { create: { actorId: actor, action: 'released' } } }, select: { id: true } });
    });
  }

  async withdrawDocument(actor: string, id: string, documentId: string) {
    requireReviewer(actor);
    return this.tx(async tx => {
      const row = await this.request(tx, id, true);
      if (await tx.membership.count({ where: { organizationId: row.ownerId, userId: actor } })) fail(403, 'LEOPARD_REVIEW_CONFLICT');
      const result = await tx.leopardCustomerDocument.updateMany({ where: { id: documentId, requestId: id, withdrawnAt: null },
        data: { withdrawnAt: new Date(), content: null } });
      if (!result.count) fail(404, 'LEOPARD_DOCUMENT_UNAVAILABLE');
      await tx.leopardDocumentAudit.create({ data: { documentId, actorId: actor, action: 'withdrawn' } });
    });
  }

  download(actor: string, org: string, id: string, documentId: string) {
    return this.tx(async tx => {
      await this.customer(tx, actor, org, id);
      const doc = await tx.leopardCustomerDocument.findFirst({ where: { id: documentId, requestId: id, withdrawnAt: null },
        select: { content: true } });
      if (!doc?.content) fail(404, 'LEOPARD_DOCUMENT_UNAVAILABLE');
      const bytes = openPrivate(doc.content, `leopard-document:${documentId}`);
      await tx.leopardDocumentAudit.create({ data: { documentId, actorId: actor, action: 'downloaded' } });
      return bytes;
    });
  }
}

@Controller('organizations/:org/freight/:id/leopard')
@UseGuards(LeopardCustomerGuard)
export class LeopardCustomerController {
  constructor(private readonly service: LeopardCustomerService, private readonly auth: AuthService) {}

  @Get()
  @Header('Cache-Control', 'private, no-store')
  async detail(@Headers('authorization') auth: string | undefined, @Param('org') org: string, @Param('id') id: string) {
    return this.service.detail(await this.auth.identify(auth), parse(uuid, org), parse(uuid, id));
  }

  @Post('support')
  async support(@Headers('authorization') auth: string | undefined, @Param('org') org: string,
    @Param('id') id: string, @Body() body: unknown) {
    return this.service.support(await this.auth.identify(auth), parse(uuid, org), parse(uuid, id), body);
  }

  @Get('documents/:document')
  @Header('Cache-Control', 'private, no-store')
  async download(@Headers('authorization') auth: string | undefined, @Param('org') org: string, @Param('id') id: string,
    @Param('document') doc: string) {
    return new StreamableFile(await this.service.download(await this.auth.identify(auth), parse(uuid, org), parse(uuid, id), parse(uuid, doc)),
      { type: 'application/octet-stream', disposition: 'attachment; filename="leopard-document.pdf"' });
  }
}

@Controller('leopard/admin/customer')
@UseGuards(LeopardCustomerGuard)
export class LeopardCustomerStaffController {
  constructor(private readonly service: LeopardCustomerService, private readonly auth: AuthService) {}

  @Post('mock/drain')
  async drain(@Headers('authorization') auth: string | undefined) {
    return this.service.drainMock((await this.auth.identifyStaff(auth, true)).userId);
  }

  @Post(':id/publish')
  async publish(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    return this.service.publish((await this.auth.identifyStaff(auth, true)).userId, parse(uuid, id), body);
  }

  @Post(':id/documents/:kind')
  @UseGuards(LeopardDocumentGuard)
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: uploadLimit, files: 1, fields: 0, parts: 2 } }))
  async release(@Headers('authorization') auth: string | undefined, @Param('id') id: string,
    @Param('kind') kind: string, @UploadedFile() file?: Express.Multer.File) {
    return this.service.releaseDocument((await this.auth.identifyStaff(auth, true)).userId, parse(uuid, id), kind, file);
  }

  @Post(':id/documents/:document/withdraw')
  @HttpCode(204)
  async withdraw(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Param('document') doc: string) {
    await this.service.withdrawDocument((await this.auth.identifyStaff(auth, true)).userId, parse(uuid, id), parse(uuid, doc));
  }
}

export { LeopardDocumentGuard };
