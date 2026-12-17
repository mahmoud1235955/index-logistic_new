import { getCountries } from 'libphonenumber-js';
import { AuthEmailOutbox } from './auth-email-outbox';
import { Body, Controller, Delete, Get, Headers, HttpCode, HttpException, Injectable, Module, Param, Patch, Post, Req, Res } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import type { CookieOptions, Request, Response } from 'express';
import { z } from 'zod';
import { Database, DatabaseModule } from '../database';
import { AuthService, publicProfile } from './auth.service';
import { StaffMfa } from './staff-mfa';
import { accountType, email, fail, loginPassword, name, parse, password, token, uuid } from './security';

@Injectable()
class AuthRateLimit {
  private readonly buckets = new Map<string, { hits: number; until: number }>();

  check(ip: string, group: string, limit: number) {
    const now = Date.now();
    const key = `${group}:${ip}`;
    const current = this.buckets.get(key);
    if (current && current.until > now) {
      if (current.hits >= limit) fail(429, 'RATE_LIMITED');
      current.hits++;
      return;
    }
    if (this.buckets.size >= 2048) {
      for (const [bucket, entry] of this.buckets) if (entry.until <= now) this.buckets.delete(bucket);
      if (this.buckets.size >= 2048 && !this.buckets.has(key)) fail(429, 'RATE_LIMITED');
    }
    this.buckets.set(key, { hits: 1, until: now + 60_000 });
  }
}

const otp = z.string().regex(/^\d{6}$/);
const credentials = z.strictObject({ email, password: loginPassword, staffCode: otp.optional() });
const challenge = z.strictObject({ code: token, password });
const refreshBody = z.strictObject({ refreshToken: token });
const emptyBody = z.strictObject({});
const browserCookie = '__Secure-index_browser_session';
const browserCookieOptions: CookieOptions = {
  httpOnly: true, secure: true, sameSite: 'strict', path: '/api/v1/auth',
};

function browserSession(req: Request) {
  const mode = req.get('x-index-browser-session');
  if (mode === undefined) return false;
  if (mode !== '1' || req.get('sec-fetch-site') !== 'same-origin') {
    fail(403, 'BROWSER_SESSION_ORIGIN_REQUIRED');
  }
  return true;
}

function readBrowserCookie(req: Request) {
  const cookies = (req.get('cookie') ?? '').split(';')
    .map(part => part.trim())
    .filter(part => part.startsWith(browserCookie + '='));
  if (cookies.length !== 1) return undefined;
  const parsed = token.safeParse(cookies[0].slice(browserCookie.length + 1));
  return parsed.success ? parsed.data : undefined;
}

function deliverSession(browser: boolean, res: Response, tokens: Awaited<ReturnType<AuthService['login']>>) {
  if (!browser) return tokens;
  res.cookie(browserCookie, tokens.refreshToken, browserCookieOptions);
  return { accessToken: tokens.accessToken, expiresIn: tokens.expiresIn };
}

@ApiTags('Authentication')
@Controller('auth')
class AuthController {
  constructor(private readonly auth: AuthService, private readonly rate: AuthRateLimit, private readonly staff: StaffMfa) {}

  @Post('register')
  @HttpCode(202)
  async register(@Req() req: Request, @Body() body: unknown) {
    this.rate.check(req.ip ?? 'local', 'email', 8);
    await this.auth.register(parse(z.strictObject({ email, name, password }), body));
    return { status: 'requestAccepted' };
  }

  @Post('verify-email')
  @HttpCode(204)
  async verify(@Req() req: Request, @Body() body: unknown) {
    this.rate.check(req.ip ?? 'local', 'credentials', 15);
    const input = parse(challenge, body);
    await this.auth.verifyEmail(input.code, input.password);
  }

  @Post('login')
  @HttpCode(200)
  async login(@Req() req: Request, @Body() body: unknown, @Res({ passthrough: true }) res: Response) {
    this.rate.check(req.ip ?? 'local', 'credentials', 15);
    const browser = browserSession(req);
    const input = parse(credentials, body);
    const tokens = await this.auth.login(input.email, input.password, input.staffCode);
    return deliverSession(browser, res, tokens);
  }

  @Post('staff-mfa/enroll')
  @HttpCode(200)
  async enroll(@Req() req: Request, @Headers('authorization') auth: string | undefined, @Body() body: unknown) {
    this.rate.check(req.ip ?? 'local', 'staff-mfa', 8);
    return this.staff.start(await this.auth.identify(auth), parse(z.strictObject({ password: loginPassword }), body).password);
  }

