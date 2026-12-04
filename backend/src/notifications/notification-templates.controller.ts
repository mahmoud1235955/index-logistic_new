import { Body, Controller, Get, Headers, Param, Put } from '@nestjs/common';
import { z } from 'zod';
import { Database } from '../database';
import { NotificationKind } from '../generated/prisma/client';
import { AuthService } from '../identity/auth.service';
import { fail, parse } from '../identity/security';

const kindInput = z.enum(NotificationKind);
const copy = (max: number, script: RegExp) => z.string().trim().min(2).max(max)
  .refine(text => script.test(text) && /^[\p{L}\p{M} .،؛!؟'-]+$/u.test(text));
const templateInput = z.strictObject({ revision: z.number().int().min(0), titleEn: copy(80, /[a-z]/i), bodyEn: copy(200, /[a-z]/i),
  titleAr: copy(80, /\p{Script=Arabic}/u), bodyAr: copy(200, /\p{Script=Arabic}/u) });

@Controller('notifications/templates')
export class NotificationTemplatesController {
  constructor(private readonly db: Database, private readonly auth: AuthService) {}

  private async actor(auth: string | undefined) {
    if (process.env.NODE_ENV === 'production') fail(503, 'NOTIFICATION_TEMPLATE_EDIT_DISABLED');
    const { userId } = await this.auth.identifyStaff(auth, true);
    const staff = await this.db.user.findUnique({ where: { id: userId }, select: { billingAdministrator: true } });
    if (!staff?.billingAdministrator) fail(403, 'NOTIFICATION_TEMPLATE_ADMIN_REQUIRED');
    return userId;
  }

  @Get()
  async list(@Headers('authorization') auth: string | undefined) {
    await this.actor(auth);
    return { kinds: Object.values(NotificationKind), data: await this.db.notificationTemplate.findMany() };
  }

  @Get(':kind/history')
  async history(@Headers('authorization') auth: string | undefined, @Param('kind') raw: string) {
    await this.actor(auth);
    return { data: await this.db.notificationTemplateAudit.findMany({ where: { kind: parse(kindInput, raw) },
      orderBy: { revision: 'desc' }, take: 50 }) };
  }

  @Put(':kind')
  async save(@Headers('authorization') auth: string | undefined, @Param('kind') raw: string, @Body() body: unknown) {
    const actorId = await this.actor(auth);
    const kind = parse(kindInput, raw);
    const { revision, ...content } = parse(templateInput, body);
    return this.db.$transaction(async tx => {
      await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtextextended(${'notification-template:' + kind}, 0))`;
      const previous = await tx.notificationTemplate.findUnique({ where: { kind }, select: { revision: true } });
      if ((previous?.revision ?? 0) !== revision) fail(409, 'NOTIFICATION_TEMPLATE_CHANGED');
      const update = { ...content, revision: revision + 1 };
      const template = await tx.notificationTemplate.upsert({ where: { kind }, create: { kind, ...update }, update });
      await tx.notificationTemplateAudit.create({ data: { kind, revision: template.revision, actorId, content } });
      return template;
    });
  }
}
