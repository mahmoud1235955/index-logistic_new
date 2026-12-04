import type { Prisma } from '../generated/prisma/client';
import { notify } from './notification-events';

export async function notifyOpportunity(tx: Prisma.TransactionClient, post: {
  id: string; kind: string; countryCode: string | null; sectorId: string | null;
}, organizationId: string) {
  if (!['offer', 'purchase', 'opportunity'].includes(post.kind) || (!post.countryCode && !post.sectorId)) return;
  const targets = await tx.notificationPreference.findMany({ where: { opportunities: true,
    AND: [
      { OR: [{ opportunityCountry: null }, ...(post.countryCode ? [{ opportunityCountry: post.countryCode }] : [])] },
      { OR: [{ opportunitySector: null }, ...(post.sectorId ? [{ opportunitySector: post.sectorId }] : [])] },
    ], user: { emailVerifiedAt: { not: null }, memberships: { none: { organizationId } } },
  }, select: { userId: true }, orderBy: { userId: 'asc' }, take: 100 });
  const since = new Date(Date.now() - 86400_000);
  for (const { userId } of targets) {
    // An independent lock namespace lets unrelated authors share the same recipient limit.
    await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtextextended(${'m7-opportunity:' + userId}, 0))`;
    const count = await tx.userNotification.count({ where: { userId, kind: 'opportunity', createdAt: { gte: since } } });
    if (count < 3) await notify(tx, userId, 'opportunity', `opportunity:${post.id}`);
  }
}
