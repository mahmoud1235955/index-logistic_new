const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { test } = require('node:test');
const { CommunityService } = require('../dist/community/community.service');
const { containsContactDetails } = require('../dist/community/commercial-chat');
const { Database } = require('../dist/database');
const { DirectoryAccess } = require('../dist/directory/manage-directory.controller');
const { PublicDirectoryController } = require('../dist/directory/public-directory.controller');
const { SearchService } = require('../dist/search/search.module');
const { DisclosureController } = require('../dist/community/disclosure.controller');

test('common contact details are screened in both numeral systems', () => {
  for (const message of ['Call ٠١٠ ١٢٣ ٤٥٦٧', '۰۱۰۱۲۳۴۵۶۷', '+1 (202) 555-0199',
    'name＠example.test', 'https://example.test', 'example . com']) {
    assert.equal(containsContactDetails(message), true);
  }
  assert.equal(containsContactDetails('We can ship 25 pallets in 3 days.'), false);
});

test('commercial replies are counted once per organization pair, with privacy and entitlement enforced', async () => {
  const databaseUrl = process.env.DATABASE_URL;
  assert.match(new URL(databaseUrl).pathname, /^\/index_m7_test(?:_[a-z0-9]+)?$/,
    'Use a dedicated M7 test database');
  const db = new Database({ databaseUrl });
  const community = new CommunityService(db, new DirectoryAccess(db));
  const search = new SearchService(db);
  const directory = new PublicDirectoryController(db, search);
  const label = randomUUID();
  const protectedName = `Synthetic Private Importer ${label.slice(0, 8)}`;
  const isError = code => error => error.getResponse().errorCode === code;
  const send = (actor, contact, text) => community.send(actor.id, contact.id, { text, clientMessageId: randomUUID() });
  const messages = (actor, contact) => community.messages(actor.id, contact.id);

  async function member(name, organization, role) {
    const user = await db.user.create({ data: { email: `${randomUUID()}@example.test`, name,
      passwordHash: 'synthetic', emailVerifiedAt: new Date(),
      memberships: { create: { organizationId: organization.id, role: 'owner' } } } });
    if (role) await db.commercialProfile.create({ data: { organizationId: organization.id, role, approvedAt: new Date() } });
    await community.setConsent(user.id, { version: 'm3-local-v1', posting: true, contact: true });
    return user;
  }

  try {
    const supplierOrg = await db.organization.create({ data: { name: 'Synthetic supplier' } });
    const importerOrg = await db.organization.create({ data: { name: protectedName } });
    const supplier = await member('Synthetic supplier', supplierOrg, 'supplier');
    const secondSupplier = await member('Synthetic alternate supplier', supplierOrg);
    await db.notificationPreference.create({ data: { userId: supplier.id, email: true } });
    await db.notificationPreference.create({ data: { userId: secondSupplier.id, email: true } });
    const importer = await member(protectedName, importerOrg, 'supplier');
    await db.commercialProfile.update({ where: { organizationId: importerOrg.id }, data: { secondaryRole: 'importer' } });
    const secondImporter = await member('Synthetic alternate member', importerOrg);
    const outsider = await db.user.create({ data: { email: `${label}@example.test`, name: 'Synthetic outsider', passwordHash: 'synthetic', directoryReviewer: true } });
    await db.user.update({ where: { id: importer.id }, data: { directoryReviewer: true } });
    const disclosure = new DisclosureController(db, { identify: async actor => actor,
      identifyStaff: async (userId, required) => { assert.equal(required, true); return { userId }; } });
    const country = await db.country.upsert({ where: { code: 'XZ' }, update: {}, create: {
      code: 'XZ', nameAr: 'بلد اختباري', nameEn: 'Synthetic country', published: true,
    } });
    const privateCompany = await db.company.create({ data: { organizationId: importerOrg.id, countryCode: country.code,
      nameAr: protectedName, nameEn: protectedName, normalizedName: protectedName.toLowerCase(), activityAr: protectedName,
      activityEn: protectedName, source: 'Synthetic', sourceReference: 'Synthetic', published: true,
      contactEmail: 'synthetic-no-consent@example.test', contactPhone: '+12025550199',
      reviewStatus: 'reviewed', reviewedAt: new Date(), reviewedBy: importer.id, publicReviewReference: 'Synthetic review' } });
    const request = await disclosure.submit(importer.id, importerOrg.id, { companyId: privateCompany.id,
      fields: ['companyName', 'contactPhone'], consent: true, expiresAt: new Date(Date.now() + 60_000).toISOString() });
    await assert.rejects(disclosure.decide(importer.id, request.id, { approve: true, reference: 'synthetic-self' }),
      isError('INDEPENDENT_REVIEW_REQUIRED'));
    assert.equal((await disclosure.decide(outsider.id, request.id, { approve: true, reference: 'synthetic-approval' })).state, 'approved');
    assert.equal((await search.find({ type: 'company', q: protectedName })).data.some(row => row.id === privateCompany.id), false);
    assert.equal((await directory.companies({ q: protectedName })).data.some(row => row.id === privateCompany.id), false);
    assert.equal((await directory.companies({ country: 'XZ' })).data.some(row => row.id === privateCompany.id), false);
    await assert.rejects(directory.company(privateCompany.id), isError('COMPANY_NOT_FOUND'));

    const purchase = await community.create(importer.id, { organizationId: importerOrg.id, kind: 'purchase',
      title: protectedName, description: 'synthetic-private@example.test', product: label, countryCode: 'XZ',
      tradeDirection: 'import', quantity: '1', unit: 'pallet', expiresAt: new Date(Date.now() + 60_000).toISOString() });
    const imports = await community.posts({ kind: 'purchase', country: 'XZ', tradeDirection: 'import' });
    const discovered = imports.data.find(row => row.id === purchase.id);
    assert.equal(discovered.protectedImporter, true);
    assert.equal(discovered.title, undefined);
    assert.equal(discovered.description, undefined);
    assert.equal(discovered.product, undefined);
    const exports = await community.posts({ kind: 'purchase', country: 'XZ', tradeDirection: 'export' });
    assert.ok(!exports.data.some(row => row.id === purchase.id));

    async function open(author, sender = supplier) {
      const post = await community.create(author.id, { organizationId: importerOrg.id, kind: 'question',
        title: protectedName, description: 'synthetic-private@example.test', product: label, countryCode: 'XZ' });
      const view = (await community.posts({ country: 'XZ', post: post.id })).data.find(row => row.id === post.id);
      assert.equal(view.protectedImporter, true);
      assert.equal(view.title, undefined);
      assert.equal(view.description, undefined);
      assert.equal((await community.posts({ product: label })).data.length, 0);
      const contact = await community.request(sender.id, post.id);
      await community.respond(author.id, contact.id, { accept: true });
      return { contact, post };
    }

    const [firstId, secondId] = [supplier.id, importer.id].sort();
    const legacy = await db.memberContact.create({ data: { firstId, secondId, requesterId: supplier.id, state: 'accepted' } });
    await db.memberMessage.create({ data: { contactId: legacy.id, senderId: importer.id, text: 'Old protected history' } });
    await assert.rejects(messages(supplier, legacy), isError('COMMERCIAL_CONTACT_REQUIRED'));
    const { contact, post: importerPost } = await open(importer);
    const alternate = (await open(secondImporter, secondSupplier)).contact;
    const otherOrg = await db.organization.create({ data: { name: 'Independent synthetic supplier', commercialProfile: { create: {
      role: 'supplier', approvedAt: new Date(),
    } }, memberships: { create: { userId: supplier.id } } } });
    await assert.rejects(community.request(supplier.id, importerPost.id), isError('SUPPLIER_ORGANIZATION_REQUIRED'));
    const other = await community.request(supplier.id, importerPost.id, otherOrg.id);
    assert.notEqual(other.id, contact.id);
    await community.respond(importer.id, other.id, { accept: true });
    assert.equal((await community.contacts(supplier.id)).find(row => row.id === contact.id).name, undefined);
    await assert.rejects(messages(outsider, contact), isError('CONTACT_UNAVAILABLE'));
    await assert.rejects(send(supplier, contact, 'Call ٠١٠١٢٣٤٥٦٧'), isError('FREE_CHAT_CONTACT_DETAILS'));
    await send(supplier, contact, 'Supplier introduction');
    await send(importer, contact, 'First importer reply');
    assert.deepEqual((await messages(supplier, contact)).data.map(row => row.text), ['Supplier introduction', 'First importer reply']);
    const retry = { text: 'Second importer reply', clientMessageId: randomUUID() };
    const duplicate = await Promise.all([community.send(importer.id, contact.id, retry), community.send(importer.id, contact.id, retry)]);
    assert.equal(duplicate[0].id, duplicate[1].id);
    const second = await messages(supplier, contact);
    assert.equal(second.paywall.importerProfile, undefined);
    assert.equal(second.paywall.freeRepliesRemaining, 0);
    assert.equal(second.data.at(-1).text, retry.text);
    const [, , during] = await Promise.all([send(secondImporter, alternate, 'Private third candidate'),
      send(importer, contact, 'Private fourth candidate'), Promise.all([messages(supplier, contact), messages(secondSupplier, alternate)])]);
    assert.doesNotMatch(JSON.stringify(during), /Private (?:third|fourth)/);
    const pair = await db.commercialConversationPair.findFirstOrThrow({ where: { supplierOrganizationId: supplierOrg.id } });
    assert.equal(pair.importerReplies, 4);
    for (const [sender, thread] of [[supplier, contact], [secondSupplier, alternate]]) {
      const locked = await messages(sender, thread);
      assert.equal(locked.paywall.locked, true);
      assert.deepEqual(locked.data, []);
      await assert.rejects(send(sender, thread, 'Cannot send'), isError('SUBSCRIPTION_REQUIRED'));
    }
    assert.ok((await messages(importer, contact)).data.some(row => row.text === 'Private fourth candidate'));
    const allNotices = await db.userNotification.findMany({ where: { userId: { in: [supplier.id, secondSupplier.id] } }, include: { deliveries: true } });
    const notices = allNotices.filter(row => row.kind !== 'accountUpdate');
    const contactNotices = allNotices.filter(row => row.kind === 'accountUpdate');
    assert.ok(contactNotices.length > 0);
    assert.ok(contactNotices.every(row => row.deliveries.length === 0));
    assert.deepEqual(notices.map(row => row.kind).sort(), ['conversationLocked', 'importerReply', 'secondFreeReply']);
    assert.ok(notices.every(row => row.deliveries.length === 1 && row.deliveries[0].state === 'pending'));
    assert.doesNotMatch(JSON.stringify(notices), /Private (?:third|fourth)|Synthetic Private Importer/);

    const plan = await db.subscriptionPlan.findUniqueOrThrow({ where: { id: 'supplier-monthly' } });
    assert.equal(plan.monthlyMinor, 1000);
    assert.equal(plan.currency, 'USD');
    const entitlement = await db.subscriptionEntitlement.create({ data: { organizationId: supplierOrg.id,
      planId: plan.id, monthlyMinor: plan.monthlyMinor, currency: plan.currency, state: 'active',
      startsAt: new Date(Date.now() - 1000), expiresAt: new Date(Date.now() + 60_000) } });
    for (const [sender, thread] of [[supplier, contact], [secondSupplier, alternate]]) {
      const access = await messages(sender, thread);
      assert.equal(access.paywall.entitled, true);
      assert.equal(access.paywall.importerProfile.nameEn, protectedName);
      assert.equal(access.paywall.importerProfile.contactPhone, '+12025550199');
      assert.equal(access.paywall.importerProfile.contactEmail, undefined);
      assert.ok(access.data.some(row => row.text.startsWith('Private')));
    }
    assert.equal((await messages(supplier, other)).paywall.entitled, false);
    await disclosure.revoke(importer.id, importerOrg.id);
    const history = (await disclosure.history(importer.id, importerOrg.id)).audit;
    assert.equal(history.length, 3);
    assert.equal(history.find(event => event.action === 'approved').reference, 'synthetic-approval');
    assert.equal((await messages(supplier, contact)).paywall.importerProfile, undefined);
    await db.subscriptionEntitlement.update({ where: { id: entitlement.id }, data: {
      startsAt: new Date(Date.now() - 60_000), expiresAt: new Date(Date.now() - 1),
    } });
    assert.deepEqual((await messages(supplier, contact)).data, []);

    const thirdImporter = await member('Synthetic third member', importerOrg);
    const reopened = (await open(thirdImporter, secondSupplier)).contact;
    assert.deepEqual((await messages(secondSupplier, reopened)).data, []);
    await community.block(supplier.id, contact.id);
    await assert.rejects(messages(importer, contact), isError('CONTACT_UNAVAILABLE'));
    const oldReply = await db.memberMessage.findFirstOrThrow({ where: { contactId: contact.id, senderId: importer.id } });
    assert.equal((await community.report(supplier.id, { targetType: 'message', targetId: oldReply.id, reason: 'privacy' })).state, 'open');

    const targetedOrg = await db.organization.create({ data: { name: 'Synthetic targeted supplier' } });
    const recipient = await member('Synthetic targeted representative', targetedOrg, 'supplier');
    const product = await db.product.create({ data: { slug: 'synthetic-targeted-' + label,
      nameEn: 'Synthetic corn', nameAr: 'ذرة اصطناعية', source: 'Synthetic', sourceReference: 'Synthetic', published: true } });
    const targetedCompany = await db.company.create({ data: {
      organizationId: targetedOrg.id, countryCode: country.code, nameEn: 'Synthetic targeted supplier',
      nameAr: 'مورد اصطناعي', normalizedName: 'synthetic targeted ' + label, activityEn: 'Supply', activityAr: 'توريد',
      source: 'Synthetic', sourceReference: 'Internal fixture', published: true,
      reviewStatus: 'reviewed', reviewedAt: new Date(), reviewedBy: outsider.id, publicReviewReference: 'Synthetic review',
      products: { connect: { id: product.id } },
    } });
    await assert.rejects(community.requestCompany(importer.id, privateCompany.id, importerOrg.id), isError('CONTACT_UNAVAILABLE'));
    await assert.rejects(community.requestCompany(importer.id, targetedCompany.id), isError('IMPORTER_ORGANIZATION_REQUIRED'));
    await assert.rejects(community.requestCompany(importer.id, targetedCompany.id, targetedOrg.id), isError('IMPORTER_ORGANIZATION_REQUIRED'));
    await community.setConsent(recipient.id, { version: 'm3-local-v1', posting: true, contact: false });
    await assert.rejects(community.requestCompany(importer.id, targetedCompany.id, importerOrg.id), isError('CONTACT_UNAVAILABLE'));
    await community.setConsent(recipient.id, { version: 'm3-local-v1', posting: true, contact: true });
    const targeted = await community.requestCompany(importer.id, targetedCompany.id, importerOrg.id);
    assert.equal(targeted.state, 'pending');
    const order = { companyId: targetedCompany.id, productId: product.id, quantity: '2.5', unit: 'tonnes',
      specifications: 'Grade A', expiresAt: new Date(Date.now() + 60_000).toISOString(), clientMessageId: randomUUID() };
    await assert.rejects(community.sendPurchaseRequest(importer.id, targeted.id, order), isError('CONTACT_NOT_ACCEPTED'));
    await community.respond(recipient.id, targeted.id, { accept: true });
    assert.equal((await community.requestCompany(importer.id, targetedCompany.id, importerOrg.id)).state, 'accepted');
    await assert.rejects(community.sendPurchaseRequest(recipient.id, targeted.id, order), isError('IMPORTER_ORGANIZATION_REQUIRED'));
    await assert.rejects(community.sendPurchaseRequest(importer.id, targeted.id, { ...order, companyId: privateCompany.id }), isError('PURCHASE_PRODUCT_UNAVAILABLE'));
    await assert.rejects(community.sendPurchaseRequest(importer.id, targeted.id, { ...order, specifications: 'Call 2025550199' }), isError('PURCHASE_CONTACT_DETAILS'));
    const targetedMessage = await community.sendPurchaseRequest(importer.id, targeted.id, order);
    assert.equal((await community.sendPurchaseRequest(importer.id, targeted.id, order)).id, targetedMessage.id);
    assert.match((await messages(recipient, targeted)).data[0].text, /Grade A/);
    await Promise.all([send(importer, targeted, 'Synthetic second reply'), send(importer, targeted, 'Synthetic third reply')]);
    assert.deepEqual((await messages(recipient, targeted)).data, []);
    await community.block(recipient.id, targeted.id);
    await assert.rejects(community.requestCompany(importer.id, targetedCompany.id, importerOrg.id), isError('CONTACT_UNAVAILABLE'));
  } finally {
    await db.$disconnect();
  }
});
