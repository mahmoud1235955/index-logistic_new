import { AuthEmailOutbox } from './auth-email-outbox';
import { Injectable, Logger } from '@nestjs/common';
import { Database } from '../database';
import { functionalMailbox, functionalTesting } from '../config';
import type { EmailPurpose } from '../generated/prisma/client';
import { digest, expiresIn, fail, issueToken, matchesPassword, passwordHash } from './security';
import { StaffMfa, hasStaffRole, staffFlags, staffMfaValid } from './staff-mfa';
import { productionChallengeDelivery, sendLocalChallenge } from './challenge-mail';

export const publicProfile = { id: true, email: true, name: true, accountType: true, accountKind: true, profileCountryCode: true, jobTitle: true,
  businessActivity: true, businessSectorIds: true } as const;
const activeFor = 10 * 60;
const sessionFor = 7 * 24 * 60 * 60;

function sessionTokens() {
  return { accessToken: issueToken(), refreshToken: issueToken(), expiresIn: activeFor };
}

@Injectable()
export class AuthService {
  private readonly logger = new Logger(AuthService.name);
  private readonly unknownPassword = passwordHash(issueToken());
  constructor(private readonly db: Database, private readonly staffMfa: StaffMfa, private readonly outbox: AuthEmailOutbox) {}

  private async challengeDelivery() {
    if (process.env.NODE_ENV === 'production') {
      if (process.env.M6_PRODUCTION_AUTH_EMAIL !== '1') fail(503, 'EMAIL_UNAVAILABLE');
      await productionChallengeDelivery(process.env).catch(() => fail(503, 'EMAIL_UNAVAILABLE'));
      return null;
    }
    if (functionalTesting() && !functionalMailbox()) fail(503, 'EMAIL_UNAVAILABLE');
    return sendLocalChallenge;
  }

  async register(input: { email: string; name: string; password: string }) {
    const deliver = await this.challengeDelivery();
    const encoded = await passwordHash(input.password);
    if (!deliver) {
      const existing = await this.db.user.findUnique({ where: { email: input.email }, select: { passwordHash: true } });
      const previousHash = existing?.passwordHash ?? await this.unknownPassword;
      const matches = await matchesPassword(previousHash, input.password);
      await this.outbox.enqueue({ email: input.email, name: input.name, purpose: 'verification', passwordHash: encoded,
        matchedFingerprint: existing && matches ? digest(previousHash) : undefined });
      return;
    }
    const user = await this.db.user.upsert({
      where: { email: input.email },
      create: { email: input.email, name: input.name, passwordHash: encoded },
      update: {},
      select: { id: true, passwordHash: true, emailVerifiedAt: true },
    });
    if (!user.emailVerifiedAt && await matchesPassword(user.passwordHash, input.password)) {
      await this.sendChallenge(user.id, input.email, 'verification', deliver);
    }
  }

  private async sendChallenge(userId: string, recipient: string, purpose: EmailPurpose,
    deliver: typeof sendLocalChallenge) {
    const code = issueToken();
    const challenge = { hash: digest(code), expiresAt: expiresIn(purpose === 'reset' ? 900 : 3600) };
    await this.db.emailChallenge.upsert({
      where: { userId_purpose: { userId, purpose } },
      create: { userId, purpose, ...challenge },
      update: challenge,
    });
    try {
      await deliver({
        to: recipient,
        subject: purpose === 'reset' ? 'Index Logistics password reset' : 'Verify your Index Logistics email',
        text: `Paste this code into Index Logistics: ${code}`,
      });
    } catch {
      await this.db.emailChallenge.deleteMany({ where: { hash: challenge.hash } });
      // Keep acknowledgement independent of the existence or state of an account.
      this.logger.warn('Email transport did not acknowledge an authentication challenge');
    }
  }

  async verifyEmail(code: string, password: string) {
    const hash = digest(code);
    const challenge = await this.db.emailChallenge.findUnique({ where: { hash }, include: { user: true } });
    if (!challenge || challenge.purpose !== 'verification' || challenge.expiresAt <= new Date() ||
        !await matchesPassword(challenge.user.passwordHash, password)) fail(400, 'INVALID_CODE');
    await this.db.$transaction(async tx => {
      const consumed = await tx.emailChallenge.deleteMany({ where: { hash, expiresAt: { gt: new Date() } } });
      const verified = await tx.user.updateMany({
        where: { id: challenge.userId, passwordHash: challenge.user.passwordHash, emailVerifiedAt: null },
        data: { emailVerifiedAt: new Date() },
      });
      if (!consumed.count || !verified.count) fail(400, 'INVALID_CODE');
    });
  }

