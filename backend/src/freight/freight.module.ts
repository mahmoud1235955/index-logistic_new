import { commercialWorkflowsEnabled } from '../config';
import { Body, CanActivate, Controller, Get, Headers, HttpCode, Injectable, Module, Param, Post, Put, Query, UseGuards } from '@nestjs/common';
import { z } from 'zod';
import { Database, DatabaseModule } from '../database';
import { DirectoryModule } from '../directory/directory.module';
import { DirectoryAccess, directoryWrite } from '../directory/manage-directory.controller';
import { publicCompanyEligibility } from '../directory/public-company';
import type { Prisma } from '../generated/prisma/client';
import { AuthService } from '../identity/auth.service';
import { IdentityModule } from '../identity/identity.module';
import { fail, parse, uuid } from '../identity/security';
import { notify } from '../notifications/notification-events';
import { LeopardCustomerController, LeopardCustomerGuard, LeopardCustomerService, LeopardCustomerStaffController,
  LeopardDocumentGuard, queueLeopardRequest } from './leopard-customer';

const positive = z.string().regex(/^[0-9]{1,12}(?:\.[0-9]{1,4})?$/).refine(v => /[1-9]/.test(v));
const text = (max: number) => z.string().trim().max(max);
const packageGroup = z.strictObject({
  type: z.enum(['carton', 'pallet', 'crate', 'other']),
  measure: z.enum(['centimetre', 'metre', 'inch']),
  mass: z.enum(['kilogram', 'pound']),
  count: z.string().regex(/^[1-9][0-9]{0,7}$/),
  length: positive, width: positive, height: positive, gross: positive,
});
const draftPackage = packageGroup.extend({
  count: text(16), length: text(20), width: text(20), height: text(20), gross: text(20),
});
const draft = z.strictObject({
  mode: z.enum(['sea', 'air', 'road']).optional(),
  fields: z.strictObject({
    origin: text(120).optional(), destination: text(120).optional(), readyDate: text(60).optional(),
    cargo: text(250).optional(), equipment: text(120).optional(), handling: text(250).optional(),
  }),
  packages: z.array(draftPackage).max(20),
  services: z.array(z.enum(['pickup', 'clearance', 'insurance', 'storage', 'delivery', 'inspection', 'packaging'])).max(7),
});
const requestVersion = z.number().int().positive();
const leopardService = z.enum(['sea', 'air', 'road', 'customs', 'logistics', 'trade', 'feed']);
const submitInput = z.strictObject({
  revision: requestVersion, providerIds: z.array(uuid).min(1).max(5).refine(ids => new Set(ids).size === ids.length).optional(),
  providerCompanyId: uuid.optional(),
  leopardConsent: z.enum(['leopard-local-v1', 'leopard-review-v2']).optional(),
}).refine(input => !input.providerCompanyId || (!input.providerIds && !input.leopardConsent));
const quotationInput = z.strictObject({
  previousVersion: z.number().int().nonnegative(), currency: z.string().regex(/^[A-Z]{3}$/),
  amount: positive, terms: text(700).pipe(z.string().min(1)),
  validUntil: z.iso.datetime({ offset: true }).transform(v => new Date(v)).refine(v => v > new Date()),
});
const quoteFields = { providerId: true, version: true, currency: true, amount: true, terms: true, validUntil: true, createdAt: true } as const;

@Injectable()
class LocalFreightGuard implements CanActivate {
  canActivate() {
    if (!commercialWorkflowsEnabled()) fail(503, 'FREIGHT_LOCAL_ONLY');
    return true;
  }
}

@Injectable()
export class FreightService {
  constructor(private readonly db: Database, private readonly access: DirectoryAccess) {}

  async organizations(actor: string) {
    return { data: await this.db.membership.findMany({ where: { userId: actor },
      select: { role: true, organization: { select: { id: true, name: true } } },
      orderBy: { organizationId: 'asc' }, take: 100 }) };
  }

