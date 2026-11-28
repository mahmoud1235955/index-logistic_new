import { Body, CanActivate, Controller, ExecutionContext, Get, HttpCode, Injectable, Module, Param, Post, Req, Res, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import type { Request, Response } from 'express';
import { createHash, randomUUID } from 'node:crypto';
import { z } from 'zod';
import { Database, DatabaseModule } from '../database';
import type { Prisma } from '../generated/prisma/client';
import { AuthService } from '../identity/auth.service';
import { IdentityModule } from '../identity/identity.module';
import { openPrivate, seal } from '../identity/private-content';
import { digest, fail, issueToken, parse, token, uuid } from '../identity/security';
import { staffMfaValid } from '../identity/staff-mfa';
import { scanDocument } from './clamav';

type Session = Awaited<ReturnType<AuthService['session']>>;
type EvidenceRequest = Request & { authenticated: Session };
const maxBytes = 2 * 1024 * 1024;
const metadata = { id: true, claimId: true, status: true, byteLength: true,
  createdAt: true, scannedAt: true, retainUntil: true } as const;

@Injectable()
class LocalEvidenceGuard implements CanActivate {
  constructor(private readonly auth: AuthService) {}
  async canActivate(context: ExecutionContext) {
    if (process.env.NODE_ENV === 'production') fail(503, 'EVIDENCE_LOCAL_ONLY');
    const req = context.switchToHttp().getRequest<EvidenceRequest>();
    req.authenticated = await this.auth.session(req.headers.authorization);
    return true;
  }
}

@Injectable()
class EvidenceService {
  constructor(private readonly db: Database) {}

  private async document(tx: Prisma.TransactionClient, id: string) {
    await tx.$queryRaw`SELECT id FROM "EvidenceDocument" WHERE id=${id}::uuid FOR UPDATE`;
    const row = await tx.evidenceDocument.findUnique({ where: { id }, include: { claim: {
      include: { company: { select: { organizationId: true } } },
    } } });
    if (!row) fail(404, 'EVIDENCE_NOT_FOUND');
    return row;
  }

  private async staff(tx: Prisma.TransactionClient, session: Session, flag: 'evidenceOfficer' | 'claimReviewer') {
    const user = await tx.user.findUnique({ where: { id: session.userId }, select: { [flag]: true, emailVerifiedAt: true } });
    if (!user?.[flag] || !user.emailVerifiedAt || !staffMfaValid(session.staffMfaAt)) fail(403, 'EVIDENCE_STAFF_MFA_REQUIRED');
  }

  private async independent(tx: Prisma.TransactionClient, actor: string, applicant: string, organizationId: string) {
    if (actor === applicant || await tx.membership.findUnique({
      where: { organizationId_userId: { organizationId, userId: actor } },
    })) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
  }

  private async scope(tx: Prisma.TransactionClient, session: Session, row: Awaited<ReturnType<EvidenceService['document']>>) {
    if (row.applicantId === session.userId) return;
    if (row.assignedOfficerId !== session.userId) fail(404, 'EVIDENCE_NOT_FOUND');
    await this.staff(tx, session, 'evidenceOfficer');
    await this.independent(tx, session.userId, row.applicantId, row.claim.company.organizationId);
  }

  private event(tx: Prisma.TransactionClient, id: string, actorId: string, action: string) {
    return tx.evidenceDocumentEvent.create({ data: { documentId: id, actorId, action } });
  }

  private readable(row: { status: string; retainUntil: Date; encryptedContent: Uint8Array | null }) {
    if (row.status !== 'clean' || !row.encryptedContent || row.retainUntil <= new Date()) fail(409, 'EVIDENCE_UNAVAILABLE');
    return row.encryptedContent;
  }

  async list(session: Session, claimId: string) {
    return this.db.$transaction(async tx => {
      const claim = await tx.companyClaim.findUnique({ where: { id: claimId }, select: {
        applicantId: true, company: { select: { organizationId: true } },
      } });
      if (!claim) fail(404, 'CLAIM_NOT_FOUND');
      if (claim.applicantId !== session.userId) {
        await this.staff(tx, session, 'claimReviewer');
        await this.independent(tx, session.userId, claim.applicantId, claim.company.organizationId);
      }
      return { data: await tx.evidenceDocument.findMany({ where: { claimId }, select: metadata,
        orderBy: { createdAt: 'desc' }, take: 20 }) };
    });
  }

  assigned(session: Session) {
    return this.db.$transaction(async tx => {
      await this.staff(tx, session, 'evidenceOfficer');
      return { data: await tx.evidenceDocument.findMany({ where: { assignedOfficerId: session.userId,
        claim: { company: { organization: { memberships: { none: { userId: session.userId } } } } } },
        select: metadata, orderBy: { createdAt: 'desc' }, take: 40 }) };
    });
  }

  async upload(session: Session, claimId: string, file: Express.Multer.File | undefined) {
    if (!file || !['application/pdf', 'application/octet-stream'].includes(file.mimetype) || file.size < 10 || file.size > maxBytes ||
        !/^%PDF-(?:1\.[0-7]|2\.0)(?:\r|\n)/.test(file.buffer.subarray(0, 12).toString('ascii')) ||
        !/%%EOF\s*$/.test(file.buffer.subarray(-128).toString('ascii'))) fail(415, 'EVIDENCE_PDF_REQUIRED');
    const hours = Number(process.env.M6_EVIDENCE_RETENTION_HOURS);
    if (!Number.isInteger(hours) || hours < 1 || hours > 8760) fail(503, 'RETENTION_POLICY_UNCONFIGURED');
    const id = randomUUID();
    const encryptedContent = seal(file.buffer, 'claim-document:' + id);
    const checksum = createHash('sha256').update(file.buffer).digest('hex');
    await this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "CompanyClaim" WHERE id=${claimId}::uuid FOR UPDATE`;
      const claim = await tx.companyClaim.findUnique({ where: { id: claimId }, select: { applicantId: true, state: true } });
      if (claim?.applicantId !== session.userId) fail(404, 'CLAIM_NOT_FOUND');
      if (!['pending', 'needsEvidence'].includes(claim.state)) fail(409, 'EVIDENCE_SUBMISSION_CLOSED');
      if (await tx.evidenceDocument.count({ where: { claimId } }) >= 10) fail(429, 'EVIDENCE_DOCUMENT_LIMIT');
      await tx.evidenceDocument.create({ data: { id, claimId, applicantId: session.userId, encryptedContent,
        byteLength: file.size, checksum, retainUntil: new Date(Date.now() + hours * 3600_000) } });
      await this.event(tx, id, session.userId, 'quarantined');
    });
    return this.rescan(session, id);
  }

  async rescan(session: Session, id: string) {
    const content = await this.db.$transaction(async tx => {
      const row = await this.document(tx, id);
      await this.scope(tx, session, row);
      if (row.status !== 'quarantined' || !row.encryptedContent || row.retainUntil <= new Date()) fail(409, 'EVIDENCE_UNAVAILABLE');
      if (await tx.evidenceDocumentEvent.findFirst({ where: { documentId: id, action: 'scanStarted',
        createdAt: { gt: new Date(Date.now() - 15_000) } } })) fail(429, 'EVIDENCE_SCAN_RATE_LIMIT');
      const content = openPrivate(row.encryptedContent, 'claim-document:' + id);
      await this.event(tx, id, session.userId, 'scanStarted');
      return content;
    });
    const verdict = await scanDocument(content);
    return this.db.$transaction(async tx => {
      const row = await this.document(tx, id);
      if (row.status === 'quarantined' && verdict !== 'unavailable') {
        await tx.evidenceDocument.update({ where: { id }, data: { status: verdict, scannedAt: new Date(),
          encryptedContent: verdict === 'rejected' ? null : undefined } });
      }
      await this.event(tx, id, session.userId, verdict === 'unavailable' ? 'scanUnavailable' : verdict);
      return tx.evidenceDocument.findUniqueOrThrow({ where: { id }, select: metadata });
    });
  }

  async assign(session: Session, id: string, officerId: string) {
    return this.db.$transaction(async tx => {
      await this.staff(tx, session, 'claimReviewer');
      const row = await this.document(tx, id);
      await this.independent(tx, session.userId, row.applicantId, row.claim.company.organizationId);
      await this.independent(tx, officerId, row.applicantId, row.claim.company.organizationId);
      const officer = await tx.user.findUnique({ where: { id: officerId }, select: { evidenceOfficer: true,
        emailVerifiedAt: true, staffFactor: { select: { enabledAt: true } } } });
      if (session.userId === officerId || !officer?.evidenceOfficer || !officer.emailVerifiedAt || !officer.staffFactor?.enabledAt) fail(403, 'EVIDENCE_OFFICER_REQUIRED');
      this.readable(row);
      await tx.evidenceAccessGrant.deleteMany({ where: { documentId: id } });
      const result = await tx.evidenceDocument.update({ where: { id }, data: { assignedOfficerId: officerId }, select: metadata });
      await this.event(tx, id, session.userId, 'assigned');
      return result;
    });
  }

  async grant(session: Session, id: string) {
    return this.db.$transaction(async tx => {
      const row = await this.document(tx, id);
      await this.scope(tx, session, row);
      this.readable(row);
      await tx.evidenceAccessGrant.deleteMany({ where: { documentId: id, OR: [
        { actorId: session.userId }, { expiresAt: { lte: new Date() } },
      ] } });
      const code = issueToken();
      const expiresAt = new Date(Date.now() + 60_000);
      await tx.evidenceAccessGrant.create({ data: { hash: digest(code), documentId: id, actorId: session.userId,
        sessionId: session.id, expiresAt } });
      await this.event(tx, id, session.userId, 'accessGranted');
      return { code, expiresAt };
    });
  }

  async download(session: Session, id: string, code: string) {
    return this.db.$transaction(async tx => {
      const now = new Date();
      const live = await tx.$queryRaw<{ id: string }[]> `
        SELECT id FROM "Session"
        WHERE id=${session.id}::uuid AND "userId"=${session.userId}::uuid
          AND "revokedAt" IS NULL AND "expiresAt" > ${now} FOR SHARE
      `;
      if (!live.length) fail(401, 'INVALID_SESSION');
      const row = await this.document(tx, id);
      await this.scope(tx, session, row);
      const ciphertext = this.readable(row);
      const used = await tx.evidenceAccessGrant.deleteMany({ where: { hash: digest(code), documentId: id,
        actorId: session.userId, sessionId: session.id, expiresAt: { gt: new Date() } } });
      if (!used.count) fail(404, 'EVIDENCE_ACCESS_EXPIRED');
      const bytes = openPrivate(ciphertext, 'claim-document:' + id);
      await this.event(tx, id, session.userId, 'downloaded');
      return bytes;
    });
  }

  async verify(session: Session, id: string, reference: string) {
    return this.db.$transaction(async tx => {
      const row = await this.document(tx, id);
      await this.scope(tx, session, row);
      await this.staff(tx, session, 'evidenceOfficer');
      if (row.assignedOfficerId !== session.userId || row.applicantId === session.userId ||
          !['pending', 'needsEvidence'].includes(row.claim.state)) fail(403, 'EVIDENCE_OFFICER_REQUIRED');
      this.readable(row);
      const viewed = await tx.evidenceDocumentEvent.findFirst({ where: { documentId: id, actorId: session.userId, action: 'downloaded' } });
      if (!viewed) fail(409, 'EVIDENCE_REVIEW_REQUIRED');
      const user = await tx.user.findUniqueOrThrow({ where: { id: row.applicantId }, select: { email: true, emailVerifiedAt: true } });
      const domain = user.email.split('@').at(-1);
      if (!user.emailVerifiedAt || !domain) fail(409, 'TRUSTED_EVIDENCE_REQUIRED');
      if (await tx.representationEvidence.findUnique({ where: { documentId: id } })) fail(409, 'EVIDENCE_ALREADY_VERIFIED');
      const proof = await tx.representationEvidence.create({ data: { companyId: row.claim.companyId,
        applicantId: row.applicantId, domain, reference, verifiedBy: session.userId, verifiedAt: new Date(),
        expiresAt: row.retainUntil, documentId: id }, select: { expiresAt: true } });
      await this.event(tx, id, session.userId, 'verified');
      return { status: 'reviewed', ...proof };
    });
  }

  async retention(session: Session, id: string, action: 'hold' | 'release' | 'purge') {
    return this.db.$transaction(async tx => {
      await this.staff(tx, session, 'evidenceOfficer');
      const row = await this.document(tx, id);
      await this.independent(tx, session.userId, row.applicantId, row.claim.company.organizationId);
      if (action !== 'purge' && row.assignedOfficerId !== session.userId) fail(404, 'EVIDENCE_NOT_FOUND');
      if (action === 'purge') {
        if (row.retainUntil > new Date() || row.legalHold) fail(409, 'EVIDENCE_RETENTION_ACTIVE');
        await tx.evidenceAccessGrant.deleteMany({ where: { documentId: id } });
        await tx.representationEvidence.updateMany({ where: { documentId: id, revokedAt: null }, data: { revokedAt: new Date() } });
      }
      const result = await tx.evidenceDocument.update({ where: { id }, data: action === 'purge'
        ? { status: 'purged', encryptedContent: null } : { legalHold: action === 'hold' }, select: metadata });
      await this.event(tx, id, session.userId, action);
      return result;
    });
  }
}

@Controller('claim-evidence')
@UseGuards(LocalEvidenceGuard)
class EvidenceController {
  constructor(private readonly evidence: EvidenceService) {}

  @Get('assigned')
  assigned(@Req() req: EvidenceRequest) {
    return this.evidence.assigned(req.authenticated);
  }

  @Get('claims/:claimId')
  list(@Req() req: EvidenceRequest, @Param('claimId') claimId: string) {
    return this.evidence.list(req.authenticated, parse(uuid, claimId));
  }
  @Post('claims/:claimId')
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: maxBytes, files: 1, fields: 0, parts: 2 } }))
  upload(@Req() req: EvidenceRequest, @Param('claimId') claimId: string, @UploadedFile() file: Express.Multer.File | undefined) {
    return this.evidence.upload(req.authenticated, parse(uuid, claimId), file);
  }
  @Post(':id/rescan')
  @HttpCode(200)
  scan(@Req() req: EvidenceRequest, @Param('id') id: string) {
    return this.evidence.rescan(req.authenticated, parse(uuid, id));
  }
  @Post(':id/assign')
  @HttpCode(200)
  assign(@Req() req: EvidenceRequest, @Param('id') id: string, @Body() body: unknown) {
    const { officerId } = parse(z.strictObject({ officerId: uuid }), body);
    return this.evidence.assign(req.authenticated, parse(uuid, id), officerId);
  }
  @Post(':id/access')
  @HttpCode(200)
  grant(@Req() req: EvidenceRequest, @Param('id') id: string) {
    return this.evidence.grant(req.authenticated, parse(uuid, id));
  }
  @Post(':id/download')
  async download(@Req() req: EvidenceRequest, @Param('id') id: string, @Body() body: unknown, @Res() response: Response) {
    const { code } = parse(z.strictObject({ code: token }), body);
    const bytes = await this.evidence.download(req.authenticated, parse(uuid, id), code);
    response.status(200).attachment('claim-evidence.pdf').type('application/octet-stream').send(bytes);
  }
  @Post(':id/verify')
  @HttpCode(200)
  verify(@Req() req: EvidenceRequest, @Param('id') id: string, @Body() body: unknown) {
    const { reference } = parse(z.strictObject({ reference: z.string().regex(/^[a-zA-Z0-9._-]{3,120}$/) }), body);
    return this.evidence.verify(req.authenticated, parse(uuid, id), reference);
  }
  @Post(':id/retention/:action')
  @HttpCode(200)
  retain(@Req() req: EvidenceRequest, @Param('id') id: string, @Param('action') action: string) {
    return this.evidence.retention(req.authenticated, parse(uuid, id), parse(z.enum(['hold', 'release', 'purge']), action));
  }
}

@Module({ imports: [DatabaseModule, IdentityModule], controllers: [EvidenceController], providers: [EvidenceService, LocalEvidenceGuard] })
export class EvidenceModule {}
