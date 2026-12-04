import { Injectable, OnModuleDestroy, OnModuleInit } from '@nestjs/common';
import { Database } from '../database';
import { notify } from '../notifications/notification-events';

@Injectable()
export class SubscriptionLifecycle implements OnModuleInit, OnModuleDestroy {
  private timer?: NodeJS.Timeout;
  private running = false;

  constructor(private readonly db: Database) {}

  onModuleInit() {
    if (process.env.NODE_ENV === 'production' || process.env.M7_PAYMOB_SANDBOX !== '1') return;
    this.timer = setInterval(() => void this.tick().catch(() => undefined), 60_000);
    this.timer.unref();
  }

  onModuleDestroy() { if (this.timer) clearInterval(this.timer); }

  async tick() {
    if (this.running) return;
    this.running = true;
    try {
      await this.db.$transaction(async tx => {
        const rows = await tx.$queryRaw<{ id: string; requestedBy: string; expired: boolean }[]>`
          SELECT e.id, o."requestedBy", e."expiresAt" <= now() AS expired
          FROM "SubscriptionEntitlement" e JOIN "BillingOrder" o ON o."entitlementId" = e.id
          WHERE e.state = 'active' AND e."revokedAt" IS NULL AND e."startsAt" <= now()
            AND e."expiresAt" <= now() + interval '3 days' AND (e."expiresAt" <= now() OR NOT EXISTS (
              SELECT 1 FROM "UserNotification" n WHERE n."userId" = o."requestedBy" AND n."eventKey" = 'subscription:' || e.id || ':expiring'
            )) AND EXISTS (SELECT 1 FROM "User" u WHERE u.id = o."requestedBy")
          ORDER BY e."expiresAt", e.id FOR NO KEY UPDATE OF e SKIP LOCKED LIMIT 25`;
        for (const row of rows) {
          if (row.expired) await tx.subscriptionEntitlement.update({ where: { id: row.id }, data: { state: 'expired' } });
          await notify(tx, row.requestedBy, row.expired ? 'subscriptionExpired' : 'subscriptionExpiring',
            `subscription:${row.id}:${row.expired ? 'expired' : 'expiring'}`);
        }
      });
    } finally {
      this.running = false;
    }
  }
}
