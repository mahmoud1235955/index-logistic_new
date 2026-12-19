import { Injectable, Logger } from '@nestjs/common';
import { createHash, randomUUID } from 'node:crypto';
import { z } from 'zod';
import { Database } from '../database';
import { DirectoryAccess, directoryWrite } from '../directory/manage-directory.controller';
import { publicCompanyEligibility } from '../directory/public-company';
import type { Prisma } from '../generated/prisma/client';
import { fail, parse, uuid } from '../identity/security';
import { openPrivate, seal } from '../identity/private-content';
import { attachmentToken, prepareAttachment, verifyAttachmentToken } from './attachment-validation';
import { notify } from '../notifications/notification-events';
import { notifyOpportunity } from '../notifications/opportunities';
import { approvedImporter, bindCommercialPair, chatAccess, commercialRole, containsContactDetails, disclosedImporter } from './commercial-chat';

const version = 'm3-local-v1';
const kind = z.enum(['offer', 'purchase', 'freight', 'opportunity', 'insight', 'question', 'job']);
const workMode = z.enum(['onsite', 'remote', 'hybrid']);
const country = z.string().regex(/^[A-Z]{2}$/);
const sector = z.string().regex(/^SEC-0[1-8]$/);
const tradeDirection = z.enum(['import', 'export']);
const text = (max: number) => z.string().trim().min(1).max(max).refine(v => !/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/u.test(v));
const expiry = z.iso.datetime({ offset: true }).transform(value => new Date(value))
  .refine(value => value > new Date() && value.getTime() <= Date.now() + 366 * 86_400_000);
const postInput = z.strictObject({
  organizationId: uuid, kind, title: text(120), description: text(1500), product: text(120).optional(),
  countryCode: country.optional(), sectorId: sector.optional(),
  tradeDirection: tradeDirection.optional(),
  quantity: z.string().regex(/^(?:[1-9]\d{0,11}(?:\.\d{1,4})?|0\.\d{1,4})$/).refine(v => Number(v) > 0).optional(),
  unit: text(25).optional(), workMode: workMode.optional(),
  expiresAt: expiry.optional(),
}).refine(v => (!v.tradeDirection || (v.kind === 'purchase' && !!v.product && !!v.countryCode && !!v.quantity)) &&
  Boolean(v.quantity) === Boolean(v.unit) && (v.kind === 'job') === Boolean(v.workMode) &&
  (!['offer', 'purchase', 'freight', 'opportunity', 'job'].includes(v.kind) || Boolean(v.expiresAt)));
const publicPost = {
  id: true, kind: true, title: true, description: true, countryCode: true, sectorId: true,
  product: true, quantity: true, unit: true, workMode: true, tradeDirection: true, expiresAt: true, createdAt: true,
} as const;
const reportSummary = { id: true, targetType: true, state: true, reason: true, createdAt: true } as const;
const targetedPurchaseInput = z.strictObject({
  companyId: uuid,
  productId: uuid,
  quantity: postInput.shape.quantity.unwrap(),
  unit: text(25),
  specifications: text(500),
  expiresAt: expiry,
  clientMessageId: uuid,
});

function visible(): Prisma.CommunityPostWhereInput {
  return { published: true, hiddenAt: null, OR: [{ expiresAt: null }, { expiresAt: { gt: new Date() } }],
    author: { communityConsent: { version, posting: true } } };
}

function commenter(excluded: string[] = []): Prisma.UserWhereInput {
  return {
    communityConsent: { version, posting: true },
    memberships: { none: { organization: { commercialProfile: commercialRole('importer') } } },
    ...(excluded.length ? { id: { notIn: excluded } } : {}),
  };
}

function threadVisibility(excluded: string[]): Prisma.CommunityPostWhereInput {
  return { ...visible(), organization: publicCompanyEligibility.organization, author: commenter(excluded) };
}

function commentVisibility(excluded: string[]): Prisma.CommunityCommentWhereInput {
  const open = { hiddenAt: null, withdrawnAt: null, author: commenter(excluded) };
  return { ...open, post: threadVisibility(excluded), OR: [
    { parentId: null }, { parent: { ...open, parentId: null } },
  ] };
}

@Injectable()
export class CommunityService {
  private readonly logger = new Logger(CommunityService.name);
  private attachmentCleanup?: NodeJS.Timeout;

  constructor(private readonly db: Database, private readonly access: DirectoryAccess) {}

  private write<T>(action: (tx: Prisma.TransactionClient) => Promise<T>) {
    return directoryWrite(() => this.db.$transaction(action));
  }

  private async lock(tx: Prisma.TransactionClient, a: string, b = a) {
    await tx.$queryRaw`SELECT id FROM "User" WHERE id IN (${a}::uuid,${b}::uuid) ORDER BY id FOR NO KEY UPDATE`;
  }

  private async allowed(tx: Prisma.TransactionClient, actor: string, scope: 'posting' | 'contact') {
    if (!await tx.communityConsent.findFirst({ where: { userId: actor, version, [scope]: true } })) {
      fail(403, 'COMMUNITY_CONSENT_REQUIRED');
    }
  }

  private async noBlock(tx: Prisma.TransactionClient, a: string, b: string) {
    if (await tx.memberBlock.findFirst({ where: { OR: [{ actorId: a, targetId: b }, { actorId: b, targetId: a }] } })) {
      fail(404, 'CONTACT_UNAVAILABLE');
    }
  }

  async consent(actor: string) {
    const row = await this.db.communityConsent.findUnique({ where: { userId: actor }, select: { posting: true, contact: true, version: true } });
    return row?.version === version ? row : { version, posting: false, contact: false };
  }

  async setConsent(actor: string, input: unknown) {
    const state = parse(z.strictObject({ version: z.literal(version), posting: z.boolean(), contact: z.boolean() }), input);
    return this.write(async tx => {
      await this.lock(tx, actor);
      await tx.communityConsent.upsert({ where: { userId: actor }, create: { userId: actor, ...state }, update: state });
      if (!state.posting) await tx.communityPost.updateMany({ where: { authorId: actor, published: true }, data: { published: false } });
      if (!state.contact) await tx.memberContact.updateMany({ where: { OR: [{ firstId: actor }, { secondId: actor }],
        state: { in: ['pending', 'accepted'] } }, data: { state: 'closed' } });
      return state;
    });
  }