  private write<T>(fn: (tx: Prisma.TransactionClient) => Promise<T>) {
    return directoryWrite(() => this.db.$transaction(fn));
  }

  private visible(org: string): Prisma.FreightRequestWhereInput {
    return { OR: [{ ownerId: org }, { providerIds: { has: org }, status: { not: 'draft' } }] };
  }

  private async locked(tx: Prisma.TransactionClient, actor: string, org: string, id: string) {
    await this.access.member(tx, actor, org, true);
    await tx.$queryRaw`SELECT id FROM "FreightRequest" WHERE id = ${id}::uuid FOR UPDATE`;
    const row = await tx.freightRequest.findFirst({ where: { id, ...this.visible(org) } });
    if (!row) fail(404, 'FREIGHT_REQUEST_NOT_FOUND');
    return row;
  }

  async list(actor: string, org: string) {
    return this.db.$transaction(async tx => {
      await this.access.member(tx, actor, org);
      return { data: await tx.freightRequest.findMany({ where: this.visible(org), take: 100,
        orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
        select: { id: true, ownerId: true, status: true, leopardService: true, revision: true, createdAt: true, submittedAt: true } }) };
    });
  }

  async detail(actor: string, org: string, id: string) {
    return this.db.$transaction(async tx => {
      await this.access.member(tx, actor, org);
      const row = await tx.freightRequest.findFirst({ where: { id, ...this.visible(org) },
        select: { id: true, ownerId: true, status: true, leopardService: true, consentAt: true, leopardReviewConsentAt: true,
          payload: true, revision: true, submittedAt: true, consentBy: true, quotes: { select: quoteFields, orderBy: { version: 'desc' } } } });
      if (!row) fail(404, 'FREIGHT_REQUEST_NOT_FOUND');
      const { consentBy, ...view } = row;
      return { ...view, leopardCustomerAccess: !!row.leopardReviewConsentAt && row.ownerId === org && consentBy === actor,
        quotes: row.ownerId === org ? row.quotes : row.quotes.filter(quote => quote.providerId === org) };
    });
  }

  create(actor: string, org: string, body: unknown) {
    const data = parse(z.strictObject({ payload: draft, leopardService: leopardService.optional() }), body);
    return this.write(async tx => {
      await this.access.member(tx, actor, org, true);
      if (await tx.freightRequest.count({ where: { ownerId: org, status: 'draft' } }) >= 50) fail(429, 'FREIGHT_DRAFT_LIMIT');
      return tx.freightRequest.create({ data: { ownerId: org, ...data }, select: { id: true, revision: true, status: true } });
    });
  }

  save(actor: string, org: string, id: string, body: unknown) {
    const { revision, payload } = parse(z.strictObject({ revision: requestVersion, payload: draft }), body);
    return this.write(async tx => {
      const row = await this.locked(tx, actor, org, id);
      if (row.ownerId === org && row.status === 'informationRequested' && row.consentBy === actor && row.consentAt) {
        if (row.revision !== revision) fail(409, 'FREIGHT_DRAFT_CHANGED');
        this.validatePayload(payload);
        const changed = await tx.freightRequest.update({ where: { id },
          data: { payload, status: 'reviewing', revision: { increment: 1 } },
          select: { id: true, revision: true, status: true } });
        await tx.leopardRequestUpdate.create({ data: { requestId: id, revision: changed.revision, actorId: actor, status: changed.status } });
        if (row.leopardReviewConsentAt) await queueLeopardRequest(tx, id, changed.revision);
        return changed;
      }
      this.editable(row, org, revision);
      return tx.freightRequest.update({ where: { id }, data: { payload, revision: { increment: 1 } },
        select: { id: true, revision: true, status: true } });
    });
  }

  private validatePayload(payload: unknown) {
    const { fields, packages, mode } = parse(draft, payload);
    if (!fields.origin || !fields.destination || !fields.cargo || !packages.length || !mode) fail(400, 'FREIGHT_INCOMPLETE');
    parse(z.array(packageGroup).min(1), packages);
  }

