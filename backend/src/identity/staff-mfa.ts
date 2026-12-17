import { Injectable } from '@nestjs/common';
import { Secret, TOTP } from 'otpauth';
import type { Prisma } from '../generated/prisma/client';
import { Database } from '../database';
import { startupOwnerId } from '../imports/startup-publication-config';
import { openPrivate, seal } from './private-content';
import { fail, matchesPassword } from './security';

export const staffFlags = {
  directoryReviewer: true, claimReviewer: true, communityModerator: true,
  communityAppealReviewer: true, evidenceOfficer: true, billingAdministrator: true,
} as const;

export function hasStaffRole(user: Record<keyof typeof staffFlags, boolean>) {
  return Object.keys(staffFlags).some(key => user[key as keyof typeof staffFlags]);
}

export const staffMfaValid = (at: Date | null) =>
  at != null && at.getTime() <= Date.now() && Date.now() - at.getTime() < 12 * 3600_000;

@Injectable()
export class StaffMfa {
  constructor(private readonly db: Database) {}

  async start(userId: string, password: string) {
    const user = await this.db.user.findUniqueOrThrow({ where: { id: userId }, select: { ...staffFlags, passwordHash: true } });
    if (!hasStaffRole(user) && userId !== startupOwnerId()) fail(403, 'STAFF_REQUIRED');
    if (!await matchesPassword(user.passwordHash, password)) fail(401, 'INVALID_CREDENTIALS');
    const secret = new Secret({ size: 20 });
    return this.db.$transaction(async tx => {
      const current = await tx.user.updateMany({ where: { id: userId, passwordHash: user.passwordHash },
        data: { passwordHash: user.passwordHash } });
      if (!current.count) fail(401, 'INVALID_CREDENTIALS');
      const existing = await tx.staffFactor.findUnique({ where: { userId } });
      if (existing?.enabledAt) fail(409, 'STAFF_MFA_ALREADY_ACTIVE');
      const encryptedSecret = seal(Buffer.from(secret.base32), 'staff-totp:' + userId);
      const pendingUntil = new Date(Date.now() + 600_000);
      await tx.staffFactor.upsert({ where: { userId }, create: { userId, encryptedSecret, pendingUntil },
        update: { encryptedSecret, pendingUntil } });
      await tx.staffSecurityEvent.create({ data: { userId, action: 'enrollmentStarted' } });
      return { secret: secret.base32, expiresAt: pendingUntil };
    });
  }

  private step(userId: string, encrypted: Uint8Array, code: string) {
    const clock = Date.now();
    const secret = Secret.fromBase32(openPrivate(encrypted, 'staff-totp:' + userId).toString('ascii'));
    const delta = new TOTP({ secret }).validate({ token: code, timestamp: clock, window: 1 });
    if (delta == null) fail(401, 'STAFF_MFA_INVALID');
    return BigInt(Math.floor(clock / 30_000) + delta);
  }

  async confirm(userId: string, sessionId: string, code: string) {
    await this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "User" WHERE id=${userId}::uuid FOR UPDATE`;
      const user = await tx.user.findUniqueOrThrow({ where: { id: userId }, select: staffFlags });
      if (!hasStaffRole(user) && userId !== startupOwnerId()) fail(403, 'STAFF_REQUIRED');
      const factor = await tx.staffFactor.findUnique({ where: { userId } });
      if (!factor || factor.enabledAt || factor.pendingUntil <= new Date()) fail(409, 'STAFF_MFA_ENROLLMENT_REQUIRED');
      const now = new Date();
      const lastStep = this.step(userId, factor.encryptedSecret, code);
      const current = await tx.session.updateMany({ where: { id: sessionId, userId, revokedAt: null, expiresAt: { gt: now } },
        data: { staffMfaAt: now } });
      if (!current.count) fail(401, 'INVALID_SESSION');
      await tx.staffFactor.update({ where: { userId }, data: { enabledAt: now, lastStep } });
      await tx.session.updateMany({ where: { userId, id: { not: sessionId }, revokedAt: null }, data: { revokedAt: now } });
      await tx.staffSecurityEvent.create({ data: { userId, action: 'enrollmentConfirmed' } });
    });
  }

  async validateLogin(tx: Prisma.TransactionClient, userId: string, code?: string) {
    const factor = await tx.staffFactor.findUnique({ where: { userId } });
    if (!factor?.enabledAt) return null;
    if (!code) fail(401, 'STAFF_MFA_REQUIRED');
    const step = this.step(userId, factor.encryptedSecret, code);
    if (factor.lastStep != null && step <= factor.lastStep) fail(401, 'STAFF_MFA_INVALID');
    await tx.staffFactor.update({ where: { userId }, data: { lastStep: step } });
    await tx.staffSecurityEvent.create({ data: { userId, action: 'mfaAuthenticated' } });
    return new Date();
  }
}