  @Post('staff-mfa/confirm')
  @HttpCode(204)
  async confirm(@Req() req: Request, @Headers('authorization') auth: string | undefined, @Body() body: unknown) {
    this.rate.check(req.ip ?? 'local', 'staff-mfa', 8);
    const session = await this.auth.session(auth);
    await this.staff.confirm(session.userId, session.id, parse(z.strictObject({ code: otp }), body).code);
  }

  @Post('refresh')
  @HttpCode(200)
  async refresh(@Req() req: Request, @Body() body: unknown, @Res({ passthrough: true }) res: Response) {
    this.rate.check(req.ip ?? 'local', 'session', 45);
    if (!browserSession(req)) return this.auth.refresh(parse(refreshBody, body).refreshToken);
    parse(emptyBody, body);
    const code = readBrowserCookie(req);
    if (!code) fail(401, 'INVALID_SESSION');
    try {
      return deliverSession(true, res, await this.auth.refresh(code));
    } catch (error) {
      if (error instanceof HttpException && error.getStatus() === 401) {
        res.clearCookie(browserCookie, browserCookieOptions);
      }
      throw error;
    }
  }

  @Post('logout')
  @HttpCode(204)
  async logout(@Req() req: Request, @Body() body: unknown, @Res({ passthrough: true }) res: Response) {
    this.rate.check(req.ip ?? 'local', 'session', 45);
    if (!browserSession(req)) {
      await this.auth.logout(parse(refreshBody, body).refreshToken);
      return;
    }
    parse(emptyBody, body);
    const code = readBrowserCookie(req);
    if (code) await this.auth.logout(code);
    res.clearCookie(browserCookie, browserCookieOptions);
  }

  @Post('forgot-password')
  @HttpCode(202)
  async forgot(@Req() req: Request, @Body() body: unknown) {
    this.rate.check(req.ip ?? 'local', 'email', 8);
    await this.auth.requestReset(parse(z.strictObject({ email }), body).email);
    return { status: 'requestAccepted' };
  }

  @Post('reset-password')
  @HttpCode(204)
  async reset(@Req() req: Request, @Body() body: unknown, @Res({ passthrough: true }) res: Response) {
    this.rate.check(req.ip ?? 'local', 'credentials', 15);
    const browser = browserSession(req);
    const input = parse(challenge, body);
    await this.auth.reset(input.code, input.password);
    if (browser) res.clearCookie(browserCookie, browserCookieOptions);
  }
}

@ApiTags('Profile')
@ApiBearerAuth()
@Controller('me')
class ProfileController {
  constructor(private readonly auth: AuthService, private readonly db: Database) {}

  @Get()
  async get(@Headers('authorization') authorization: string | undefined) {
    const id = await this.auth.identify(authorization);
    const profile = await this.db.user.findUnique({ where: { id }, select: publicProfile });
    if (!profile) fail(401, 'INVALID_SESSION');
    return profile;
  }

  @Get('profile-options')
  async options(@Headers('authorization') authorization: string | undefined) {
    await this.auth.identify(authorization);
    const ar = new Intl.DisplayNames('ar', { type: 'region' });
    const en = new Intl.DisplayNames('en', { type: 'region' });
    return {
      countries: getCountries().map(code => ({ code, nameAr: ar.of(code), nameEn: en.of(code) })),
      sectors: await this.db.sector.findMany({ orderBy: { id: 'asc' }, select: { id: true, nameAr: true, nameEn: true } }),
    };
  }

  @Patch()
  async update(@Headers('authorization') authorization: string | undefined, @Body() body: unknown) {
    const id = await this.auth.identify(authorization);
    const data = parse(z.strictObject({
      name, accountType: accountType.nullable().optional(),
      accountKind: z.enum(['individual', 'business']).optional(),
      profileCountryCode: z.enum(getCountries()).nullable().optional(),
      jobTitle: z.string().trim().min(1).max(120).nullable().optional(),
      businessActivity: z.string().trim().min(1).max(300).nullable().optional(),
      businessSectorIds: z.array(z.string().regex(/^SEC-0[1-8]$/)).max(8)
        .refine(ids => new Set(ids).size === ids.length).optional(),
    }), body);
    if (data.businessSectorIds?.length &&
        await this.db.sector.count({ where: { id: { in: data.businessSectorIds } } }) !== data.businessSectorIds.length) {
      fail(400, 'UNKNOWN_SECTOR');
    }
    return this.db.user.update({ where: { id }, data, select: publicProfile });
  }
}

@ApiTags('Organizations')
@ApiBearerAuth()
@Controller('organizations')
class OrganizationsController {
  constructor(private readonly auth: AuthService, private readonly db: Database) {}