  async posts(raw: unknown) {
    const input = parse(z.strictObject({ kind: kind.optional(), country: country.optional(), sector: sector.optional(),
      tradeDirection: tradeDirection.optional(), product: text(120).optional(), workMode: workMode.optional(),
      after: uuid.optional(), post: uuid.optional() }).refine(value => !value.workMode || value.kind === 'job'), raw);
    const { kind: type, country: whereCountry, sector: whereSector, product, after } = input;
    const matches = product ? product.replace(/[\\%_]/g, '\\$&') : undefined;
    const eligible = {
      ...visible(), kind: type, countryCode: whereCountry, sectorId: whereSector, tradeDirection: input.tradeDirection,
      id: input.post,
      product: matches ? { contains: matches, mode: 'insensitive' } : undefined,
      workMode: input.workMode,
      organization: matches || input.workMode ? publicCompanyEligibility.organization : undefined,
    } satisfies Prisma.CommunityPostWhereInput;
    const cursor = after ? await this.db.communityPost.findFirst({
      where: { AND: [eligible, { id: after }] }, select: { id: true, createdAt: true },
    }) : null;
    if (after && !cursor) return { data: [], nextCursor: null };
    const rows = await this.db.communityPost.findMany({
      where: { AND: [eligible, ...(cursor ? [{ OR: [
        { createdAt: { lt: cursor.createdAt } }, { createdAt: cursor.createdAt, id: { lt: cursor.id } },
      ] }] : [])] },
      select: { ...publicPost, organization: { select: { commercialProfile: { select: { role: true, secondaryRole: true } } } } },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }], take: 21,
    });
    return { data: rows.slice(0, 20).map(({ organization, ...row }) => ({
      ...([organization.commercialProfile?.role, organization.commercialProfile?.secondaryRole].includes('importer') ? {
        id: row.id, kind: row.kind, countryCode: row.countryCode, sectorId: row.sectorId, protectedImporter: true,
      } : row), matchedBy: [
      ...(whereCountry ? ['country'] : []), ...(whereSector ? ['sector'] : []), ...(product ? ['product'] : []),
    ] })), nextCursor: rows.length > 20 ? rows[19].id : null };
  }

  create(actor: string, raw: unknown) {
    const data = parse(postInput, raw);
    return this.write(async tx => {
      await this.lock(tx, actor);
      await this.access.member(tx, actor, data.organizationId, true);
      await this.allowed(tx, actor, 'posting');
      const recent = await tx.communityPost.count({ where: { authorId: actor, createdAt: { gt: new Date(Date.now() - 86_400_000) } } });
      if (recent >= 10) fail(429, 'COMMUNITY_RATE_LIMITED');
      if (data.countryCode && !await tx.country.findFirst({ where: { code: data.countryCode, published: true } })) fail(400, 'UNKNOWN_COUNTRY');
      if (data.sectorId && !await tx.sector.findUnique({ where: { id: data.sectorId } })) fail(400, 'UNKNOWN_SECTOR');
      const post = await tx.communityPost.create({ data: { ...data, authorId: actor, published: true }, select: publicPost });
      await notifyOpportunity(tx, post, data.organizationId);
      return post;
    });
  }

  async myPosts(actor: string) {
    return this.db.communityPost.findMany({ where: { authorId: actor }, orderBy: { createdAt: 'desc' }, take: 50,
      select: { ...publicPost, published: true, hiddenAt: true } });
  }

  async comments(postId: string, viewer: string | undefined, parentId?: string, after?: string) {
    const excluded = viewer ? await this.blockedPeers(this.db, viewer) : [];
    if (!await this.db.communityPost.findFirst({ where: { id: postId, ...threadVisibility(excluded) }, select: { id: true } })) {
      fail(404, 'COMMENT_THREAD_UNAVAILABLE');
    }
    const rows = await this.db.communityComment.findMany({
      where: { ...commentVisibility(excluded), postId, parentId: parentId ?? null, id: after ? { gt: after } : undefined },
      select: { id: true, body: true, createdAt: true, authorId: true },
      orderBy: { id: 'asc' }, take: 21,
    });
    return { data: rows.slice(0,20).map(({authorId, ...row}) => ({ ...row, mine: authorId === viewer })),
      nextCursor: rows.length > 20 ? rows[19].id : null };
  }

  private async blockedPeers(tx: Pick<Prisma.TransactionClient, 'memberBlock'>, actor: string) {
    const rows = await tx.memberBlock.findMany({ where: { OR: [{ actorId: actor }, { targetId: actor }] },
      select: { actorId: true, targetId: true } });
    return rows.map(row => row.actorId === actor ? row.targetId : row.actorId);
  }

  addComment(actor: string, postId: string, raw: unknown) {
    const input = parse(z.strictObject({ body: text(1000), parentId: uuid.optional() }), raw);
    if (containsContactDetails(input.body)) fail(400, 'PUBLIC_COMMENT_CONTACT_DETAILS');
    return this.write(async tx => {
      await this.lock(tx, actor);
      await this.allowed(tx, actor, 'posting');
      const excluded = await this.blockedPeers(tx, actor);
      if (!await tx.user.findFirst({ where: { id: actor, ...commenter() }, select: { id: true } })) {
        fail(403, 'COMMENT_AUTHOR_UNAVAILABLE');
      }
      const post = await tx.communityPost.findFirst({
        where: { id: postId, ...threadVisibility(excluded) }, select: { authorId: true },
      });
      if (!post) fail(404, 'COMMENT_THREAD_UNAVAILABLE');
      const parent = input.parentId ? await tx.communityComment.findFirst({
        where: { ...commentVisibility(excluded), id: input.parentId, postId, parentId: null }, select: { authorId: true },
      }) : null;
      if (input.parentId && !parent) fail(404, 'COMMENT_PARENT_UNAVAILABLE');
      if (await tx.communityComment.count({ where: { authorId: actor, createdAt: { gt: new Date(Date.now()-86_400_000) } } }) >= 25) {
        fail(429, 'COMMUNITY_RATE_LIMITED');
      }
      const result = await tx.communityComment.create({ data: { postId, authorId: actor, ...input }, select: { id: true } });
      const recipient = parent?.authorId ?? post.authorId;
      if (recipient !== actor && await tx.communityConsent.findFirst({
        where: { userId: recipient, version, contact: true }, select: { userId: true },
      })) await notify(tx, recipient, 'accountUpdate', `comment:${result.id}`, 'inApp');
      return result;
    });
  }

  withdrawComment(actor: string, id: string) {
    return this.write(async tx => {
      await this.lock(tx, actor);
      const result = await tx.communityComment.updateMany({ where: { id, authorId: actor, withdrawnAt: null },
        data: { withdrawnAt: new Date() } });
      if (!result.count) fail(404, 'COMMENT_NOT_FOUND');
    });
  }

  async organizations(actor: string) {
    const memberships = await this.db.membership.findMany({
      where: { userId: actor, role: { in: ['owner', 'admin'] } },
      select: { organization: { select: { id: true, name: true } } },
      orderBy: { organizationId: 'asc' }, take: 50,
    });
    return memberships.map(row => row.organization);
  }

  async supplierOrganizations(actor: string) {
    const memberships = await this.db.membership.findMany({ where: { userId: actor,
      organization: { commercialProfile: commercialRole('supplier', true), companies: { none: { suspendedAt: { not: null } } } } },
    select: { organization: { select: { id: true, name: true } } }, orderBy: { organizationId: 'asc' }, take: 50 });
    return memberships.map(row => row.organization);
  }

  async importerOrganizations(actor: string) {
    const memberships = await this.db.membership.findMany({ where: { userId: actor,
      organization: { commercialProfile: commercialRole('importer', true), companies: { none: { suspendedAt: { not: null } } } } },
    select: { organization: { select: { id: true, name: true } } }, orderBy: { organizationId: 'asc' }, take: 50 });
    return memberships.map(row => row.organization);
  }

  withdraw(actor: string, id: string) {
    return this.write(async tx => {
      await this.lock(tx, actor);
      const result = await tx.communityPost.updateMany({ where: { id, authorId: actor }, data: { published: false } });
      if (!result.count) fail(404, 'POST_NOT_FOUND');
    });
  }

  request(actor: string, postId: string, supplierOrganizationId?: string, importerOrganizationId?: string) {
    return this.write(async tx => {
      const post = await tx.communityPost.findFirst({ where: { id: postId, ...visible() }, select: { authorId: true, organizationId: true } });
      if (!post || post.authorId === actor) fail(404, 'CONTACT_UNAVAILABLE');
      const remote = post.authorId;
      await this.lock(tx, actor, remote);
      if (!await tx.communityPost.findFirst({ where: { id: postId, ...visible() }, select: { id: true } })) fail(404, 'CONTACT_UNAVAILABLE');
      await this.allowed(tx, actor, 'contact');
      await this.allowed(tx, remote, 'contact');
      await this.noBlock(tx, actor, remote);
      const [firstId, secondId] = [actor, remote].sort();
      const remoteImporter = await tx.membership.findFirst({ where: { userId: remote,
        organization: { commercialProfile: commercialRole('importer') } }, select: { userId: true } });
      const actorImporter = await tx.membership.findFirst({ where: { userId: actor,
        organization: { commercialProfile: commercialRole('importer') } }, select: { userId: true } });
      if (!remoteImporter && (actorImporter || importerOrganizationId)) {
        if (supplierOrganizationId) fail(403, 'IMPORTER_ORGANIZATION_REQUIRED');
        const candidates = await tx.membership.findMany({ where: { userId: actor, organizationId: importerOrganizationId,
          organization: { commercialProfile: commercialRole('importer', true) },
        }, select: { organizationId: true }, take: 2 });
        const selected = candidates.length === 1 ? candidates[0].organizationId : undefined;
        if (!selected || !await approvedImporter(tx, actor, selected)) fail(403, 'IMPORTER_ORGANIZATION_REQUIRED');
        const commercial = await bindCommercialPair(tx, remote, selected, post.organizationId);
        return this.openContact(tx, actor, firstId, secondId, commercial.id, actor);
      }
      if (importerOrganizationId) fail(404, 'CONTACT_UNAVAILABLE');
      const commercial = await approvedImporter(tx, remote, post.organizationId)
        ? await bindCommercialPair(tx, actor, post.organizationId, supplierOrganizationId) : null;
      if (!commercial && (remoteImporter || supplierOrganizationId || await tx.organization.findFirst({ where: { id: post.organizationId,
        commercialProfile: commercialRole('importer') }, select: { id: true } }))) fail(404, 'CONTACT_UNAVAILABLE');
      return this.openContact(tx, actor, firstId, secondId, commercial?.id, commercial ? remote : undefined);
    });
  }

  requestCompany(actor: string, companyId: string, importerOrganizationId?: string) {
    return this.write(async tx => {
      const eligible = { ...publicCompanyEligibility, id: companyId };
      const company = await tx.company.findFirst({ where: eligible, select: { organizationId: true } });
      if (!company) fail(404, 'CONTACT_UNAVAILABLE');
      const organizationId = company.organizationId;
      const representative = {
        organizationId, role: { in: ['owner', 'admin'] },
        user: { emailVerifiedAt: { not: null }, communityConsent: { version, contact: true } },
      } satisfies Prisma.MembershipWhereInput;
      const recipient = await tx.membership.findFirst({
        where: representative, orderBy: [{ role: 'asc' }, { userId: 'asc' }], select: { userId: true },
      });
      if (!recipient || recipient.userId === actor) fail(404, 'CONTACT_UNAVAILABLE');
      const remote = recipient.userId;
      await this.lock(tx, actor, remote);
      if (!await tx.company.findFirst({ where: { ...eligible, organizationId }, select: { id: true } }) ||
          !await tx.membership.findFirst({ where: { ...representative, userId: remote }, select: { userId: true } }) ||
          await tx.membership.findFirst({ where: { userId: actor, organizationId }, select: { userId: true } })) {
        fail(404, 'CONTACT_UNAVAILABLE');
      }
      await this.allowed(tx, actor, 'contact');
      await this.allowed(tx, remote, 'contact');
      await this.noBlock(tx, actor, remote);
      const [firstId, secondId] = [actor, remote].sort();
      const importerMembership = await tx.membership.findFirst({ where: { userId: actor, organization: {
        commercialProfile: commercialRole('importer'),
      } }, select: { userId: true } });
      if (importerOrganizationId || importerMembership) {
        if (!importerOrganizationId || !await approvedImporter(tx, actor, importerOrganizationId)) {
          fail(403, 'IMPORTER_ORGANIZATION_REQUIRED');
        }
        const commercial = await bindCommercialPair(tx, remote, importerOrganizationId, organizationId);
        return this.openContact(tx, actor, firstId, secondId, commercial.id, actor, true);
      }
      if (await tx.membership.findFirst({ where: { userId: remote, organization: {
        commercialProfile: commercialRole('importer'),
      } }, select: { userId: true } })) fail(404, 'CONTACT_UNAVAILABLE');
      return this.openContact(tx, actor, firstId, secondId, undefined, undefined, true);
    });
  }

  private async openContact(tx: Prisma.TransactionClient, actor: string, firstId: string, secondId: string,
    pairId?: string, importerUserId?: string, reuseAccepted = false) {
      const scope = { commercialPairId: pairId ?? null, importerUserId: importerUserId ?? null };
      const prior = await tx.memberContact.findFirst({ where: { firstId, secondId, ...scope } });
      if (prior) {
        if (prior.state === 'pending' && prior.requesterId === actor) return { id: prior.id, state: prior.state };
        if (reuseAccepted && prior.state === 'accepted') return { id: prior.id, state: prior.state };
        if (prior.state !== 'closed') fail(409, 'CONTACT_ALREADY_EXISTS');
      }
      const count = await tx.memberContact.count({ where: { requesterId: actor, createdAt: { gt: new Date(Date.now()-86_400_000) } } });
      if (count >= 15) fail(429, 'COMMUNITY_RATE_LIMITED');
      const row = prior ? await tx.memberContact.update({ where: { id: prior.id }, data: {
        requesterId: actor, state: 'pending', createdAt: new Date(), epoch: { increment: 1 },
      } }) : await tx.memberContact.create({ data: { firstId, secondId, requesterId: actor, ...scope } });
      await notify(tx, firstId === actor ? secondId : firstId, 'accountUpdate',
        `contact:${row.id}:${row.epoch}:request`, 'inApp');
      return { id: row.id, state: row.state };
  }

  async contacts(actor: string) {
    const excluded = await this.blockedPeers(this.db, actor);
    const rows = await this.db.memberContact.findMany({ where: {
      OR: [{ firstId: actor, secondId: { notIn: excluded } }, { secondId: actor, firstId: { notIn: excluded } }],
      state: { in: ['pending', 'accepted', 'declined'] } }, take: 50, orderBy: { createdAt: 'desc' } });
    const peer = (row: typeof rows[number]) => row.firstId === actor ? row.secondId : row.firstId;
    const names = await this.db.user.findMany({ where: {
      id: { in: rows.filter(row => !row.commercialPairId && !row.importerUserId).map(peer) },
      emailVerifiedAt: { not: null },
      communityConsent: { version, contact: true },
      memberships: { none: { organization: { commercialProfile: commercialRole('importer') } } } },
      select: { id: true, name: true } });
    const byId = new Map(names.filter(row => !containsContactDetails(row.name)).map(row => [row.id, row.name]));
    return rows.map(row => {
      const incoming = row.requesterId !== actor;
      return { id: row.id, state: row.state, incoming, direction: incoming ? 'incoming' : 'outgoing',
        epoch: row.epoch, createdAt: row.createdAt,
        name: !row.commercialPairId && !row.importerUserId ? byId.get(peer(row)) : undefined };
    });
  }

  private async contact(tx: Prisma.TransactionClient, actor: string, id: string, write: boolean) {
    const original = await tx.memberContact.findFirst({ where: { id, OR: [{ firstId: actor }, { secondId: actor }] } });
    if (!original) fail(404, 'CONTACT_UNAVAILABLE');
    const other = original.firstId === actor ? original.secondId : original.firstId;
    if (write) await this.lock(tx, actor, other);
    await this.noBlock(tx, actor, other);
    await this.allowed(tx, actor, 'contact');
    await this.allowed(tx, other, 'contact');
    return tx.memberContact.findUniqueOrThrow({ where: { id } });
  }

  respond(actor: string, id: string, input: unknown) {
    const { accept, epoch } = parse(z.strictObject({ accept: z.boolean(), epoch: z.number().int().positive().optional() }), input);
    return this.write(async tx => {
      const link = await this.contact(tx, actor, id, true);
      if (epoch !== undefined && link.epoch !== epoch) fail(409, 'CONTACT_REQUEST_CHANGED');
      if (link.state !== 'pending' || link.requesterId === actor) fail(403, 'RECIPIENT_REQUIRED');
      const state = accept ? 'accepted' : 'declined';
      await tx.memberContact.update({ where: { id }, data: { state } });
      await notify(tx, link.requesterId, 'accountUpdate', `contact:${id}:${link.epoch}:${state}`, 'inApp');
      return { id, state };
    });
  }

  cancel(actor: string, id: string, input: unknown) {
    const { epoch } = parse(z.strictObject({ epoch: z.number().int().positive() }), input);
    return this.write(async tx => {
      const link = await this.contact(tx, actor, id, true);
      if (link.epoch !== epoch) fail(409, 'CONTACT_REQUEST_CHANGED');
      if (link.state !== 'pending' || link.requesterId !== actor) fail(403, 'REQUESTER_REQUIRED');
      await tx.memberContact.update({ where: { id }, data: { state: 'closed' } });
      const recipient = link.firstId === actor ? link.secondId : link.firstId;
      await notify(tx, recipient, 'accountUpdate', `contact:${id}:${link.epoch}:cancelled`, 'inApp');
      return { id, state: 'closed' };
    });
  }

  messages(actor: string, id: string, before?: string) {
    return this.write(async tx => {
      const link = await this.contact(tx, actor, id, true);
      if (link.state !== 'accepted') fail(403, 'CONTACT_NOT_ACCEPTED');
      const access = await chatAccess(tx, link, actor);
      const plan = access?.locked ? await tx.subscriptionPlan.findFirst({ where: { id: 'supplier-monthly', enabled: true },
        select: { currency: true, monthlyMinor: true } }) : undefined;
      const importerProfile = access?.entitled && !access.importer ? await disclosedImporter(tx, access.importerOrganizationId) : undefined;
      const paywall = access && !access.importer ? { locked: access.locked, entitled: access.entitled, entitledUntil: access.entitledUntil,
        freeRepliesRemaining: access.freeRepliesRemaining, importerProfile, plan } : undefined;
      if (access?.locked) return { data: [], paywall, nextCursor: null };
      const where = { contactId: id, hiddenAt: null, epoch: link.epoch,
        freeReadable: access && !access.importer && !access.entitled ? true : undefined };
      const cursor = before ? await tx.memberMessage.findFirst({ where: { ...where, id: before }, select: { id: true, createdAt: true } }) : null;
      if (before && !cursor) fail(404, 'MESSAGE_CURSOR_UNAVAILABLE');
      const rows = await tx.memberMessage.findMany({ where: { ...where, OR: cursor ? [
        { createdAt: { lt: cursor.createdAt } }, { createdAt: cursor.createdAt, id: { lt: cursor.id } },
      ] : undefined }, select: { id: true, senderId: true, text: true, createdAt: true },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }], take: 51 });
      return { data: rows.slice(0, 50).reverse().map(({ senderId, ...row }) => ({ ...row, mine: senderId === actor })),
        paywall, attachmentsAllowed: !access, nextCursor: rows.length > 50 ? rows[49].id : null };
    });
  }

  send(actor: string, id: string, input: unknown) {
    const body = parse(z.strictObject({ text: text(1500), clientMessageId: uuid.optional() }), input);
    return this.sendMessage(actor, id, body);
  }

  sendPurchaseRequest(actor: string, id: string, input: unknown) {
    const purchase = parse(targetedPurchaseInput, input);
    return this.sendMessage(actor, id, undefined, purchase);
  }

  private sendMessage(actor: string, id: string, message?: { text: string; clientMessageId?: string },
    purchase?: z.infer<typeof targetedPurchaseInput>) {
    return this.write(async tx => {
      const link = await this.contact(tx, actor, id, true);
      if (link.state !== 'accepted') fail(403, 'CONTACT_NOT_ACCEPTED');
      const access = await chatAccess(tx, link, actor);
      let body = message!;
      if (purchase) {
        if (!access?.importer) fail(403, 'IMPORTER_ORGANIZATION_REQUIRED');
        if (containsContactDetails(purchase.specifications) || containsContactDetails(purchase.unit)) {
          fail(400, 'PURCHASE_CONTACT_DETAILS');
        }
        const pair = await tx.commercialConversationPair.findUniqueOrThrow({ where: { id: access.pairId } });
        const product = await tx.product.findFirst({ where: { id: purchase.productId, published: true,
          companies: { some: { ...publicCompanyEligibility, id: purchase.companyId, organizationId: pair.supplierOrganizationId } },
        }, select: { nameEn: true, nameAr: true } });
        if (!product) fail(404, 'PURCHASE_PRODUCT_UNAVAILABLE');
        if (containsContactDetails(product.nameEn) || containsContactDetails(product.nameAr)) {
          fail(400, 'PURCHASE_CONTACT_DETAILS');
        }
        body = {
          clientMessageId: purchase.clientMessageId,
          text: `Purchase request / طلب شراء\n${product.nameEn} / ${product.nameAr}\nQuantity / الكمية: ${purchase.quantity} ${purchase.unit}\nExpires / صالح حتى: ${purchase.expiresAt.toISOString().slice(0, 10)}\n${purchase.specifications}`,
        };
      }
      if (access && !body.clientMessageId) fail(400, 'CLIENT_MESSAGE_ID_REQUIRED');
      if (access?.locked) fail(403, 'SUBSCRIPTION_REQUIRED');
      if (body.clientMessageId) {
        const prior = await tx.memberMessage.findUnique({ where: { contactId_senderId_clientMessageId: {
          contactId: id, senderId: actor, clientMessageId: body.clientMessageId,
        } }, select: { id: true, text: true, epoch: true, createdAt: true } });
        if (prior) {
          if (prior.epoch !== link.epoch || prior.text !== body.text) fail(409, 'MESSAGE_ID_CONFLICT');
          return { id: prior.id, createdAt: prior.createdAt };
        }
      }
      const freeReadable = Boolean(access && (purchase || !containsContactDetails(body.text)));
      if (access && !access.entitled && !freeReadable) fail(400, 'FREE_CHAT_CONTACT_DETAILS');
      if (await tx.memberMessage.count({ where: { senderId: actor, createdAt: { gt: new Date(Date.now()-60_000) } } }) >= 20) {
        fail(429, 'COMMUNITY_RATE_LIMITED');
      }
      const row = await tx.memberMessage.create({ data: { contactId: id, senderId: actor, ...body, epoch: link.epoch, freeReadable } });
      const recipient = link.firstId === actor ? link.secondId : link.firstId;
      if (access?.importer) {
        const { importerReplies } = await tx.commercialConversationPair.update({ where: { id: access.pairId },
          data: { importerReplies: { increment: 1 } }, select: { importerReplies: true } });
        if (!access.entitled && importerReplies === 3) {
          await notify(tx, recipient, 'conversationLocked', `message:${row.id}`);
        } else if (access.entitled || importerReplies <= 2) {
          await notify(tx, recipient, !access.entitled && importerReplies === 2 ? 'secondFreeReply' : 'importerReply', `message:${row.id}`);
        }
      } else {
        await notify(tx, recipient, 'message', `message:${row.id}`);
      }
      return { id: row.id, createdAt: row.createdAt };
    });
  }

  block(actor: string, id: string) {
    return this.write(async tx => {
      const link = await tx.memberContact.findFirst({ where: { id, OR: [{ firstId: actor }, { secondId: actor }] } });
      if (!link) fail(404, 'CONTACT_UNAVAILABLE');
      const targetId = link.firstId === actor ? link.secondId : link.firstId;
      await this.lock(tx, actor, targetId);
      await tx.memberBlock.upsert({ where: { actorId_targetId: { actorId: actor, targetId } },
        create: { actorId: actor, targetId }, update: {} });
      await tx.memberContact.updateMany({
        where: { firstId: link.firstId, secondId: link.secondId, state: { not: 'closed' } },
        data: { state: 'closed' },
      });
    });
  }

  async blockedAccounts(actor: string) {
    const blocks = await this.db.memberBlock.findMany({
      where: { actorId: actor }, select: { targetId: true, createdAt: true },
      orderBy: [{ createdAt: 'desc' }, { targetId: 'asc' }],
    });
    if (!blocks.length) return [];
    const targets = blocks.map(block => block.targetId);
    const contacts = await this.db.memberContact.findMany({
      where: { OR: [{ firstId: actor, secondId: { in: targets } }, { secondId: actor, firstId: { in: targets } }] },
      select: { id: true, firstId: true, secondId: true, commercialPairId: true, importerUserId: true },
      orderBy: { id: 'asc' },
    });
    const handles = new Map<string, string>();
    const protectedPeers = new Set<string>();
    for (const contact of contacts) {
      const other = contact.firstId === actor ? contact.secondId : contact.firstId;
      if (!handles.has(other)) handles.set(other, contact.id);
      if (contact.commercialPairId || contact.importerUserId) protectedPeers.add(other);
    }
    const names = await this.db.user.findMany({
      where: { id: { in: targets.filter(id => !protectedPeers.has(id)) },
        emailVerifiedAt: { not: null }, communityConsent: { version, contact: true },
        memberships: { none: { organization: { commercialProfile: commercialRole('importer') } } } },
      select: { id: true, name: true },
    });
    const byId = new Map(names.filter(row => !containsContactDetails(row.name)).map(row => [row.id, row.name]));
    return blocks.flatMap(({ targetId, createdAt }) => {
      const id = handles.get(targetId);
      return id ? [{ id, name: byId.get(targetId), createdAt }] : [];
    });
  }

  unblock(actor: string, id: string) {
    return this.write(async tx => {
      const link = await tx.memberContact.findFirst({ where: { id, OR: [{ firstId: actor }, { secondId: actor }] } });
      if (!link) fail(404, 'CONTACT_UNAVAILABLE');
      const targetId = link.firstId === actor ? link.secondId : link.firstId;
      await this.lock(tx, actor, targetId);
      const removed = await tx.memberBlock.deleteMany({ where: { actorId: actor, targetId } });
      if (removed.count) {
        // Legacy blocks only closed one contact. Keep any other pre-block permissions closed.
        await tx.memberContact.updateMany({
          where: { firstId: link.firstId, secondId: link.secondId, state: { in: ['pending', 'accepted'] } },
          data: { state: 'closed' },
        });
      }
    });
  }

  private async attachmentScope(tx: Prisma.TransactionClient, actor: string | undefined,
    scope: 'posts' | 'contacts', id: string, upload = false) {
    if (scope === 'posts') {
      if (actor) await this.lock(tx, actor);
      const post = await tx.communityPost.findFirst({ where: { id,
        ...threadVisibility(actor ? await this.blockedPeers(tx, actor) : []),
        ...(upload ? { authorId: actor } : {}) }, select: { authorId: true, organizationId: true } });
      if (!post) fail(404, 'ATTACHMENT_UNAVAILABLE');
      return { postId: id, ownerId: post.authorId, organizationId: post.organizationId };
    }
    if (!actor) fail(404, 'ATTACHMENT_UNAVAILABLE');
    const link = await this.contact(tx, actor, id, true);
    if (link.state !== 'accepted' || await chatAccess(tx, link, actor)) fail(403, 'ATTACHMENT_UNAVAILABLE');
    return { contactId: id, contactEpoch: link.epoch };
  }

  async addAttachment(actor: string, scope: 'posts' | 'contacts', parent: string, file?: Express.Multer.File) {
    if (!file) fail(400, 'ATTACHMENT_REQUIRED');
    await this.write(tx => this.attachmentScope(tx, actor, scope, parent, true));
    const content = await prepareAttachment(file.buffer, file.mimetype, scope === 'posts');
    return this.write(async tx => {
      const { ownerId: _owner, organizationId: _organization, ...where } =
        await this.attachmentScope(tx, actor, scope, parent, true);
      const now = new Date();
      const daily = await tx.communityAttachment.aggregate({ where: { uploaderId: actor,
        createdAt: { gt: new Date(now.getTime() - 86_400_000) } }, _sum: { byteLength: true }, _count: true });
      const stored = await tx.communityAttachment.aggregate({ where: { uploaderId: actor, purgedAt: null },
        _sum: { byteLength: true } });
      if (daily._count >= 10 || (daily._sum.byteLength ?? 0) + content.length > 30 * 1024 * 1024 ||
          (stored._sum.byteLength ?? 0) + content.length > 100 * 1024 * 1024 ||
          await tx.communityAttachment.count({ where: { ...where, deletedAt: null, purgedAt: null } }) >= 20) {
        fail(429, 'ATTACHMENT_QUOTA');
      }
      const id = randomUUID();
      return tx.communityAttachment.create({ data: { ...where, id, uploaderId: actor, mime: file.mimetype,
        byteLength: content.length, content: seal(content, `community-attachment:${id}`),
        retainUntil: scope === 'contacts' ? new Date(now.getTime() + 180 * 86_400_000) : null },
        select: { id: true } });
    });
  }

  listAttachments(actor: string | undefined, scope: 'posts' | 'contacts', parent: string) {
    return this.write(async tx => {
      const { ownerId, organizationId: _organization, ...where } = await this.attachmentScope(tx, actor, scope, parent);
      const data = await tx.communityAttachment.findMany({ where: { ...where, deletedAt: null, hiddenAt: null, purgedAt: null,
        ...(scope === 'contacts' ? { retainUntil: { gt: new Date() } } :
          actor && actor === ownerId ? {} : { approvedAt: { not: null } }) },
        select: { id: true, mime: true, byteLength: true, uploaderId: true, approvedAt: true },
        take: 20, orderBy: { createdAt: 'asc' } });
      return { data: data.map(({ uploaderId, approvedAt, ...row }) => {
        const expires = Date.now() + 90_000;
        const pending = scope === 'posts' && !approvedAt;
        return { ...row, pending, canWithdraw: actor === uploaderId, download: pending ? undefined :
          `attachments/${row.id}/content?expires=${expires}&token=${attachmentToken(row.id, actor, expires)}` };
      }) };
    });
  }

  private async visibleAttachment(tx: Prisma.TransactionClient, actor: string | undefined, id: string) {
    const row = await tx.communityAttachment.findFirst({ where: { id, deletedAt: null, hiddenAt: null, purgedAt: null },
      select: { id: true, postId: true, contactId: true, contactEpoch: true, retainUntil: true, approvedAt: true,
        mime: true, uploaderId: true, byteLength: true } });
    if (!row) fail(404, 'ATTACHMENT_UNAVAILABLE');
    const scope = await this.attachmentScope(tx, actor, row.postId ? 'posts' : 'contacts', (row.postId ?? row.contactId)!);
    if (row.postId ? !row.approvedAt :
      scope.contactEpoch !== row.contactEpoch || !row.retainUntil || row.retainUntil <= new Date()) fail(404, 'ATTACHMENT_UNAVAILABLE');
    return { ...row, organizationId: scope.organizationId };
  }

  downloadAttachment(actor: string | undefined, id: string, expires: number, token: string) {
    verifyAttachmentToken(id, actor, expires, token);
    return this.write(async tx => {
      const row = await this.visibleAttachment(tx, actor, id);
      const stored = await tx.communityAttachment.findFirst({ where: { id, deletedAt: null, hiddenAt: null, purgedAt: null },
        select: { content: true } });
      if (!stored?.content) fail(404, 'ATTACHMENT_UNAVAILABLE');
      return { mime: row.mime, content: openPrivate(stored.content, `community-attachment:${id}`) };
    });
  }

  withdrawAttachment(actor: string, id: string) {
    return this.write(async tx => {
      await this.lock(tx, actor);
      const now = new Date();
      const result = await tx.communityAttachment.updateMany({ where: { id, uploaderId: actor, deletedAt: null },
        data: { deletedAt: now } });
      if (!result.count) fail(404, 'ATTACHMENT_UNAVAILABLE');
      await tx.communityAttachment.updateMany({ where: { id, legalHold: false, purgedAt: null },
        data: { content: null, purgedAt: now } });
    });
  }

  async attachmentQueue(actor: string) {
    return this.write(async tx => {
      await this.reviewer(tx, actor, false);
      return tx.communityAttachment.findMany({ where: { post: threadVisibility([]), uploaderId: { not: actor },
        approvedAt: null, deletedAt: null, hiddenAt: null, purgedAt: null },
        select: { id: true, mime: true, byteLength: true, createdAt: true, postId: true },
        take: 50, orderBy: { createdAt: 'asc' } });
    });
  }

  reviewAttachment(actor: string, id: string, action: 'preview' | 'approve' | 'reject' | 'hold' | 'release') {
    return this.write(async tx => {
      await this.reviewer(tx, actor, false);
      await tx.$queryRaw`SELECT id FROM "CommunityAttachment" WHERE id = ${id}::uuid FOR UPDATE`;
      const row = await tx.communityAttachment.findFirst({ where: { id }, include: {
        post: { select: { organizationId: true } },
      } });
      if (!row || row.uploaderId === actor || (row.post && await tx.membership.count({
        where: { organizationId: row.post.organizationId, userId: actor },
      })) || (row.contactId && await tx.memberContact.count({ where: { id: row.contactId,
        OR: [{ firstId: actor }, { secondId: actor }] } }))) fail(404, 'ATTACHMENT_UNAVAILABLE');
      if (action === 'hold' || action === 'release') {
        if (row.purgedAt) fail(409, 'ATTACHMENT_UNAVAILABLE');
        await tx.communityAttachment.update({ where: { id }, data: { legalHold: action === 'hold' } });
      } else {
        if (!row.postId || row.approvedAt || row.deletedAt || row.purgedAt || row.hiddenAt || !row.content ||
            !await tx.communityPost.count({ where: { id: row.postId, ...threadVisibility([]) } })) fail(404, 'ATTACHMENT_UNAVAILABLE');
        if (action === 'preview') {
          await tx.communityAttachmentEvent.create({ data: { attachmentId: id, actorId: actor, action } });
          return { mime: row.mime, content: openPrivate(row.content, `community-attachment:${id}`) };
        }
        if (action === 'approve' && !await tx.communityAttachmentEvent.count({
          where: { attachmentId: id, actorId: actor, action: 'preview' },
        })) fail(409, 'ATTACHMENT_PREVIEW_REQUIRED');
        const now = new Date();
        await tx.communityAttachment.update({ where: { id }, data: action === 'approve'
          ? { approvedAt: now, approvedBy: actor }
          : { deletedAt: now, ...(row.legalHold ? {} : { content: null, purgedAt: now }) } });
        await notify(tx, row.uploaderId, 'accountUpdate', `attachment:${id}:${action}`, 'inApp');
      }
      await tx.communityAttachmentEvent.create({ data: { attachmentId: id, actorId: actor, action } });
    });
  }

  async purgeAttachments() {
    const now = new Date();
    await this.db.communityAttachment.updateMany({ where: { legalHold: false, purgedAt: null, OR: [
      { deletedAt: { not: null } }, { retainUntil: { lte: now } },
      { post: { is: { OR: [{ published: false }, { expiresAt: { lte: now } }] } } },
    ] }, data: { content: null, purgedAt: now } });
  }

  onModuleInit() {
    if (process.env.NODE_ENV === 'production' ||
        (process.env.NODE_ENV === 'test' && process.env.INDEX_FUNCTIONAL_TEST !== '1')) return;
    this.purgeExpiredAttachments();
    this.attachmentCleanup = setInterval(() => this.purgeExpiredAttachments(), 15 * 60_000).unref();
  }

  onModuleDestroy() { clearInterval(this.attachmentCleanup); }

  private purgeExpiredAttachments() {
    void this.purgeAttachments().catch(() => this.logger.error('Community attachment cleanup failed'));
  }

  private async reviewCompany(tx: Prisma.TransactionClient, id: string) {
    const company = await tx.company.findFirst({ where: { ...publicCompanyEligibility, id },
      select: { organizationId: true } });
    if (!company) fail(404, 'COMPANY_UNAVAILABLE');
    return company;
  }

  private async eligibleQuotes(tx: Prisma.TransactionClient, actor: string, companyId: string) {
    await this.allowed(tx, actor, 'posting');
    const { organizationId: providerId } = await this.reviewCompany(tx, companyId);
    if (await tx.company.count({ where: { ...publicCompanyEligibility, organizationId: providerId } }) !== 1) {
      fail(409, 'QUOTE_PROVIDER_AMBIGUOUS');
    }
    if (await tx.membership.count({ where: { userId: actor, organizationId: providerId } })) fail(403, 'SELF_REVIEW_NOT_ALLOWED');
    const excluded = await this.blockedPeers(tx, actor);
    return { providerId, where: {
      providerId, submittedBy: { notIn: [...excluded, actor] },
      request: { submittedAt: { not: null }, status: { not: 'draft' }, providerIds: { has: providerId },
        ownerId: { not: providerId }, owner: { memberships: { some: { userId: actor, role: { in: ['owner', 'admin'] } } } } },
    } satisfies Prisma.FreightQuotationWhereInput };
  }

  reviewOptions(actor: string, companyId: string) {
    return this.write(async tx => {
      const { where } = await this.eligibleQuotes(tx, actor, companyId);
      const reviewed = await tx.quoteInteractionReview.findMany({ where: { providerId: where.providerId,
        request: where.request }, select: { requestId: true } });
      const data = await tx.freightQuotation.findMany({ where: { ...where,
        requestId: { notIn: reviewed.map(row => row.requestId) } }, distinct: ['requestId'], orderBy: [{ createdAt: 'desc' }, { version: 'desc' }],
        take: 30, select: { requestId: true, version: true, createdAt: true } });
      return { data };
    });
  }

  quoteReviews(actor: string | undefined, companyId: string, after?: string) {
    return this.write(async tx => {
      const { organizationId: providerId } = await this.reviewCompany(tx, companyId);
      const excluded = actor ? await this.blockedPeers(tx, actor) : [];
      const data = await tx.quoteInteractionReview.findMany({ where: { companyId, providerId, hiddenAt: null,
        reviewer: { communityConsent: { version, posting: true } }, reviewerId: { notIn: excluded }, ...(after ? { id: { gt: after } } : {}) }, orderBy: { id: 'asc' },
        take: 21, select: { id: true, responsiveness: true, communication: true, professionalism: true } });
      return { data: data.slice(0, 20), nextCursor: data.length > 20 ? data[19].id : null,
        serviceExperience: 'unavailable' };
    });
  }

  addQuoteReview(actor: string, companyId: string, input: unknown) {
    const rating = z.number().int().min(1).max(5);
    const { requestId, version: quotationVersion, ...ratings } = parse(z.strictObject({
      requestId: uuid, version: z.number().int().positive(), responsiveness: rating, communication: rating, professionalism: rating,
    }), input);
    return this.write(async tx => {
      await this.lock(tx, actor);
      const { providerId, where } = await this.eligibleQuotes(tx, actor, companyId);
      const quote = await tx.freightQuotation.findFirst({ where: { ...where, requestId, version: quotationVersion },
        select: { request: { select: { ownerId: true } } } });
      if (!quote) fail(404, 'QUOTE_INTERACTION_UNAVAILABLE');
      const id = randomUUID();
      const result = await tx.quoteInteractionReview.createMany({ data: { id, companyId, reviewerId: actor,
        buyerId: quote.request.ownerId, requestId, providerId, quotationVersion, ...ratings }, skipDuplicates: true });
      if (!result.count) fail(409, 'QUOTE_REVIEW_EXISTS');
      return { id };
    });
  }

  report(actor: string, input: unknown) {
    const { targetType, targetId, reason } = parse(z.strictObject({
      targetType: z.enum(['post', 'message', 'comment', 'review', 'attachment']), targetId: uuid, reason: z.enum(['spam', 'impersonation', 'harassment', 'privacy', 'other']),
    }), input);
    return this.write(async tx => {
      const attachment = targetType === 'attachment' ? await this.visibleAttachment(tx, actor, targetId) : undefined;
      await this.lock(tx, actor);
      if (await tx.communityReport.count({ where: { reporterId: actor, createdAt: { gt: new Date(Date.now()-86_400_000) } } }) >= 10) {
        fail(429, 'COMMUNITY_RATE_LIMITED');
      }
      let subjectId: string;
      let organizationId: string | undefined;
      let snapshot: Prisma.InputJsonObject;
      if (targetType === 'post') {
        const post = await tx.communityPost.findFirst({ where: { id: targetId, ...visible() },
          select: { ...publicPost, authorId: true, organizationId: true } });
        if (!post) fail(404, 'REPORT_TARGET_UNAVAILABLE');
        ({ authorId: subjectId, organizationId, ...snapshot } = { ...post, createdAt: post.createdAt.toISOString(),
          expiresAt: post.expiresAt?.toISOString() ?? null });
      } else if (targetType === 'comment') {
        const excluded = await this.blockedPeers(tx, actor);
        const comment = await tx.communityComment.findFirst({ where: { id: targetId, ...commentVisibility(excluded) },
          select: { id: true, authorId: true, body: true, createdAt: true, post: { select: { organizationId: true } } } });
        if (!comment) fail(404, 'REPORT_TARGET_UNAVAILABLE');
        subjectId = comment.authorId;
        organizationId = comment.post.organizationId;
        snapshot = { id: comment.id, body: comment.body, createdAt: comment.createdAt.toISOString() };
      } else if (targetType === 'review') {
        const excluded = await this.blockedPeers(tx, actor);
        const review = await tx.quoteInteractionReview.findFirst({ where: { id: targetId, hiddenAt: null,
          reviewerId: { notIn: excluded }, reviewer: { communityConsent: { version, posting: true } } } });
        if (!review) fail(404, 'REPORT_TARGET_UNAVAILABLE');
        const company = await this.reviewCompany(tx, review.companyId);
        if (company.organizationId !== review.providerId) fail(404, 'REPORT_TARGET_UNAVAILABLE');
        subjectId = review.reviewerId;
        organizationId = review.providerId;
        snapshot = { id: review.id, responsiveness: review.responsiveness,
          communication: review.communication, professionalism: review.professionalism };
      } else if (attachment) {
        subjectId = attachment.uploaderId;
        organizationId = attachment.organizationId;
        snapshot = { id: attachment.id, mime: attachment.mime, byteLength: attachment.byteLength };
      } else {
        // Historical participants can report abuse even after blocking closes the thread.
        const message = await tx.memberMessage.findFirst({ where: { id: targetId, hiddenAt: null,
          contact: { OR: [{ firstId: actor }, { secondId: actor }] } },
          select: { id: true, senderId: true, text: true, createdAt: true } });
        if (!message) fail(404, 'REPORT_TARGET_UNAVAILABLE');
        subjectId = message.senderId;
        snapshot = { id: message.id, text: message.text, createdAt: message.createdAt.toISOString() };
      }
      if (actor === subjectId) fail(400, 'SELF_REPORT_NOT_ALLOWED');
      return tx.communityReport.create({ data: { reporterId: actor, subjectId, organizationId, targetId, targetType, reason,
        snapshot, snapshotHash: createHash('sha256').update(JSON.stringify(snapshot)).digest('hex'),
        snapshotRetainUntil: this.retentionDeadline(),
        events: { create: { actorId: actor, action: 'reported' } } }, select: reportSummary });
    });
  }

  private retentionDeadline() {
    const hours = Number(process.env.M6_REPORT_RETENTION_HOURS);
    return Number.isInteger(hours) && hours >= 1 && hours <= 8760 ? new Date(Date.now() + hours * 3600_000) : undefined;
  }

  async myReports(actor: string) {
    const rows = await this.db.communityReport.findMany({ where: { OR: [{ reporterId: actor }, { subjectId: actor, state: { not: 'open' } }] },
      select: { ...reportSummary, reporterId: true, subjectId: true }, orderBy: { createdAt: 'desc' }, take: 50 });
    return rows.map(({ reporterId, subjectId, ...row }) => ({
      ...row, canAppeal: (row.state === 'dismissed' && reporterId === actor) || (row.state === 'actioned' && subjectId === actor),
    }));
  }

  private async reviewer(tx: Prisma.TransactionClient, actor: string, appeal: boolean) {
    const user = await tx.user.findUnique({ where: { id: actor },
      select: { communityModerator: true, communityAppealReviewer: true } });
    if (!(appeal ? user?.communityAppealReviewer : user?.communityModerator)) fail(403, 'COMMUNITY_REVIEW_REQUIRED');
  }

  async queue(actor: string, appeal: boolean) {
    await this.reviewer(this.db, actor, appeal);
    const memberships = await this.db.membership.findMany({ where: { userId: actor }, select: { organizationId: true } });
    return this.db.communityReport.findMany({ where: { state: appeal ? 'appealed' : 'open', reporterId: { not: actor },
      subjectId: { not: actor }, ...(appeal ? { NOT: { decidedBy: actor } } : {}),
      OR: [{ organizationId: null }, { organizationId: { notIn: memberships.map(row => row.organizationId) } }] },
      select: reportSummary, take: 50, orderBy: { createdAt: 'asc' } });
  }

  private async caseLock(tx: Prisma.TransactionClient, id: string) {
    await tx.$queryRaw`SELECT pg_advisory_xact_lock(hashtextextended("targetType" || ':' || "targetId"::text, 831))::text
      FROM "CommunityReport" WHERE id=${id}::uuid`;
    const row = await tx.communityReport.findUnique({ where: { id } });
    if (!row) fail(404, 'REPORT_NOT_FOUND');
    return row;
  }

  private async independent(tx: Prisma.TransactionClient, actor: string, row: {
    reporterId: string; subjectId: string; decidedBy: string | null; organizationId: string | null;
  }, appeal: boolean) {
    await this.reviewer(tx, actor, appeal);
    if (actor === row.reporterId || actor === row.subjectId || (appeal && actor === row.decidedBy)) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
    if (row.organizationId && await tx.membership.findUnique({ where: {
      organizationId_userId: { organizationId: row.organizationId, userId: actor },
    } })) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
  }

  evidence(actor: string, id: string, appeal: boolean) {
    return this.write(async tx => {
      const row = await this.caseLock(tx, id);
      await this.independent(tx, actor, row, appeal);
      if (row.state !== (appeal ? 'appealed' : 'open')) fail(409, 'REPORT_TRANSITION_INVALID');
      if (row.snapshotPurgedAt || (!row.snapshotLegalHold && row.snapshotRetainUntil && row.snapshotRetainUntil <= new Date())) {
        fail(409, 'REPORT_EVIDENCE_UNAVAILABLE');
      }
      await tx.communityReportEvent.create({ data: { reportId: id, actorId: actor, action: 'evidenceViewed' } });
      return { ...reportSummaryView(row), snapshot: row.snapshot, snapshotHash: row.snapshotHash };
    });
  }

  reviewRetention(actor: string, id: string, action: 'hold' | 'release' | 'purge') {
    return this.write(async tx => {
      const row = await this.caseLock(tx, id);
      await this.independent(tx, actor, row, false);
      if (!row.snapshotRetainUntil || row.snapshotPurgedAt) fail(409, 'REPORT_RETENTION_UNAVAILABLE');
      const now = new Date();
      if (action === 'purge' && (row.snapshotLegalHold || row.snapshotRetainUntil > now ||
          !['upheld', 'overturned'].includes(row.state))) fail(409, 'REPORT_RETENTION_ACTIVE');
      return tx.communityReport.update({ where: { id }, data: {
        ...(action === 'purge' ? { snapshot: {}, snapshotPurgedAt: now } : { snapshotLegalHold: action === 'hold' }),
        events: { create: { actorId: actor, action: `retention-${action}` } },
      }, select: { id: true, snapshotLegalHold: true, snapshotPurgedAt: true, snapshotRetainUntil: true } });
    });
  }

  async retentionQueue(actor: string) {
    await this.reviewer(this.db, actor, false);
    const memberships = await this.db.membership.findMany({ where: { userId: actor }, select: { organizationId: true } });
    return this.db.communityReport.findMany({ where: {
      snapshotRetainUntil: { not: null }, snapshotPurgedAt: null, state: { in: ['upheld', 'overturned'] },
      reporterId: { not: actor }, subjectId: { not: actor },
      OR: [{ organizationId: null }, { organizationId: { notIn: memberships.map(row => row.organizationId) } }],
    }, select: { ...reportSummary, snapshotLegalHold: true, snapshotRetainUntil: true },
    orderBy: { snapshotRetainUntil: 'asc' }, take: 50 });
  }

  decision(actor: string, id: string, input: unknown) {
    const { action } = parse(z.strictObject({ action: z.enum(['hide', 'dismiss', 'uphold', 'overturn']) }), input);
    const appeal = action === 'uphold' || action === 'overturn';
    return this.write(async tx => {
      const row = await this.caseLock(tx, id);
      await this.independent(tx, actor, row, appeal);
      if (row.state !== (appeal ? 'appealed' : 'open')) fail(409, 'REPORT_TRANSITION_INVALID');
      const appliedRestriction = action === 'hide' || (action === 'uphold' && row.appliedRestriction);
      const state = { hide: 'actioned', dismiss: 'dismissed', uphold: 'upheld', overturn: 'overturned' } as const;
      await tx.communityReport.update({ where: { id }, data: {
        state: state[action], appliedRestriction, decidedBy: appeal ? undefined : actor,
        events: { create: { actorId: actor, action } },
      } });
      const active = await tx.communityReport.count({ where: { targetId: row.targetId, targetType: row.targetType, appliedRestriction: true } });
      if (row.targetType === 'post') {
        await tx.communityPost.updateMany({ where: { id: row.targetId }, data: { hiddenAt: active ? new Date() : null } });
      } else if (row.targetType === 'comment') {
        await tx.communityComment.updateMany({ where: { id: row.targetId }, data: { hiddenAt: active ? new Date() : null } });
      } else if (row.targetType === 'review') {
        await tx.quoteInteractionReview.updateMany({ where: { id: row.targetId }, data: { hiddenAt: active ? new Date() : null } });
      } else if (row.targetType === 'attachment') {
        await tx.communityAttachment.updateMany({ where: { id: row.targetId }, data: { hiddenAt: active ? new Date() : null } });
      } else {
        await tx.memberMessage.updateMany({ where: { id: row.targetId }, data: { hiddenAt: active ? new Date() : null } });
      }
      await notify(tx, row.reporterId, 'accountUpdate', `report:${id}:${action}`, 'inApp');
      if (action !== 'dismiss' || appeal) await notify(tx, row.subjectId, 'accountUpdate', `report:${id}:${action}`, 'inApp');
      return { id, state: state[action] };
    });
  }

  appeal(actor: string, id: string) {
    return this.write(async tx => {
      const row = await this.caseLock(tx, id);
      const eligible = row.state === 'dismissed' ? row.reporterId : row.state === 'actioned' ? row.subjectId : null;
      if (eligible !== actor) fail(404, 'REPORT_NOT_FOUND');
      return tx.communityReport.update({ where: { id }, data: { state: 'appealed',
        events: { create: { actorId: actor, action: 'appealed' } } }, select: reportSummary });
    });
  }
}

function reportSummaryView(row: { id: string; targetType: string; state: string; reason: string; createdAt: Date }) {
  const { id, targetType, state, reason, createdAt } = row;
  return { id, targetType, state, reason, createdAt };
}
