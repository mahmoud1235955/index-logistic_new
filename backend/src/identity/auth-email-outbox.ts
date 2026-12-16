import { Injectable, Logger, OnModuleDestroy, OnModuleInit } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { Database } from '../database';
import { productionChallengeDelivery } from './challenge-mail';
import { openPrivate, seal } from './private-content';
import { digest, expiresIn, issueToken } from './security';
import type { AuthEmailJob } from '../generated/prisma/client';

type Request = { email: string } & ({ purpose: 'reset' } | {
  purpose: 'verification';
  name: string;
  passwordHash: string;
  matchedFingerprint?: string;
});
type PendingDelivery = { email: string; purpose: Request['purpose']; code: string };
const maxAttempts = 3;
const scope = (id: string) => 'auth-email-job:' + id;

function encode(id: string, value: Request | PendingDelivery) {
  return seal(Buffer.from(JSON.stringify(value)), scope(id));
}

function decode(job: AuthEmailJob): Request | PendingDelivery {
  const buffer = openPrivate(job.payload, scope(job.id));
  try { return JSON.parse(buffer.toString('utf8')) as Request | PendingDelivery; }
  finally { buffer.fill(0); }
}

@Injectable()
export class AuthEmailOutbox implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(AuthEmailOutbox.name);
  private timer?: NodeJS.Timeout;
  private active?: Promise<void>;

  constructor(private readonly db: Database) {}

  async enqueue(request: Request) {
    const id = randomUUID();
    await this.db.authEmailJob.create({ data: {
      id, payload: encode(id, request), expiresAt: expiresIn(request.purpose === 'reset' ? 900 : 3600),
    } });
  }

  onModuleInit() {
    if (process.env.NODE_ENV !== 'production' || process.env.M6_PRODUCTION_AUTH_EMAIL !== '1') return;
    this.timer = setInterval(() => {
      if (!this.active) this.active = this.tick()
        .catch(() => this.logger.warn('Authentication email worker could not complete a poll'))
        .finally(() => { this.active = undefined; });
    }, 1000);
    this.timer.unref();
  }

  async onModuleDestroy() {
    if (this.timer) clearInterval(this.timer);
    await this.active;
  }

  private async tick() {
    await this.db.authEmailJob.deleteMany({ where: { expiresAt: { lte: new Date() },
      OR: [{ leaseUntil: null }, { leaseUntil: { lt: new Date() } }] } });
    const deliver = await productionChallengeDelivery(process.env);
    const job = await this.db.$transaction(async tx => {
      const [row] = await tx.$queryRaw<{ id: string }[]>`
        SELECT id FROM "AuthEmailJob" WHERE "availableAt" <= now() AND "expiresAt" > now()
          AND ("leaseUntil" IS NULL OR "leaseUntil" < now())
        ORDER BY "availableAt", id FOR UPDATE SKIP LOCKED LIMIT 1`;
      if (!row) return null;
      return tx.authEmailJob.update({ where: { id: row.id },
        data: { attempts: { increment: 1 }, leaseUntil: new Date(Date.now() + 30_000) } });
    });
    if (!job) return;
    const where = { id: job.id, leaseUntil: job.leaseUntil };
    try {
      const work = job.attempts <= maxAttempts ? await this.prepare(job) : null;
      if (work && job.expiresAt > new Date()) {
        await deliver({
          to: work.email,
          subject: work.purpose === 'reset' ? 'Index Logistics password reset' : 'Verify your Index Logistics email',
          text: `Paste this code into Index Logistics: ${work.code}`,
        }, job.id);
      }
      await this.db.authEmailJob.deleteMany({ where });
    } catch {
      if (job.attempts >= maxAttempts) {
        await this.db.authEmailJob.deleteMany({ where });
        this.logger.warn('Authentication email delivery attempts exhausted');
      } else {
        await this.db.authEmailJob.updateMany({ where, data: {
          leaseUntil: null, availableAt: new Date(Date.now() + 15_000 * 2 ** (job.attempts - 1)),
        } });
      }
    }
  }

  private async prepare(job: AuthEmailJob) {
    const data = decode(job);
    if ('code' in data) {
      if (!job.challengeHash) return null;
      const current = await this.db.emailChallenge.findFirst({
        where: { hash: job.challengeHash, expiresAt: { gt: new Date() } }, select: { hash: true },
      });
      return current ? data : null;
    }
    return this.db.$transaction(async tx => {
      const user = data.purpose === 'verification'
        ? await tx.user.upsert({ where: { email: data.email },
          create: { email: data.email, name: data.name, passwordHash: data.passwordHash }, update: {} })
        : await tx.user.findUnique({ where: { email: data.email } });
      if (!user) return null;
      await tx.$queryRaw`SELECT id FROM "User" WHERE id = ${user.id}::uuid FOR UPDATE`;
      const current = await tx.user.findUniqueOrThrow({ where: { id: user.id } });
      if (data.purpose === 'verification' && (current.emailVerifiedAt ||
        (current.passwordHash !== data.passwordHash && digest(current.passwordHash) !== data.matchedFingerprint))) return null;
      const code = issueToken();
      const work = { email: data.email, purpose: data.purpose, code };
      const challenge = { hash: digest(code), expiresAt: job.expiresAt };
      await tx.emailChallenge.upsert({ where: { userId_purpose: { userId: user.id, purpose: data.purpose } },
        create: { userId: user.id, purpose: data.purpose, ...challenge }, update: challenge });
      await tx.authEmailJob.update({ where: { id: job.id, leaseUntil: job.leaseUntil },
        data: { payload: encode(job.id, work), challengeHash: challenge.hash } });
      return work;
    });
  }
}