  @Get()
  async list(@Headers('authorization') authorization: string | undefined) {
    const userId = await this.auth.identify(authorization);
    return this.db.membership.findMany({
      where: { userId }, select: { role: true, organization: { select: { id: true, name: true } } },
      orderBy: { organizationId: 'asc' }, take: 100,
    });
  }

  @Post()
  async create(@Headers('authorization') authorization: string | undefined, @Body() body: unknown) {
    const userId = await this.auth.identify(authorization);
    const data = parse(z.strictObject({ name }), body);
    return this.db.organization.create({
      data: { ...data, memberships: { create: { userId, role: 'owner' } } },
      select: { id: true, name: true },
    });
  }

  @Get(':id')
  async get(@Headers('authorization') authorization: string | undefined, @Param('id') id: string) {
    const userId = await this.auth.identify(authorization);
    const membership = await this.db.membership.findUnique({
      where: { organizationId_userId: { organizationId: parse(uuid, id), userId } },
      select: { role: true, organization: { select: { id: true, name: true } } },
    });
    if (!membership) fail(404, 'ORGANIZATION_NOT_FOUND');
    return membership;
  }

  @Get(':id/members')
  async members(@Headers('authorization') authorization: string | undefined, @Param('id') id: string) {
    const userId = await this.auth.identify(authorization);
    const organizationId = parse(uuid, id);
    const membership = await this.get(authorization, id);
    const rows = await this.db.membership.findMany({
      where: { organizationId, organization: { memberships: { some: { userId } } } },
      select: { userId: true, role: true, user: { select: { name: true } } },
      orderBy: { userId: 'asc' },
    });
    return rows.map(row => ({ ...row, manageable: row.role !== 'owner' &&
      (membership.role === 'owner' || (membership.role === 'admin' && row.role === 'member')) }));
  }

  @Patch(':id')
  async rename(@Headers('authorization') authorization: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    const userId = await this.auth.identify(authorization);
    const organizationId = parse(uuid, id);
    const data = parse(z.strictObject({ name }), body);
    const updated = await this.db.organization.updateMany({ where: { id: organizationId,
      memberships: { some: { userId, role: 'owner' } } }, data });
    if (!updated.count) fail(404, 'ORGANIZATION_NOT_FOUND');
    return { id: organizationId, name: data.name };
  }

  @Post(':id/members')
  async add(@Headers('authorization') authorization: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    const userId = await this.auth.identify(authorization);
    const organizationId = parse(uuid, id);
    const input = parse(z.strictObject({ email, role: z.enum(['admin', 'member']) }), body);
    return this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "Organization" WHERE id = ${organizationId}::uuid FOR UPDATE`;
      const caller = await tx.membership.findUnique({ where: { organizationId_userId: { organizationId, userId } } });
      if (!caller) fail(404, 'ORGANIZATION_NOT_FOUND');
      if (caller.role === 'member' || (input.role === 'admin' && caller.role !== 'owner')) fail(403, 'FORBIDDEN');
      const member = await tx.user.findUnique({ where: { email: input.email }, select: { id: true, emailVerifiedAt: true } });
      if (!member?.emailVerifiedAt) fail(404, 'MEMBER_NOT_FOUND');
      const where = { organizationId_userId: { organizationId, userId: member.id } };
      if (await tx.membership.findUnique({ where })) fail(409, 'MEMBERSHIP_EXISTS');
      return tx.membership.create({ data: { organizationId, userId: member.id, role: input.role },
        select: { userId: true, role: true } });
    });
  }

  @Delete(':id/members/:memberId')
  @HttpCode(204)
  async remove(@Headers('authorization') authorization: string | undefined, @Param('id') id: string, @Param('memberId') target: string) {
    const userId = await this.auth.identify(authorization);
    const organizationId = parse(uuid, id);
    const memberId = parse(uuid, target);
    await this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "Organization" WHERE id = ${organizationId}::uuid FOR UPDATE`;
      const caller = await tx.membership.findUnique({ where: { organizationId_userId: { organizationId, userId } } });
      if (!caller) fail(404, 'ORGANIZATION_NOT_FOUND');
      if (caller.role === 'member') fail(403, 'FORBIDDEN');
      const where = { organizationId_userId: { organizationId, userId: memberId } };
      const member = await tx.membership.findUnique({ where });
      if (!member) fail(404, 'MEMBER_NOT_FOUND');
      if (member.role === 'owner' || (caller.role === 'admin' && member.role !== 'member')) fail(403, 'FORBIDDEN');
      await tx.membership.delete({ where });
    });
  }
}

@Module({
  imports: [DatabaseModule],
  controllers: [AuthController, ProfileController, OrganizationsController],
  providers: [AuthService, AuthRateLimit, StaffMfa, AuthEmailOutbox],
  exports: [AuthService],
})
export class IdentityModule {}