  private editable(row: { ownerId: string; status: string; revision: number }, org: string, revision: number) {
    if (row.ownerId !== org) fail(404, 'FREIGHT_REQUEST_NOT_FOUND');
    if (row.status !== 'draft' || row.revision !== revision) fail(409, 'FREIGHT_DRAFT_CHANGED');
  }

  submit(actor: string, org: string, id: string, body: unknown) {
    const input = parse(submitInput, body);
    return this.write(async tx => {
      const row = await this.locked(tx, actor, org, id);
      if (row.ownerId !== org) fail(404, 'FREIGHT_REQUEST_NOT_FOUND');
      let providerIds = input.providerIds;
      if (input.providerCompanyId) {
        if (row.leopardService) fail(400, 'LEOPARD_CONSENT_REQUIRED');
        const { mode, services } = parse(draft, row.payload);
        const categories = mode === 'road'
          ? ['CAT-12', 'CAT-17', 'CAT-08', 'CAT-11']
          : ['CAT-12', 'CAT-17'];
        if (services.includes('insurance')) categories.push('CAT-04');
        if (services.includes('inspection')) categories.push('CAT-05');
        if (services.includes('storage')) categories.push('CAT-07');
        if (services.includes('packaging')) categories.push('CAT-18');
        const provider = await tx.company.findFirst({
          where: {
            AND: [publicCompanyEligibility],
            id: input.providerCompanyId,
            organizationId: { not: org },
            categories: { some: { id: { in: categories }, published: true } },
            organization: { memberships: { some: {
              role: { not: 'member' },
              user: { accountType: 'serviceProvider', emailVerifiedAt: { not: null } },
            } } },
          },
          select: { organizationId: true },
        });
        if (!provider) fail(404, 'FREIGHT_PROVIDER_UNAVAILABLE');
        providerIds = [provider.organizationId];
      }
      if (row.leopardService && row.status === 'submitted' && row.consentBy === actor &&
          !row.leopardReviewConsentAt && input.leopardConsent === 'leopard-review-v2' &&
          !input.providerIds && row.revision === input.revision) {
        const changed = await tx.freightRequest.update({ where: { id }, data: { leopardReviewConsentAt: new Date(), revision: { increment: 1 } },
          select: { id: true, revision: true, status: true } });
        await queueLeopardRequest(tx, id, changed.revision);
        return changed;
      }
      if (row.status === 'submitted' && row.revision === input.revision + 1) {
        const recipients = providerIds ?? [];
        const sameRecipients = recipients.length === row.providerIds.length &&
          recipients.every(recipient => row.providerIds.includes(recipient));
        const sameConsent = row.leopardService
          ? input.leopardConsent === (row.leopardReviewConsentAt ? 'leopard-review-v2' : 'leopard-local-v1') &&
            !!row.consentAt && row.consentBy === actor
          : input.leopardConsent === undefined;
        if (sameRecipients && sameConsent) return { id, revision: row.revision, status: row.status };
      }
      this.editable(row, org, input.revision);
      this.validatePayload(row.payload);
      if (row.leopardService) {
        if (!input.leopardConsent || input.providerIds) fail(400, 'LEOPARD_CONSENT_REQUIRED');
      } else {
        if (input.leopardConsent || !providerIds || providerIds.includes(org)) fail(400, 'FREIGHT_PROVIDER_REQUIRED');
        if (await tx.organization.count({ where: { id: { in: providerIds } } }) !== providerIds.length) fail(404, 'FREIGHT_PROVIDER_UNAVAILABLE');
      }
      const now = new Date();
      const changed = await tx.freightRequest.update({ where: { id }, data: { status: 'submitted', providerIds,
        submittedAt: now, consentAt: row.leopardService ? now : undefined, consentBy: row.leopardService ? actor : undefined,
        leopardReviewConsentAt: input.leopardConsent === 'leopard-review-v2' ? now : undefined,
        revision: { increment: 1 } }, select: { id: true, revision: true, status: true } });
      if (row.leopardService) {
        await tx.leopardRequestUpdate.create({ data: { requestId: id, revision: changed.revision, actorId: actor, status: changed.status } });
        if (input.leopardConsent === 'leopard-review-v2') await queueLeopardRequest(tx, id, changed.revision);
      }
      return changed;
    });
  }

