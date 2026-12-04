import { Body, Controller, Get, Headers, HttpCode, Injectable, Module, Param, Post } from '@nestjs/common';
import { z } from 'zod';
import { Database, DatabaseModule } from '../database';
import { directoryWrite } from '../directory/manage-directory.controller';
import type { CompanyClaim, Prisma } from '../generated/prisma/client';
import { AuthService } from '../identity/auth.service';
import { IdentityModule } from '../identity/identity.module';
import { fail, parse, uuid } from '../identity/security';

const decision = z.strictObject({
  action: z.enum(['approve', 'reject', 'requestEvidence', 'revoke']),
  reason: z.enum(['authorityConfirmed', 'insufficientEvidence', 'authorityWithdrawn', 'authorityDisputed']),
});
const noPayload = z.union([z.undefined(), z.strictObject({})]);
const open = ['pending', 'needsEvidence', 'approved', 'disputed', 'appealed'] as const;
const claimView = {
  id: true, companyId: true, state: true, updatedAt: true,
  company: { select: { nameAr: true, nameEn: true } },
  events: { orderBy: { id: 'desc' }, take: 40, select: { action: true, reason: true, createdAt: true } },
} satisfies Prisma.CompanyClaimSelect;

@Injectable()
class Claims {
  private readonly attempts = new Map<string, { until: number; count: number }>();

  constructor(private readonly db: Database) {}

  attempt(actorId: string) {
    const now = Date.now();
    const current = this.attempts.get(actorId);
    if (current && current.until > now) {
      if (current.count >= 30) fail(429, 'CLAIM_RATE_LIMITED');
      current.count++;
      return;
    }
    if (this.attempts.size >= 2048) {
      for (const [id, value] of this.attempts) if (value.until <= now) this.attempts.delete(id);
      if (this.attempts.size >= 2048) fail(429, 'CLAIM_RATE_LIMITED');
    }
    this.attempts.set(actorId, { until: now + 60_000, count: 1 });
  }

  private async rate(tx: Prisma.TransactionClient, actorId: string, submissions = false) {
    await tx.$queryRaw`SELECT id FROM "User" WHERE id=${actorId}::uuid FOR NO KEY UPDATE`;
    const since = new Date(Date.now() - (submissions ? 86_400_000 : 60_000));
    const count = await tx.claimEvent.count({ where: {
      actorId, createdAt: { gte: since }, action: submissions ? 'submitted' : undefined,
    } });
    if (count >= (submissions ? 5 : 20)) fail(429, 'CLAIM_RATE_LIMITED');
  }

  private log(tx: Prisma.TransactionClient, claimId: string, actorId: string, action: string, reason?: string, evidenceId?: string) {
    return tx.claimEvent.create({ data: { claimId, actorId, action, reason, evidenceId } });
  }

  async reviewer(actorId: string, tx: Prisma.TransactionClient = this.db) {
    const user = await tx.user.findUnique({ where: { id: actorId }, select: { claimReviewer: true } });
    if (!user?.claimReviewer) fail(403, 'CLAIM_REVIEW_REQUIRED');
  }

  async submit(actorId: string, companyId: string) {
    this.attempt(actorId);
    return directoryWrite(() => this.db.$transaction(async tx => {
      await this.rate(tx, actorId, true);
      const company = await tx.$queryRaw<{ id: string }[]>`SELECT id FROM "Company" WHERE id=${companyId}::uuid FOR UPDATE`;
      if (!company.length || !(await tx.$queryRaw<{ id: string }[]>`SELECT v.id FROM b5_company_search v
        JOIN "Company" c ON c.id = v.id WHERE v.id=${companyId}::uuid AND NOT EXISTS (
          SELECT 1 FROM "CommercialProfile" p WHERE p."organizationId" = c."organizationId"
            AND (p.role = 'importer' OR p."secondaryRole" = 'importer')
        )`).length) {
        fail(404, 'COMPANY_NOT_FOUND');
      }
      const existing = await tx.companyClaim.findUnique({ where: { companyId_applicantId: { companyId, applicantId: actorId } } });
      if (existing) fail(409, 'CLAIM_ALREADY_EXISTS');
      if (await tx.companyClaim.findFirst({ where: { companyId, state: { in: [...open] } }, select: { id: true } })) {
        fail(409, 'CLAIM_UNAVAILABLE');
      }
      const row = await tx.companyClaim.create({ data: { companyId, applicantId: actorId } });
      await this.log(tx, row.id, actorId, 'submitted');
      return { id: row.id, state: row.state };
    }));
  }

  async list(actorId: string) {
    const rows = await this.db.companyClaim.findMany({ where: { applicantId: actorId }, select: { ...claimView,
      company: { select: { ...claimView.company.select, organization: { select: { commercialProfile: { select: { role: true, secondaryRole: true } } } } } },
    },
      orderBy: [{ updatedAt: 'desc' }, { id: 'asc' }], take: 50 });
    return rows.map(({ company: { organization, ...name }, ...claim }) => ({ ...claim,
      company: [organization.commercialProfile?.role, organization.commercialProfile?.secondaryRole].includes('importer')
        ? { nameAr: 'مستورد محمي', nameEn: 'Protected importer' } : name,
    }));
  }

