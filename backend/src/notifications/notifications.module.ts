import { Body, Controller, Get, Headers, HttpCode, Injectable, Module, Param, Post, Put, Query, Sse } from '@nestjs/common';
import { defer, distinctUntilChanged, exhaustMap, finalize, map, timer } from 'rxjs';
import { z } from 'zod';
import { Database, DatabaseModule } from '../database';
import { AuthService } from '../identity/auth.service';
import { IdentityModule } from '../identity/identity.module';
import { seal } from '../identity/private-content';
import { digest, fail, parse, uuid } from '../identity/security';
import { NotificationDeliveryWorker } from './delivery.service';
import { NotificationTemplatesController } from './notification-templates.controller';

const deviceInput = z.strictObject({ platform: z.enum(['android', 'ios', 'web']),
  token: z.string().min(16).max(512).regex(/^[A-Za-z0-9_:.\-]+$/) });

const tokenInput = deviceInput.shape.token;
const preferenceFields = { email: true, push: true, opportunities: true, opportunityCountry: true, opportunitySector: true, language: true } as const;

@Injectable()
export class NotificationsService {
  constructor(private readonly db: Database) {}

  async list(userId: string, before?: string) {
    const cursor = before ? await this.db.userNotification.findFirst({ where: { id: before, userId },
      select: { id: true, createdAt: true } }) : null;
    if (before && !cursor) fail(404, 'NOTIFICATION_UNAVAILABLE');
    const rows = await this.db.userNotification.findMany({ where: { userId, OR: cursor ? [
      { createdAt: { lt: cursor.createdAt } }, { createdAt: cursor.createdAt, id: { lt: cursor.id } },
    ] : undefined }, select: { id: true, kind: true, readAt: true, createdAt: true },
    orderBy: [{ createdAt: 'desc' }, { id: 'desc' }], take: 51 });
    const template = await this.db.notificationTemplate.findMany({ where: { kind: { in: rows.map(row => row.kind) } },
      select: { kind: true, titleEn: true, titleAr: true, bodyEn: true, bodyAr: true } });
    const templates = new Map(template.map(row => [row.kind, row]));
    return { data: rows.slice(0, 50).map(row => ({ ...row, template: templates.get(row.kind) })),
      nextCursor: rows.length > 50 ? rows[49].id : null, unread: await this.unread(userId) };
  }

  unread(userId: string) {
    return this.db.userNotification.count({ where: { userId, readAt: null } });
  }

  async mark(userId: string, id: string | undefined, read: boolean) {
    await this.db.userNotification.updateMany({ where: { userId, id, readAt: read ? null : { not: null } },
      data: { readAt: read ? new Date() : null } });
  }

  async preferences(userId: string) {
    return await this.db.notificationPreference.findUnique({ where: { userId }, select: preferenceFields }) ??
      { email: false, push: false, opportunities: false, opportunityCountry: null, opportunitySector: null, language: 'en' };
  }