  close(actor: string, org: string, id: string) {
    return this.write(async tx => {
      const row = await this.locked(tx, actor, org, id);
      if (row.ownerId !== org) fail(404, 'FREIGHT_REQUEST_NOT_FOUND');
      if (row.status !== 'closed') {
        const changed = await tx.freightRequest.update({ where: { id },
          data: { status: 'closed', revision: { increment: 1 } }, select: { revision: true, status: true } });
        if (row.leopardService) await tx.leopardRequestUpdate.create({
          data: { requestId: id, revision: changed.revision, actorId: actor, status: changed.status },
        });
        if (row.leopardReviewConsentAt) await queueLeopardRequest(tx, id, changed.revision);
      }
      return { id, status: 'closed' };
    });
  }

  quote(actor: string, org: string, id: string, body: unknown) {
    const { previousVersion, ...terms } = parse(quotationInput, body);
    return this.write(async tx => {
      const row = await this.locked(tx, actor, org, id);
      if (!row.providerIds.includes(org)) fail(403, 'FREIGHT_PROVIDER_REQUIRED');
      if (row.status !== 'submitted') fail(409, 'FREIGHT_REQUEST_CLOSED');
      const latest = await tx.freightQuotation.findFirst({ where: { requestId: id, providerId: org }, orderBy: { version: 'desc' }, select: { version: true } });
      if ((latest?.version ?? 0) !== previousVersion) fail(409, 'FREIGHT_QUOTE_CHANGED');
      if (previousVersion >= 25) fail(429, 'FREIGHT_QUOTE_LIMIT');
      const quote = await tx.freightQuotation.create({ data: { requestId: id, providerId: org, version: previousVersion + 1,
        submittedBy: actor, ...terms }, select: quoteFields });
      const recipients = await tx.membership.findMany({ where: { organizationId: row.ownerId, role: { in: ['owner', 'admin'] } },
        select: { userId: true } });
      for (const { userId } of recipients) await notify(tx, userId, 'quotationResponse', `quote:${id}:${org}:${quote.version}`);
      return quote;
    });
  }
}

@Controller('organizations/:org/freight')
@UseGuards(LocalFreightGuard)
class FreightController {
  constructor(private readonly auth: AuthService, private readonly service: FreightService) {}

  @Get()
  async list(@Headers('authorization') auth: string | undefined, @Param('org') org: string) {
    return this.service.list(await this.auth.identify(auth), parse(uuid, org));
  }
  @Get(':id')
  async detail(@Headers('authorization') auth: string | undefined, @Param('org') org: string, @Param('id') id: string) {
    return this.service.detail(await this.auth.identify(auth), parse(uuid, org), parse(uuid, id));
  }
  @Post()
  async create(@Headers('authorization') auth: string | undefined, @Param('org') org: string, @Body() body: unknown) {
    return this.service.create(await this.auth.identify(auth), parse(uuid, org), body);
  }
  @Put(':id')
  async save(@Headers('authorization') auth: string | undefined, @Param('org') org: string, @Param('id') id: string, @Body() body: unknown) {
    return this.service.save(await this.auth.identify(auth), parse(uuid, org), parse(uuid, id), body);
  }
  @Post(':id/submit')
  @HttpCode(200)
  async submit(@Headers('authorization') auth: string | undefined, @Param('org') org: string, @Param('id') id: string, @Body() body: unknown) {
    return this.service.submit(await this.auth.identify(auth), parse(uuid, org), parse(uuid, id), body);
  }
  @Post(':id/close')
  @HttpCode(200)
  async close(@Headers('authorization') auth: string | undefined, @Param('org') org: string, @Param('id') id: string) {
    return this.service.close(await this.auth.identify(auth), parse(uuid, org), parse(uuid, id));
  }
  @Post(':id/quotes')
  async quote(@Headers('authorization') auth: string | undefined, @Param('org') org: string, @Param('id') id: string, @Body() body: unknown) {
    return this.service.quote(await this.auth.identify(auth), parse(uuid, org), parse(uuid, id), body);
  }
}