  async queue(actorId: string) {
    await this.reviewer(actorId);
    return this.db.companyClaim.findMany({
      where: { applicantId: { not: actorId }, company: { organization: {
        memberships: { none: { userId: actorId } },
      } }, state: { in: [...open] } },
      select: claimView, orderBy: [{ updatedAt: 'desc' }, { id: 'asc' }], take: 50,
    });
  }

  async applicantAction(actorId: string, id: string, action: 'appeal' | 'resubmit' | 'correction') {
    return this.transaction(actorId, id, async (tx, row) => {
      if (row.applicantId !== actorId) fail(404, 'CLAIM_NOT_FOUND');
      if (action === 'correction') {
        await this.active(tx, row);
        await this.log(tx, id, actorId, 'correctionRequested');
        return { id, state: row.state };
      }
      if (action === 'appeal' ? !['rejected', 'revoked'].includes(row.state) : row.state !== 'needsEvidence') {
        fail(409, 'CLAIM_INVALID_TRANSITION');
      }
      if (await tx.companyClaim.findFirst({ where: {
        companyId: row.companyId, id: { not: id }, state: { in: [...open] },
      }, select: { id: true } })) fail(409, 'CLAIM_UNAVAILABLE');
      const state = action === 'appeal' ? 'appealed' : 'pending';
      await tx.companyClaim.update({ where: { id }, data: { state } });
      await this.log(tx, id, actorId, action);
      return { id, state };
    });
  }

  async dispute(actorId: string, companyId: string) {
    this.attempt(actorId);
    return directoryWrite(() => this.db.$transaction(async tx => {
      await this.rate(tx, actorId);
      const company = await tx.company.findUnique({ where: { id: companyId }, select: { organizationId: true } });
      if (!company) fail(404, 'COMPANY_NOT_FOUND');
      await tx.$queryRaw`SELECT id FROM "Organization" WHERE id=${company.organizationId}::uuid FOR UPDATE`;
      if (!(await tx.$queryRaw<{ id: string }[]>`SELECT id FROM "Company" WHERE id=${companyId}::uuid FOR UPDATE`).length) {
        fail(404, 'COMPANY_NOT_FOUND');
      }
      const membership = await tx.membership.findUnique({ where: {
        organizationId_userId: { organizationId: company.organizationId, userId: actorId },
      } });
      if (!membership || membership.role === 'member') fail(404, 'COMPANY_NOT_FOUND');
      const row = await tx.companyClaim.findFirst({ where: { companyId, state: 'approved' } });
      if (!row) fail(409, 'CLAIM_INVALID_TRANSITION');
      await tx.companyClaim.update({ where: { id: row.id }, data: { state: 'disputed' } });
      await this.log(tx, row.id, actorId, 'disputed', 'authorityDisputed');
      return { state: 'disputed' };
    }));
  }

  decide(actorId: string, id: string, input: z.infer<typeof decision>) {
    return this.transaction(actorId, id, async (tx, row) => {
      await this.reviewer(actorId, tx);
      if (row.applicantId === actorId) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
      const company = await tx.company.findUniqueOrThrow({ where: { id: row.companyId }, select: { organizationId: true } });
      if (await tx.membership.findUnique({ where: {
        organizationId_userId: { organizationId: company.organizationId, userId: actorId },
      } })) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
      if (await tx.claimEvent.findFirst({ where: { claimId: id, actorId, action: { in: ['reject', 'revoke'] } } }) ||
          (row.state === 'disputed' && row.decisionBy === actorId)) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
      const { action, reason } = input;
      const activeDecision = ['pending', 'needsEvidence', 'appealed', 'disputed'].includes(row.state);
      if (action === 'revoke' ? !['approved', 'disputed'].includes(row.state) : !activeDecision) {
        fail(409, 'CLAIM_INVALID_TRANSITION');
      }
      const expected = { approve: 'authorityConfirmed', reject: 'insufficientEvidence',
        requestEvidence: 'insufficientEvidence', revoke: 'authorityWithdrawn' };
      if (reason !== expected[action]) fail(400, 'INVALID_DECISION_REASON');
      const evidenceId = action === 'approve' ? (await this.proof(tx, row, actorId)).id : undefined;
      const state = { approve: 'approved', reject: 'rejected', requestEvidence: 'needsEvidence', revoke: 'revoked' } as const;
      await tx.companyClaim.update({ where: { id }, data: {
        state: state[action], decisionBy: action === 'requestEvidence' ? undefined : actorId, evidenceId,
      } });
      await this.log(tx, id, actorId, action, reason, evidenceId);
      return { id, state: state[action] };
    });
  }

  async status(actorId: string, id: string) {
    const row = await this.db.companyClaim.findFirst({ where: { id, applicantId: actorId } });
    if (!row) fail(404, 'CLAIM_NOT_FOUND');
    return this.active(this.db, row);
  }

