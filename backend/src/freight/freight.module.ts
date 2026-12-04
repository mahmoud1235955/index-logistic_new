import { Body, CanActivate, Controller, Get, Headers, HttpCode, Injectable, Module, Param, Post, Put, UseGuards } from '@nestjs/common';
import { z } from 'zod';
import { Database, DatabaseModule } from '../database';
import { DirectoryModule } from '../directory/directory.module';
import { DirectoryAccess, directoryWrite } from '../directory/manage-directory.controller';
import type { Prisma } from '../generated/prisma/client';
import { AuthService } from '../identity/auth.service';
import { IdentityModule } from '../identity/identity.module';
import { fail, parse, uuid } from '../identity/security';
import { notify } from '../notifications/notification-events';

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
  services: z.array(z.enum(['pickup', 'clearance', 'insurance', 'storage', 'delivery'])).max(5),
});
const requestVersion = z.number().int().positive();
const leopardService = z.enum(['sea', 'air', 'road', 'customs', 'logistics', 'feed']);
const submitInput = z.strictObject({
  revision: requestVersion, providerIds: z.array(uuid).min(1).max(5).refine(ids => new Set(ids).size === ids.length).optional(), leopardConsent: z.literal('leopard-local-v1').optional(),
});
const quotationInput = z.strictObject({
  previousVersion: z.number().int().nonnegative(), currency: z.string().regex(/^[A-Z]{3}$/),
  amount: positive, terms: text(700).pipe(z.string().min(1)),
  validUntil: z.iso.datetime({ offset: true }).transform(v => new Date(v)).refine(v => v > new Date()),
});
const quoteFields = { providerId: true, version: true, currency: true, amount: true, terms: true, validUntil: true, createdAt: true } as const;

@Injectable()
class LocalFreightGuard implements CanActivate {
  canActivate() {
    if (process.env.NODE_ENV === 'production') fail(503, 'FREIGHT_LOCAL_ONLY');
    return true;
  }
}

@Injectable()
class FreightService {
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
        select: { id: true, ownerId: true, status: true, leopardService: true, consentAt: true,
          payload: true, revision: true, submittedAt: true, quotes: { select: quoteFields, orderBy: { version: 'desc' } } } });
      if (!row) fail(404, 'FREIGHT_REQUEST_NOT_FOUND');
      return { ...row, quotes: row.ownerId === org ? row.quotes : row.quotes.filter(quote => quote.providerId === org) };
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
      this.editable(row, org, revision);
      return tx.freightRequest.update({ where: { id }, data: { payload, revision: { increment: 1 } },
        select: { id: true, revision: true, status: true } });
    });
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
      if (row.status === 'submitted' && row.revision === input.revision + 1) {
        const recipients = input.providerIds ?? [];
        const sameRecipients = recipients.length === row.providerIds.length &&
          recipients.every(recipient => row.providerIds.includes(recipient));
        const sameConsent = row.leopardService
          ? !!input.leopardConsent && !!row.consentAt && row.consentBy === actor
          : input.leopardConsent === undefined;
        if (sameRecipients && sameConsent) return { id, revision: row.revision, status: row.status };
      }
      this.editable(row, org, input.revision);
      const { fields, packages, mode } = parse(draft, row.payload);
      if (!fields.origin || !fields.destination || !fields.cargo || !packages.length || !mode) fail(400, 'FREIGHT_INCOMPLETE');
      parse(z.array(packageGroup).min(1), packages);
      if (row.leopardService) {
        if (!input.leopardConsent || input.providerIds) fail(400, 'LEOPARD_CONSENT_REQUIRED');
      } else {
        if (input.leopardConsent || !input.providerIds || input.providerIds.includes(org)) fail(400, 'FREIGHT_PROVIDER_REQUIRED');
        if (await tx.organization.count({ where: { id: { in: input.providerIds } } }) !== input.providerIds.length) fail(404, 'FREIGHT_PROVIDER_UNAVAILABLE');
      }
      const now = new Date();
      return tx.freightRequest.update({ where: { id }, data: { status: 'submitted', providerIds: input.providerIds,
        submittedAt: now, consentAt: row.leopardService ? now : undefined, consentBy: row.leopardService ? actor : undefined,
        revision: { increment: 1 } }, select: { id: true, revision: true, status: true } });
    });
  }

  close(actor: string, org: string, id: string) {
    return this.write(async tx => {
      const row = await this.locked(tx, actor, org, id);
      if (row.ownerId !== org) fail(404, 'FREIGHT_REQUEST_NOT_FOUND');
      if (row.status !== 'closed') await tx.freightRequest.update({ where: { id }, data: { status: 'closed', revision: { increment: 1 } } });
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

@Module({ imports: [DatabaseModule, DirectoryModule, IdentityModule], controllers: [FreightController, FreightOrganizationsController], providers: [FreightService, LocalFreightGuard] })
export class FreightModule {}
