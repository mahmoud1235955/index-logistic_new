const assert = require('node:assert/strict');
const { test } = require('node:test');
const { CommunityService } = require('../dist/community/community.service');
const { notify } = require('../dist/notifications/notification-events');
const { chatAccess } = require('../dist/community/commercial-chat');

test('public comments redact identity and exclude either blocked direction', async () => {
  const user = 'viewer';
  const db = {
    communityPost: { findFirst: async () => ({ id: 'post' }) },
    memberBlock: { findMany: async () => [{actorId:user,targetId:'blocked'},{actorId:'other',targetId:user}] },
    communityComment: { findMany: async args => {
      assert.deepEqual(args.where.author.id.notIn,['blocked','other']);
      assert.deepEqual(args.where.OR[1].parent.author.id.notIn,['blocked','other']);
      return [{id:'comment',authorId:'public-person',body:'Test'}];
    } },
  };
  const service = new CommunityService(db,{});
  assert.deepEqual(await service.comments('post',user),{data:[{id:'comment',body:'Test',mine:false}],nextCursor:null});
  assert.throws(() => service.addComment(user,'post',{body:'Contact: hello@example.test'}),
    error => error.getResponse().errorCode === 'PUBLIC_COMMENT_CONTACT_DETAILS');
});

test('legacy chat requires a commercial scope when either participant is an importer', async () => {
  const checked = [];
  const tx = { membership: { findFirst: async ({ where }) => {
    checked.push(where.userId.in);
    return where.userId.in.includes('importer') ? { userId: 'importer' } : null;
  } } };
  const link = { firstId: 'importer', secondId: 'supplier' };
  const denied = error => error.getResponse().errorCode === 'COMMERCIAL_CONTACT_REQUIRED';
  await assert.rejects(chatAccess(tx, link, 'importer'), denied);
  await assert.rejects(chatAccess(tx, link, 'supplier'), denied);
  assert.deepEqual(checked, [['importer', 'supplier'], ['supplier', 'importer']]);
});

test('contact updates create generic in-app notices without external delivery', async () => {
  const inserted = [];
  const tx = {
    userNotification: { createManyAndReturn: async (args) => {
      inserted.push(args);
      return [{ id: 'notice' }];
    } },
    notificationPreference: { findUnique: async () => assert.fail('External preference lookup') },
    notificationDelivery: { createMany: async () => assert.fail('External delivery') },
  };
  await notify(tx, 'recipient', 'accountUpdate', 'contact:fixture:1:request', 'inApp');
  assert.deepEqual(inserted, [{ data: { userId: 'recipient', kind: 'accountUpdate', eventKey: 'contact:fixture:1:request' },
    select: { id: true }, skipDuplicates: true }]);
});

const id = '00000000-0000-4000-8000-000000000001';
const date = new Date('2026-01-01Z');

test('job work-mode filtering scopes the feed and cursor without exposing importer posts', async () => {
  const seen = [];
  const service = new CommunityService({ communityPost: {
    findFirst: async args => { seen.push(args.where.AND[0]); return { id, createdAt: date }; },
    findMany: async args => { seen.push(args.where.AND[0]); return []; },
  } }, {});
  await service.posts({ kind: 'job', workMode: 'remote', after: id });
  for (const filter of seen) {
    assert.equal(filter.kind, 'job');
    assert.equal(filter.workMode, 'remote');
    const profile = filter.organization.OR[1].commercialProfile.is;
    assert.equal(profile.role.not, 'importer');
    assert.deepEqual(profile.OR, [{ secondaryRole: null }, { secondaryRole: { not: 'importer' } }]);
  }
  await assert.rejects(service.posts({ kind: 'purchase', workMode: 'remote' }));
});

test('community feed uses scoped chronological pagination and redacts protected importers', async () => {
  const seen = [];
  const service = new CommunityService({ communityPost: {
    findFirst: async args => { seen.push(args); return { id, createdAt: date }; },
    findMany: async args => {
      seen.push(args);
      return [{ id, kind: 'purchase', countryCode: 'EG', sectorId: 'SEC-01',
        title: 'Private fixture', description: 'Private fixture',
        organization: { commercialProfile: { role: 'supplier', secondaryRole: 'importer' } } }];
    },
  } }, {});
  const page = await service.posts({ country: 'EG', after: id });
  assert.equal(seen[0].where.AND[0].countryCode, 'EG');
  assert.deepEqual(seen[1].orderBy, [{createdAt:'desc'}, {id:'desc'}]);
  assert.deepEqual(seen[1].where.AND[1].OR, [{createdAt:{lt:date}}, {createdAt:date,id:{lt:id}}]);
  assert.deepEqual(page, { data:[{ id, kind:'purchase', countryCode:'EG', sectorId:'SEC-01',
    protectedImporter:true, matchedBy:['country'] }], nextCursor:null });
});

test('missing cursor stops paging and product filters exclude either importer role', async () => {
  let query;
  const service = new CommunityService({ communityPost: {
    findFirst: async () => null,
    findMany: async args => { query = args; return []; },
  } }, {});
  assert.deepEqual(await service.posts({ after:id }), {data:[],nextCursor:null});
  assert.equal(query, undefined);
  await service.posts({ product:'corn' });
  const org = query.where.AND[0].organization;
  assert.equal(org.OR[1].commercialProfile.is.role.not, 'importer');
  assert.deepEqual(org.OR[1].commercialProfile.is.OR,
    [{secondaryRole:null}, {secondaryRole:{not:'importer'}}]);
});
