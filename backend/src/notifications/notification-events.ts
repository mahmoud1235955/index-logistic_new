import type { NotificationKind, Prisma } from '../generated/prisma/client';

export async function notify(tx: Prisma.TransactionClient, userId: string, kind: NotificationKind, eventKey: string,
  delivery: 'preferred' | 'inApp' = 'preferred') {
  // The record is the durable in-app delivery. No free text or entity identifiers reach clients.
  const [notification] = await tx.userNotification.createManyAndReturn({ data: { userId, kind, eventKey }, select: { id: true }, skipDuplicates: true });
  if (!notification || delivery === 'inApp') return;
  const prefs = await tx.notificationPreference.findUnique({ where: { userId } });
  if (!prefs) return;
  const devices = prefs.push ? await tx.notificationDevice.findMany({ where: { userId }, select: { id: true } }) : [];
  const targets = [
    ...(prefs.email ? [{ notificationId: notification.id, channel: 'email', targetKey: userId }] : []),
    ...devices.map(device => ({ notificationId: notification.id, channel: 'push', targetKey: device.id })),
  ];
  if (targets.length) await tx.notificationDelivery.createMany({ data: targets, skipDuplicates: true });
}
