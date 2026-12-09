const assert = require('node:assert/strict');
const { createHash, randomUUID } = require('node:crypto');
const { readFileSync } = require('node:fs');
const { TOTP, Secret } = require('otpauth');
const { Client } = require('pg');
const password = JSON.parse(readFileSync('/run/secrets/fixture_password','utf8'));
const base = 'http://127.0.0.1:3000/api/v1/';
const fixture = key => {
  const h = createHash('sha256').update('index-functional-v1:'+key).digest('hex');
  return `${h.slice(0,8)}-${h.slice(8,12)}-4${h.slice(13,16)}-a${h.slice(17,20)}-${h.slice(20,32)}`;
};
const auth = {};
async function call(path, status, method='GET', actor, body) {
  const headers = actor ? { Authorization: 'Bearer '+auth[actor] } : {};
  const form = body instanceof FormData;
  if (body && !form) headers['Content-Type'] = 'application/json';
  const res = await fetch(base+path, {method, headers, body: form ? body : body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(10000)});
  const result = res.status === 204 ? {} : await res.json();
  assert.equal(res.status,status,`${method} ${path}, request ${res.headers.get('x-request-id')}: ${result.errorCode ?? ''}`);
  return result;
}
async function db(run) {
  const connectionString = readFileSync('/run/secrets/disposable_owner','utf8').trim();
  const url = new URL(connectionString);
  assert.equal(url.hostname,'db');
  assert.equal(url.pathname,'/index_logistics_functional_test');
  const client = new Client({connectionString});
  await client.connect();
  try { return await run(client); } finally { await client.end(); }
}
async function login(actor) {
  auth[actor]=(await call('auth/login',200,'POST',null,{email:actor+'@functional.example.test',password:password[actor]})).accessToken;
}
async function mfa(actor) {
  const enrollment=await call('auth/staff-mfa/enroll',200,'POST',actor,{password:password[actor]});
  await call('auth/staff-mfa/confirm',204,'POST',actor,{code:new TOTP({secret:Secret.fromBase32(enrollment.secret)}).generate()});
}
async function saves() {
  const eligible=fixture('supplier-company'), hidden=fixture('importer-company');
  for(const kind of ['company','follow']) {
    const path='me/directory-saves/'+kind+'/'+eligible;
    assert.equal((await call(path,200,'PUT','importer')).saved,true);
    await call(path,200,'PUT','importer');
    await call('me/directory-saves/'+kind+'/'+hidden,404,'PUT','importer');
  }
  const list='me/directory-saves?includeFollows=1';
  assert.equal((await call(list,200,'GET','importer')).data.filter(r=>r.id===eligible).length,2);
  assert.equal((await call(list,200,'GET','supplier')).data.filter(r=>r.id===eligible).length,0);
  await call('me/directory-saves/follow/'+eligible,200,'DELETE','importer');
}
async function community() {
  const p=await call('community/posts',201,'POST','supplier',{
    organizationId:fixture('supplier-org'),kind:'question',title:'Synthetic acceptance question',
    description:'Synthetic posting acceptance'});
  const path='community/posts/'+p.id+'/comments';
  const comment=await call(path,201,'POST','subscriber',{body:'Synthetic comment'});
  await call(path,201,'POST','supplier',{body:'Synthetic reply',parentId:comment.id});
  const replies=await call(path+'?parent='+comment.id,200);
  assert.equal(replies.data.length,1);
  const form=new FormData();
  // Generate a structurally valid, small image for the no-scanner test.
  const image=await require('sharp')({create:{width:2,height:2,channels:3,background:'#abcdef'}}).png().toBuffer();
  form.set('file',new Blob([image],{type:'image/png'}),'synthetic.png');
  await call('community/posts/'+p.id+'/attachments',401,'POST',null,form);
  await call('community/posts/'+p.id+'/attachments',503,'POST','supplier',form);
  assert.equal((await call('community/posts/'+p.id+'/attachments',200)).data.length,0);
  const report=await call('community/reports',201,'POST','supplier',{targetType:'comment',targetId:comment.id,reason:'other'});
  await call('community/review/'+report.id+'/decision',403,'POST','supplier',{action:'hide'});
  await call('community/review/'+report.id+'/decision',200,'POST','reviewer',{action:'hide'});
  const rows=await call(path,200);
  assert.equal(rows.data.some(r=>r.id===comment.id),false);
}
async function leopard() {
  const id=fixture('qc07-leopard-freight-draft'), org=fixture('importer-org');
  const request=`organizations/${org}/freight/${id}`, path=request+'/leopard';
  const before=await call(request,200,'GET','importer');
  assert.equal(before.status,'draft');
  await call(request+'/submit',400,'POST','importer',{revision:before.revision});
  await call(request+'/submit',200,'POST','importer',{revision:before.revision,leopardConsent:'leopard-review-v2'});
  const opened=await call(path,200,'GET','importer');
  const reference=opened.reference;
  await call(path,404,'GET','supplier');
  const publish='leopard/admin/customer/'+id+'/publish';
  const shipment={kind:'shipment',eventKey:randomUUID(),payload:{rfqRef:reference,shipmentRef:'SHIP-SYNTHETIC-1',
    trackingRef:'TRACK-TEST-1',mode:'sea',status:'inTransit',milestones:[{status:'booked',at:new Date().toISOString()}]}};
  assert.deepEqual(await call(publish,201,'POST','reviewer',shipment),await call(publish,201,'POST','reviewer',shipment));
  await call(publish,409,'POST','reviewer',{...shipment,payload:{...shipment.payload,status:'delivered'}});
  await call(publish,201,'POST','reviewer',{kind:'quotation',eventKey:randomUUID(),payload:{rfqRef:reference,
    quotationRef:'QUOTE-TEST-1',amount:'125.00',currency:'USD',terms:'Synthetic terms',
    validUntil:new Date(Date.now()+86400000).toISOString(),status:'offered'}});
  const ticket={eventKey:randomUUID(),subject:'Synthetic ticket',message:'Please update carton details'};
  assert.deepEqual(await call(path+'/support',201,'POST','importer',ticket),
    await call(path+'/support',201,'POST','importer',ticket));
  await call(publish,201,'POST','reviewer',{kind:'supportReply',eventKey:randomUUID(),payload:{
    ticketRef:ticket.eventKey,message:'Synthetic response',status:'resolved'}});
  const details=await call(path,200,'GET','importer');
  assert.equal(details.shipment.trackingRef,'TRACK-TEST-1');
  assert.equal(details.quotation.amount,'125.00');
  assert.ok(details.support.some(r=>r.payload.status==='resolved'));
  await call(path+'/documents/'+randomUUID(),404,'GET','importer');
  const form=new FormData();
  form.set('file',new Blob(['%PDF-1.7\n1 0 obj\n<< /Type /Catalog >>\nendobj\n%%EOF'],{type:'application/pdf'}),'synthetic.pdf');
  await call('leopard/admin/customer/'+id+'/documents/shipping',503,'POST','reviewer',form);
  await db(client=>client.query('INSERT INTO "LeopardMockOutbox" ("requestId", "eventKey", kind) VALUES ($1,$2,$3)',
    [id,'invalid/acceptance-fixture','support']));
  const drain='leopard/admin/customer/mock/drain';
  const first=await call(drain,201,'POST','reviewer');
  assert.equal(first.delivered,3);
  for(let i=0;i<4;i++) assert.equal((await call(drain,201,'POST','reviewer')).delivered,0);
  assert.deepEqual(await call(drain,201,'POST','reviewer'),{attempted:0,delivered:0});
  const {rows}=await db(client=>client.query('SELECT "attemptCount","attemptedBy","deliveredAt" FROM "LeopardMockOutbox" WHERE "requestId"=$1',[id]));
  assert.equal(rows.length,4);
  assert.equal(rows.filter(r=>r.deliveredAt && r.attemptCount===1 && r.attemptedBy===fixture('reviewer')).length,3);
  assert.equal(rows.filter(r=>!r.deliveredAt && r.attemptCount===5 && r.attemptedBy===fixture('reviewer')).length,1);
}
async function main() {
  // Set a moderator role on disposable synthetic data only.
  await db(client=>client.query('UPDATE "User" SET "communityModerator"=true WHERE id=$1',[fixture('reviewer')]));
  for(const actor of ['importer','supplier','subscriber','reviewer']) await login(actor);
  await mfa('reviewer');
  let failed=0;
  for(const [name,fn] of [
    ['saved companies, follows, deduplication and account isolation',saves],
    ['Community publishing, threaded reply, scanner unavailable, reporting and moderation',community],
    ['Leopard RFQ, quote, shipment, support, document denial and mock retry audit',leopard]
  ]) {
    try { await fn(); console.log('PASS '+name); }
    catch(error) { failed++; console.error('FAIL '+name+' '+error.message); }
  }
  process.exitCode=failed?1:0;
}
main().catch(error=>{console.error('FAIL setup '+error.message);process.exitCode=1;});