  async login(email: string, password: string, staffCode?: string) {
    const user = await this.db.user.findUnique({ where: { email } });
    if (!await matchesPassword(user?.passwordHash ?? await this.unknownPassword, password) || !user) {
      fail(401, 'INVALID_CREDENTIALS');
    }
    if (!user.emailVerifiedAt) fail(403, 'EMAIL_UNVERIFIED');
    const tokens = sessionTokens();
    await this.db.$transaction(async tx => {
      // Lock the user row against password reset while creating a session.
      const current = await tx.user.updateMany({
        where: { id: user.id, passwordHash: user.passwordHash },
        data: { passwordHash: user.passwordHash },
      });
      if (!current.count) fail(401, 'INVALID_CREDENTIALS');
      const staffMfaAt = await this.staffMfa.validateLogin(tx, user.id, staffCode);
      await tx.session.create({ data: {
        userId: user.id, accessHash: digest(tokens.accessToken), accessExpiresAt: expiresIn(activeFor),
        expiresAt: expiresIn(sessionFor), staffMfaAt, refreshTokens: { create: { hash: digest(tokens.refreshToken) } },
      } });
    });
    return tokens;
  }

  async refresh(code: string) {
    const hash = digest(code);
    const tokens = sessionTokens();
    const rotated = await this.db.$transaction(async tx => {
      const old = await tx.refreshToken.findUnique({ where: { hash } });
      if (!old) return false;
      const now = new Date();
      const consumed = await tx.refreshToken.updateMany({ where: { hash, usedAt: null }, data: { usedAt: now } });
      if (!consumed.count) {
        await tx.session.updateMany({ where: { id: old.sessionId, revokedAt: null }, data: { revokedAt: now } });
        return false;
      }
      const live = await tx.session.updateMany({
        where: { id: old.sessionId, revokedAt: null, expiresAt: { gt: now } },
        data: { accessHash: digest(tokens.accessToken), accessExpiresAt: expiresIn(activeFor) },
      });
      if (!live.count) return false;
      await tx.refreshToken.create({ data: { hash: digest(tokens.refreshToken), sessionId: old.sessionId } });
      return true;
    });
    if (!rotated) fail(401, 'INVALID_SESSION');
    return tokens;
  }

  async logout(code: string) {
    const old = await this.db.refreshToken.findUnique({ where: { hash: digest(code) } });
    if (old) await this.db.session.updateMany({ where: { id: old.sessionId, revokedAt: null }, data: { revokedAt: new Date() } });
  }

  async identify(header: string | undefined) {
    return (await this.session(header)).userId;
  }

  async identifyStaff(header: string | undefined, required = false) {
    const session = await this.session(header);
    const user = await this.db.user.findUniqueOrThrow({ where: { id: session.userId },
      select: { ...staffFlags, staffFactor: { select: { enabledAt: true } } } });
    if (!hasStaffRole(user)) fail(403, 'STAFF_REQUIRED');
    if ((required || process.env.NODE_ENV === 'production' || user.staffFactor?.enabledAt) && !staffMfaValid(session.staffMfaAt)) {
      fail(403, 'STAFF_MFA_REQUIRED');
    }
    return session;
  }

  async session(header: string | undefined) {
    const match = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(header ?? '');
    if (!match) fail(401, 'AUTH_REQUIRED');
    const now = new Date();
    const session = await this.db.session.findFirst({
      where: { accessHash: digest(match[1]), accessExpiresAt: { gt: now }, expiresAt: { gt: now }, revokedAt: null },
      select: { id: true, userId: true, staffMfaAt: true },
    });
    if (!session) fail(401, 'INVALID_SESSION');
    return session;
  }

  async requestReset(email: string) {
    const deliver = await this.challengeDelivery();
    if (!deliver) {
      await this.outbox.enqueue({ email, purpose: 'reset' });
      return;
    }
    const user = await this.db.user.findUnique({ where: { email }, select: { id: true } });
    if (user) await this.sendChallenge(user.id, email, 'reset', deliver);
  }

  async reset(code: string, password: string) {
    const hash = digest(code);
    const challenge = await this.db.emailChallenge.findUnique({ where: { hash } });
    if (!challenge || challenge.purpose !== 'reset' || challenge.expiresAt <= new Date()) fail(400, 'INVALID_CODE');
    const encoded = await passwordHash(password);
    await this.db.$transaction(async tx => {
      const consumed = await tx.emailChallenge.deleteMany({ where: { hash, expiresAt: { gt: new Date() } } });
      if (!consumed.count) fail(400, 'INVALID_CODE');
      await tx.user.update({ where: { id: challenge.userId }, data: { passwordHash: encoded } });
      await tx.session.updateMany({
        where: { userId: challenge.userId, revokedAt: null },
        data: { revokedAt: new Date() },
      });
    });
  }
}