@Controller('freight-organizations')
@UseGuards(LocalFreightGuard)
class FreightOrganizationsController {
  constructor(private readonly auth: AuthService, private readonly service: FreightService) {}
  @Get()
  async list(@Headers('authorization') auth: string | undefined) {
    return this.service.organizations(await this.auth.identify(auth));
  }
}

const leopardInbox = { leopardService: { not: null }, leopardReviewConsentAt: { not: null },
  consentBy: { not: null }, status: { not: 'draft' } } satisfies Prisma.FreightRequestWhereInput;
const reviewStatus = z.enum(['reviewing', 'informationRequested', 'closed']);

@Controller('leopard/admin/requests')
@UseGuards(LocalFreightGuard)
class LeopardInboxController {
  constructor(private readonly db: Database, private readonly auth: AuthService) {}

  private async reviewer(header: string | undefined) {
    const { userId } = await this.auth.identifyStaff(header, true);
    const approved = (process.env.LEOPARD_REVIEWER_IDS ?? '').split(',').map(value => value.trim());
    if (!approved.includes(userId)) fail(403, 'LEOPARD_REVIEW_REQUIRED');
    return userId;
  }

  @Get()
  async list(@Headers('authorization') header: string | undefined, @Query('after') after?: string) {
    await this.reviewer(header);
    const rows = await this.db.freightRequest.findMany({ where: { ...leopardInbox, id: after ? { gt: parse(uuid, after) } : undefined },
      orderBy: { id: 'asc' }, take: 21, select: { id: true, leopardService: true, status: true, revision: true,
        submittedAt: true, payload: true } });
    return { data: rows.slice(0, 20), nextCursor: rows.length > 20 ? rows[19].id : null };
  }

  @Post(':id/status')
  async update(@Headers('authorization') header: string | undefined, @Param('id') key: string, @Body() body: unknown) {
    const actorId = await this.reviewer(header);
    const id = parse(uuid, key);
    const { revision, status } = parse(z.strictObject({ revision: requestVersion, status: reviewStatus }), body);
    return directoryWrite(() => this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "FreightRequest" WHERE id = ${id}::uuid FOR UPDATE`;
      const row = await tx.freightRequest.findFirst({ where: { id, ...leopardInbox } });
      if (!row) fail(404, 'FREIGHT_REQUEST_NOT_FOUND');
      if (row.revision !== revision || row.status === 'closed' || row.status === status) fail(409, 'FREIGHT_DRAFT_CHANGED');
      const changed = await tx.freightRequest.update({ where: { id }, data: { status, revision: { increment: 1 } },
        select: { id: true, status: true, revision: true } });
      await tx.leopardRequestUpdate.create({ data: { requestId: id, revision: changed.revision, status, actorId } });
      await queueLeopardRequest(tx, id, changed.revision);
      const recipients = await tx.membership.findMany({ where: { organizationId: row.ownerId, userId: row.consentBy! },
        select: { userId: true } });
      for (const { userId } of recipients) {
        await tx.userNotification.createMany({ data: { userId, kind: 'leopardRequestUpdate',
          eventKey: `leopard:${id}:${changed.revision}` }, skipDuplicates: true });
      }
      return changed;
    }));
  }
}

@Module({ imports: [DatabaseModule, DirectoryModule, IdentityModule],
  controllers: [FreightController, FreightOrganizationsController, LeopardInboxController, LeopardCustomerController, LeopardCustomerStaffController],
  providers: [FreightService, LocalFreightGuard, LeopardCustomerGuard, LeopardCustomerService, LeopardDocumentGuard] })
export class FreightModule {}
