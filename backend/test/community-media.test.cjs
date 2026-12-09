const { test } = require('node:test');
const assert = require('node:assert/strict');
const { randomBytes, randomUUID } = require('node:crypto');
const sharp = require('sharp');
const { strToU8, zipSync } = require('fflate');
const { validateAttachment, prepareAttachment, attachmentToken, verifyAttachmentToken, uploadLimit } =
  require('../dist/community/attachment-validation');
const { CommunityService } = require('../dist/community/community.service');

const docx = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
const xlsx = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const pdf = Buffer.from('%PDF-1.7\n1 0 obj\n<< /Type /Catalog >>\nendobj\n%%EOF\n');
const status = code => error => error.getStatus() === code;

test('attachment image validation re-encodes JPEG, PNG and WebP without metadata', async () => {
  for (const [format, mime] of [['jpeg', 'image/jpeg'], ['png', 'image/png'], ['webp', 'image/webp']]) {
    const image = await sharp({ create: { width: 10, height: 20, channels: 3, background: '#aaaaaa' } })
      .toFormat(format).withMetadata({ density: 350 }).toBuffer();
    const result = await validateAttachment(image, mime, true);
    const properties = await sharp(result).metadata();
    assert.equal(properties.format, format);
    assert.equal(properties.pages ?? 1, 1);
    assert.equal(properties.exif, undefined);
    assert.equal(properties.icc, undefined);
    assert.equal(properties.width, 10);
    assert.equal(properties.height, 20);
  }
});

test('attachments reject oversized, unsupported, disguised, public document and active PDF content', async () => {
  await assert.rejects(validateAttachment(Buffer.alloc(5 * 1024 * 1024 + 1), 'image/jpeg', true), status(413));
  await assert.rejects(validateAttachment(Buffer.alloc(uploadLimit + 1), 'application/pdf', false), status(413));
  await assert.rejects(validateAttachment(pdf, 'image/jpeg', true), status(400));
  await assert.rejects(validateAttachment(pdf, 'application/pdf', true), status(400));
  await assert.rejects(validateAttachment(Buffer.from('MZ'), 'application/octet-stream', false), status(400));
  await assert.rejects(validateAttachment(Buffer.from('%PDF-1.7\n/Java#53cript\n%%EOF'), 'application/pdf', false), status(400));
  assert.equal(await validateAttachment(pdf, 'application/pdf', false), pdf);
});

function officeFile(main, prefix, extras = {}) {
  return Buffer.from(zipSync({
    '[Content_Types].xml': strToU8(`<Types><Override PartName="/${main}" ContentType="application/vnd.openxmlformats-officedocument.${prefix}.main+xml"/></Types>`),
    [main]: strToU8('<document/>'),
    ...Object.fromEntries(Object.entries(extras).map(([name, xml]) => [name, strToU8(xml)])),
  }));
}

test('attachment documents require matching OOXML content and block macros, external links and formulas', async () => {
  const word = officeFile('word/document.xml', 'wordprocessingml.document');
  const excel = officeFile('xl/workbook.xml', 'spreadsheetml.sheet');
  assert.equal(await validateAttachment(word, docx, false), word);
  assert.equal(await validateAttachment(excel, xlsx, false), excel);
  await assert.rejects(validateAttachment(word, xlsx, false), status(400));
  await assert.rejects(validateAttachment(officeFile('word/document.xml', 'wordprocessingml.document',
    { 'word/vbaProject.bin': 'demo' }), docx, false), status(400));
  await assert.rejects(validateAttachment(officeFile('word/document.xml', 'wordprocessingml.document',
    { 'word/_rels/document.xml.rels': '<Relationship TargetMode="External"/>' }), docx, false), status(400));
  await assert.rejects(validateAttachment(officeFile('xl/workbook.xml', 'spreadsheetml.sheet',
    { 'xl/worksheets/sheet1.xml': '<cell><f>1+1</f></cell>' }), xlsx, false), status(400));
  await assert.rejects(validateAttachment(Buffer.from(zipSync({ 'notes.xml': strToU8('<data/>') })), docx, false), status(400));
});

test('missing isolated scanner fails closed', async () => {
  const previous = process.env.M6_CLAMAV_HOST;
  delete process.env.M6_CLAMAV_HOST;
  try {
    await assert.rejects(prepareAttachment(pdf, 'application/pdf', false), status(503));
  } finally {
    if (previous !== undefined) process.env.M6_CLAMAV_HOST = previous;
  }
});

