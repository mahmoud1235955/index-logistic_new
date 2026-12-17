const assert = require('node:assert/strict');
const { test } = require('node:test');
const { SavedDirectoryController } = require('../dist/directory/saved-directory.controller');

const owner = '00000000-0000-4000-8000-000000000001';
const company = '00000000-0000-4000-8000-000000000002';
const hidden = '00000000-0000-4000-8000-000000000003';

test('saved rows are rehydrated only from currently eligible data for the authenticated owner', async () => {
  const db = {
    savedDirectoryItem: { findMany: async args => {
      assert.deepEqual(args.where, { userId:owner, kind:{not:'follow'} });
      return [{kind:'company',recordId:company},{kind:'company',recordId:hidden}];
    }},
    company: { findMany: async args => {
      assert.equal(args.where.published,true);
      assert.equal(args.where.organization.OR[1].commercialProfile.is.role.not,'importer');
      return [{id:company,nameEn:'Public',nameAr:'عام'}];
    }},
    publicBusinessProfile: { findMany: async () => [] },
    product: {findMany: async () => []},
  };
  const controller = new SavedDirectoryController(db,{identify:async () => owner});
  assert.deepEqual(await controller.list('fixture'), {data:[{kind:'company',id:company,nameEn:'Public',nameAr:'عام'}]});
});

test('company follows use the same eligibility filter and never return ineligible references', async () => {
  const db = {
    savedDirectoryItem: {findMany: async () => [{kind:'follow',recordId:company},{kind:'follow',recordId:hidden}]},
    company:{findMany: async args => {
      assert.deepEqual(args.where.id.in,[company,hidden]);
      assert.equal(args.where.organization.OR[1].commercialProfile.is.role.not,'importer');
      return [{id:company,nameEn:'Public',nameAr:'عام'}];
    }},
    publicBusinessProfile: { findMany: async () => [] },
    product:{findMany: async () => []},
  };
  const controller = new SavedDirectoryController(db,{identify:async () => owner});
  assert.deepEqual(await controller.list('fixture','1'),{data:[{kind:'follow',id:company,nameEn:'Public',nameAr:'عام'}]});
});

test('saving an ineligible company fails before persistence and removal is scoped to the caller', async () => {
  const db = {
    $transaction: async fn => fn({$queryRaw:async () => [], company:{findFirst:async () => null}, publicBusinessProfile:{findFirst:async () => null}}),
    savedDirectoryItem:{deleteMany:async args => {
      assert.deepEqual(args.where,{userId:owner,kind:'company',recordId:hidden});
      return {count:0};
    }},
  };
  const controller = new SavedDirectoryController(db,{identify:async () => owner});
  await assert.rejects(controller.save('fixture','company',hidden),
    error => error.getResponse().errorCode === 'SAVED_RECORD_UNAVAILABLE');
  assert.deepEqual(await controller.remove('fixture','company',hidden),{saved:false});
});