  private async active(tx: Prisma.TransactionClient, row: CompanyClaim) {
    if (row.state !== 'approved' || !row.evidenceId || !row.decisionBy) fail(403, 'REPRESENTATION_INACTIVE');
    const record = await this.proof(tx, row, row.decisionBy, row.evidenceId);
    return { companyId: row.companyId, verifiedRepresentative: true, expiresAt: record.expiresAt };
  }

  private async proof(tx: Prisma.TransactionClient, row: CompanyClaim, reviewer: string, evidenceId?: string) {
    if (process.env.NODE_ENV === 'production') fail(503, 'CLAIM_VERIFICATION_UNAVAILABLE');
    const applicant = await tx.user.findUnique({
      where: { id: row.applicantId }, select: { email: true, emailVerifiedAt: true },
    });
    const domain = applicant?.email.split('@').at(-1)?.toLowerCase();
    const evidence = domain && applicant?.emailVerifiedAt ? await tx.representationEvidence.findFirst({
      where: {
        id: evidenceId, companyId: row.companyId, applicantId: row.applicantId, domain,
        verifiedAt: { lte: new Date() }, expiresAt: { gt: new Date() }, revokedAt: null,
        verifiedBy: { notIn: [row.applicantId, reviewer] },
        OR: [{ claim: null }, { claim: { id: row.id } }],
      }, orderBy: [{ verifiedAt: 'desc' }, { id: 'asc' }], select: { id: true, expiresAt: true },
    }) : null;
    const visible = await tx.$queryRaw<{ id: string }[]>`SELECT id FROM b5_company_search WHERE id=${row.companyId}::uuid`;
    if (!evidence || !visible.length) fail(409, 'TRUSTED_EVIDENCE_REQUIRED');
    return evidence;
  }

  private transaction<T>(actorId: string, id: string, work: (tx: Prisma.TransactionClient, row: CompanyClaim) => Promise<T>) {
    this.attempt(actorId);
    return directoryWrite(() => this.db.$transaction(async tx => {
      await this.rate(tx, actorId);
      const query = await tx.companyClaim.findUnique({ where: { id }, select: { companyId: true } });
      if (!query) fail(404, 'CLAIM_NOT_FOUND');
      const company = await tx.company.findUniqueOrThrow({ where: { id: query.companyId }, select: { organizationId: true } });
      await tx.$queryRaw`SELECT id FROM "Organization" WHERE id=${company.organizationId}::uuid FOR UPDATE`;
      await tx.$queryRaw`SELECT id FROM "Company" WHERE id=${query.companyId}::uuid FOR UPDATE`;
      const row = await tx.companyClaim.findUniqueOrThrow({ where: { id } });
      return work(tx, row);
    }));
  }
}

@Controller('company-claims')
class ClaimController {
  constructor(private readonly claims: Claims, private readonly auth: AuthService) {}

  @Get()
  async list(@Headers('authorization') auth: string | undefined) {
    return { data: await this.claims.list(await this.auth.identify(auth)) };
  }

  @Get('review')
  async queue(@Headers('authorization') auth: string | undefined) {
    return { data: await this.claims.queue((await this.auth.identifyStaff(auth)).userId) };
  }

  @Post('company/:id')
  async submit(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown,
    @Headers('content-type') contentType?: string) {
    const actor = await this.auth.identify(auth);
    if (contentType && !/^application\/json(?:;|$)/i.test(contentType)) fail(415, 'CLAIM_UPLOADS_DISABLED');
    parse(noPayload, body);
    return this.claims.submit(actor, parse(uuid, id));
  }

  @Post('company/:id/dispute')
  @HttpCode(200)
  async dispute(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    parse(noPayload, body);
    return this.claims.dispute(await this.auth.identify(auth), parse(uuid, id));
  }

  @Get(':id/representation')
  async status(@Headers('authorization') auth: string | undefined, @Param('id') id: string) {
    return this.claims.status(await this.auth.identify(auth), parse(uuid, id));
  }

  @Post(':id/decision')
  @HttpCode(200)
  async decide(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    const input = parse(decision, body);
    if (process.env.NODE_ENV === 'production' && input.action === 'approve') {
      await this.auth.identify(auth);
      fail(503, 'CLAIM_VERIFICATION_UNAVAILABLE');
    }
    return this.claims.decide((await this.auth.identifyStaff(auth)).userId, parse(uuid, id), input);
  }

  @Post(':id/actions/:action')
  @HttpCode(200)
  async action(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Param('action') action: string, @Body() body: unknown) {
    parse(noPayload, body);
    return this.claims.applicantAction(await this.auth.identify(auth), parse(uuid, id),
      parse(z.enum(['appeal', 'resubmit', 'correction']), action));
  }
}

@Module({ imports: [DatabaseModule, IdentityModule], controllers: [ClaimController], providers: [Claims] })
export class ClaimsModule {}