test('attachment URLs are short lived and bound to exact attachment and viewer', () => {
  const previous = process.env.M6_KEY;
  process.env.M6_KEY = randomBytes(32).toString('base64');
  try {
    const id = randomUUID(), user = randomUUID();
    const until = Date.now() + 90_000;
    const ticket = attachmentToken(id, user, until);
    assert.doesNotThrow(() => verifyAttachmentToken(id, user, until, ticket));
    assert.throws(() => verifyAttachmentToken(id, undefined, until, ticket), status(404));
    assert.throws(() => verifyAttachmentToken(randomUUID(), user, until, ticket), status(404));
    assert.throws(() => verifyAttachmentToken(id, user, Date.now() - 1, ticket), status(404));
    assert.throws(() => verifyAttachmentToken(id, user, Date.now() + 300_000, ticket), status(404));
  } finally {
    if (previous === undefined) delete process.env.M6_KEY;
    else process.env.M6_KEY = previous;
  }
});

test('quote reviews require recorded buyer membership and expose only separate interaction ratings', async () => {
  const actor = randomUUID(), id = randomUUID(), provider = randomUUID(), requestId = randomUUID();
  const data = { requestId, version: 1, responsiveness: 5, communication: 4, professionalism: 3 };
  let eligible = true, inserted = false, isProvider = false;
  const tx = {
    $queryRaw: async () => [],
    communityConsent: { findFirst: async () => ({ version: 'm3-local-v1', posting: true }) },
    memberBlock: { findMany: async () => [] },
    membership: { count: async () => Number(isProvider) },
    company: { findFirst: async () => ({ organizationId: provider }), count: async () => 1 },
    freightQuotation: { findFirst: async ({ where }) => {
      assert.equal(where.request.owner.memberships.some.userId, actor);
      assert.equal(where.providerId, provider);
      assert.equal(where.requestId, requestId);
      assert.equal(where.version, 1);
      return eligible ? { request: { ownerId: randomUUID() } } : null;
    } },
    quoteInteractionReview: {
      createMany: async ({ data: review, skipDuplicates }) => {
        assert.equal(skipDuplicates, true);
        assert.equal(review.reviewerId, actor);
        if (inserted) return { count: 0 };
        inserted = true;
        return { count: 1 };
      },
      findMany: async ({ select }) => {
        for (const field of ['reviewerId', 'buyerId', 'requestId', 'providerId', 'createdAt']) assert.equal(select[field], undefined);
        return [];
      },
    },
  };
  const service = new CommunityService({ $transaction: action => action(tx) }, {});
  assert.ok((await service.addQuoteReview(actor, id, data)).id);
  await assert.rejects(service.addQuoteReview(actor, id, data), status(409));
  eligible = false;
  await assert.rejects(service.addQuoteReview(actor, id, data), status(404));
  isProvider = true;
  await assert.rejects(service.addQuoteReview(actor, id, data), status(403));
  assert.deepEqual(await service.quoteReviews(undefined, id), {
    data: [], nextCursor: null, serviceExperience: 'unavailable',
  });
});

test('accepted legacy conversation attachment reads fail closed when either participant is an importer', async () => {
  const actor = randomUUID(), peer = randomUUID(), contact = randomUUID();
  const row = { id: contact, firstId: actor, secondId: peer, state: 'accepted', epoch: 1 };
  const tx = {
    $queryRaw: async () => [],
    memberContact: { findFirst: async () => row, findUniqueOrThrow: async () => row },
    memberBlock: { findFirst: async () => null },
    communityConsent: { findFirst: async () => ({}) },
    membership: { findFirst: async ({ where }) => {
      assert.deepEqual(new Set(where.userId.in), new Set([actor, peer]));
      assert.deepEqual(where.organization.commercialProfile.OR, [{ role: 'importer' }, { secondaryRole: 'importer' }]);
      return { userId: peer };
    } },
  };
  const service = new CommunityService({ $transaction: action => action(tx) }, {});
  await assert.rejects(service.listAttachments(actor, 'contacts', contact), status(403));
  await assert.rejects(service.listAttachments(peer, 'contacts', contact), status(403));
  await assert.rejects(service.listAttachments(undefined, 'contacts', contact), status(404));
});