  async updatePreferences(userId: string, body: unknown) {
    const settings = parse(z.strictObject({ email: z.boolean(), push: z.boolean(), opportunities: z.boolean().optional(),
      opportunityCountry: z.string().regex(/^[A-Z]{2}$/).nullish(), opportunitySector: z.string().regex(/^SEC-0[1-8]$/).nullish(),
      language: z.enum(['en', 'ar']).optional(),
    }), body);
    return this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "User" WHERE id = ${userId}::uuid FOR NO KEY UPDATE`;
      const previous = await tx.notificationPreference.findUnique({ where: { userId }, select: preferenceFields });
      const merged = { ...previous, ...Object.fromEntries(Object.entries(settings).filter(([, value]) => value !== undefined)) } as typeof settings;
      if (merged.opportunities && !merged.opportunityCountry && !merged.opportunitySector) fail(400, 'OPPORTUNITY_FILTER_REQUIRED');
      if (merged.opportunityCountry && !await tx.country.findFirst({ where: { code: merged.opportunityCountry, published: true }, select: { code: true } })) {
        fail(400, 'INVALID_OPPORTUNITY_COUNTRY');
      }
      return tx.notificationPreference.upsert({ where: { userId }, create: { userId, ...merged }, update: merged, select: preferenceFields });
    });
  }

  async register(userId: string, body: unknown) {
    if (process.env.NODE_ENV === 'production' || process.env.M7_DEVICE_REGISTRATION !== '1') fail(503, 'PUSH_REGISTRATION_DISABLED');
    const { token, platform } = parse(deviceInput, body);
    const tokenHash = digest(token);
    return this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "User" WHERE id = ${userId}::uuid FOR NO KEY UPDATE`;
      const current = await tx.notificationDevice.findFirst({ where: { userId, tokenHash }, select: { id: true } });
      if (current) return current;
      if (await tx.notificationDevice.count({ where: { userId } }) >= 10) fail(429, 'DEVICE_LIMIT_REACHED');
      const created = await tx.notificationDevice.createMany({ data: { userId, platform, tokenHash,
        tokenCiphertext: seal(Buffer.from(token), `notification-device:${userId}:${tokenHash}`) }, skipDuplicates: true });
      if (!created.count) fail(409, 'DEVICE_REGISTRATION_UNAVAILABLE');
      return tx.notificationDevice.findUniqueOrThrow({ where: { tokenHash }, select: { id: true } });
    });
  }

  async revoke(userId: string, id: string) {
    await this.db.notificationDevice.deleteMany({ where: { id, userId } });
  }

  async devices(userId: string) {
    return { data: await this.db.notificationDevice.findMany({ where: { userId },
      select: { id: true, platform: true, createdAt: true }, orderBy: { createdAt: 'desc' }, take: 10 }) };
  }

  refreshDevice(userId: string, id: string, body: unknown) {
    if (process.env.NODE_ENV === 'production' || process.env.M7_DEVICE_REGISTRATION !== '1') fail(503, 'PUSH_REGISTRATION_DISABLED');
    const { previousToken, token } = parse(z.strictObject({ previousToken: tokenInput, token: tokenInput }), body);
    return this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "User" WHERE id = ${userId}::uuid FOR NO KEY UPDATE`;
      const tokenHash = digest(token);
      const current = await tx.notificationDevice.findFirst({ where: { id, userId }, select: { tokenHash: true } });
      if (!current) fail(404, 'DEVICE_REGISTRATION_UNAVAILABLE');
      if (current.tokenHash === tokenHash) return { id };
      if (current.tokenHash !== digest(previousToken)) fail(409, 'DEVICE_TOKEN_CHANGED');
      try {
        const updated = await tx.notificationDevice.updateMany({ where: { id, userId, tokenHash: current.tokenHash }, data: {
          tokenHash, tokenCiphertext: seal(Buffer.from(token), `notification-device:${userId}:${tokenHash}`),
        } });
        if (!updated.count) fail(409, 'DEVICE_TOKEN_CHANGED');
        return { id };
      } catch (error) {
        if (typeof error === 'object' && error && 'code' in error && error.code === 'P2002') fail(409, 'DEVICE_REGISTRATION_UNAVAILABLE');
        throw error;
      }
    });
  }
}

@Controller('notifications')
class NotificationsController {
  private activeStreams = 0;

  constructor(private readonly service: NotificationsService, private readonly auth: AuthService) {}

  @Get()
  async list(@Headers('authorization') auth: string | undefined, @Query('before') before: unknown) {
    return this.service.list(await this.auth.identify(auth), before === undefined ? undefined : parse(uuid, before));
  }

  @Get('preferences')
  async preferences(@Headers('authorization') auth: string | undefined) {
    return this.service.preferences(await this.auth.identify(auth));
  }

  @Put('preferences')
  async updatePreferences(@Headers('authorization') auth: string | undefined, @Body() body: unknown) {
    return this.service.updatePreferences(await this.auth.identify(auth), body);
  }

  @Post('read-all')
  @HttpCode(204)
  async readAll(@Headers('authorization') auth: string | undefined) {
    await this.service.mark(await this.auth.identify(auth), undefined, true);
  }

  @Put(':id/read')
  @HttpCode(204)
  async read(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    const { read } = parse(z.strictObject({ read: z.boolean() }), body);
    await this.service.mark(await this.auth.identify(auth), parse(uuid, id), read);
  }

  @Post('devices')
  async register(@Headers('authorization') auth: string | undefined, @Body() body: unknown) {
    return this.service.register(await this.auth.identify(auth), body);
  }

  @Get('devices')
  async devices(@Headers('authorization') auth: string | undefined) {
    return this.service.devices(await this.auth.identify(auth));
  }

  @Put('devices/:id/token')
  async refreshDevice(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    return this.service.refreshDevice(await this.auth.identify(auth), parse(uuid, id), body);
  }

  @Post('devices/:id/revoke')
  @HttpCode(204)
  async revoke(@Headers('authorization') auth: string | undefined, @Param('id') id: string) {
    await this.service.revoke(await this.auth.identify(auth), parse(uuid, id));
  }

  @Sse('stream')
  async stream(@Headers('authorization') auth: string | undefined) {
    await this.auth.identify(auth);
    return defer(() => {
      if (this.activeStreams >= 30) fail(429, 'NOTIFICATION_STREAM_BUSY');
      this.activeStreams++;
      return timer(0, 3000).pipe(
        exhaustMap(async () => this.service.unread(await this.auth.identify(auth))),
        distinctUntilChanged(),
        map(unread => ({ data: { unread } })),
        finalize(() => this.activeStreams--),
      );
    });
  }
}

@Module({ imports: [DatabaseModule, IdentityModule], controllers: [NotificationsController, NotificationTemplatesController],
  providers: [NotificationsService, NotificationDeliveryWorker] })
export class NotificationsModule {}
