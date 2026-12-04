import { Injectable, OnModuleDestroy, OnModuleInit } from '@nestjs/common';
import { readFile } from 'node:fs/promises';
import { Database } from '../database';
import { sendLocalChallenge } from '../identity/challenge-mail';
import { openPrivate } from '../identity/private-content';

const generic = { title: 'Index Logistics', body: 'Open Index Logistics to view a new notification.' };
const genericArabic = { title: 'إندكس لوجستكس', body: 'افتح التطبيق لعرض إشعار جديد.' };

class DeviceUnregistered extends Error {}

export class FcmPushDelivery {
  constructor(private readonly project: string, private readonly accessToken: () => Promise<string>, private readonly transport = fetch) {
    if (!/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(project)) throw new Error('Invalid FCM project');
  }

  async send(token: string, deliveryId: string, platform: 'android' | 'ios' | 'web', language = 'en') {
    const key = await this.accessToken();
    if (!/^[A-Za-z0-9._-]{20,4096}$/.test(key)) throw new Error('FCM authentication unavailable');
    const options = platform === 'android' ? { android: { notification: { tag: deliveryId } } }
      : platform === 'ios' ? { apns: { headers: { 'apns-collapse-id': deliveryId } } }
      : { webpush: { notification: { tag: deliveryId } } };
    const response = await this.transport(`https://fcm.googleapis.com/v1/projects/${this.project}/messages:send`, {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(10000),
      headers: { authorization: `Bearer ${key}`, 'content-type': 'application/json' },
      body: JSON.stringify({ message: { token, notification: language === 'ar' ? genericArabic : generic, ...options } }),
    });
    if (response.status === 404) {
      const failure = await response.json().catch(() => null) as { error?: { details?: Array<{ errorCode?: string }> } } | null;
      if (failure?.error?.details?.some(detail => detail.errorCode === 'UNREGISTERED')) throw new DeviceUnregistered();
    }
    if (!response.ok) throw new Error('Push transport rejected delivery');
  }
}

@Injectable()
export class NotificationDeliveryWorker implements OnModuleInit, OnModuleDestroy {
  private timer?: NodeJS.Timeout;
  private working = false;

  constructor(private readonly db: Database) {}

  onModuleInit() {
    if (process.env.NODE_ENV === 'production' || process.env.M7_TEST_DELIVERY !== '1') return;
    this.timer = setInterval(() => void this.tick().catch(() => undefined), 5000);
    this.timer.unref();
  }

  onModuleDestroy() { if (this.timer) clearInterval(this.timer); }

  private async tick() {
    if (this.working) return;
    this.working = true;
    try {
      const channels: string[] = [];
      if (process.env.M7_TEST_EMAIL === '1') channels.push('email');
      const project = process.env.M7_TEST_FCM_PROJECT;
      const keyPath = process.env.M7_TEST_FCM_ACCESS_TOKEN_FILE;
      const fcm = project && keyPath ? new FcmPushDelivery(project, async () => (await readFile(keyPath, 'utf8')).trim()) : undefined;
      if (fcm) channels.push('push');
      if (!channels.length) return;

      const work = await this.db.$transaction(async tx => {
        const [row] = await tx.$queryRaw<{ id: string }[]>`SELECT id FROM "NotificationDelivery"
          WHERE state = 'pending' AND channel = ANY(${channels}::text[]) AND "nextAttemptAt" <= now()
            AND ("leaseUntil" IS NULL OR "leaseUntil" < now())
          ORDER BY "nextAttemptAt", id FOR UPDATE SKIP LOCKED LIMIT 1`;
        if (!row) return null;
        return tx.notificationDelivery.update({ where: { id: row.id }, data: {
          leaseUntil: new Date(Date.now() + 30_000), attempts: { increment: 1 },
        }, include: { notification: { include: { user: { select: { id: true, email: true,
          emailVerifiedAt: true, notificationPreference: true } } } } } });
      });
      if (!work) return;
      const user = work.notification.user;
      const language = user.notificationPreference?.language;
      const message = language === 'ar' ? genericArabic : generic;
      let state: 'pending' | 'delivered' | 'cancelled' | 'failed' = 'cancelled';
      let lastError: string | null = null;
      try {
        if (work.attempts <= 5 && user.emailVerifiedAt && user.email.endsWith('@example.test')) {
          if (work.channel === 'email' && user.notificationPreference?.email) {
            await sendLocalChallenge({ to: user.email, subject: message.title, text: message.body });
            state = 'delivered';
          } else if (work.channel === 'push' && fcm && user.notificationPreference?.push) {
            const device = await this.db.notificationDevice.findFirst({ where: { id: work.targetKey, userId: user.id } });
            if (device) {
              const plaintext = openPrivate(device.tokenCiphertext, `notification-device:${user.id}:${device.tokenHash}`);
              try {
                await fcm.send(plaintext.toString('utf8'), work.id, device.platform, language);
                state = 'delivered';
              } catch (error) {
                if (!(error instanceof DeviceUnregistered)) throw error;
                await this.db.notificationDevice.deleteMany({ where: { id: device.id, tokenHash: device.tokenHash } });
                lastError = 'DEVICE_UNREGISTERED';
              }
              finally { plaintext.fill(0); }
            }
          }
        } else if (work.attempts > 5) {
          state = 'failed';
          lastError = 'ATTEMPTS_EXHAUSTED';
        }
      } catch {
        state = work.attempts < 5 ? 'pending' : 'failed';
        lastError = 'TRANSPORT_FAILURE';
      }
      await this.db.notificationDelivery.updateMany({ where: { id: work.id, leaseUntil: work.leaseUntil }, data: {
        state, lastError, leaseUntil: null, nextAttemptAt: new Date(Date.now() + 1000 * 30 * 2 ** work.attempts),
      } });
    } finally {
      this.working = false;
    }
  }
}
