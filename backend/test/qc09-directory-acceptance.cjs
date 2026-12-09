const assert=require('node:assert/strict');
const fs=require('node:fs');
const {createHash,randomUUID}=require('node:crypto');
const { readFileSync } = fs;
const base = new URL(process.env.QC09_API_BASE ?? 'http://127.0.0.1:18768/api/v1/');
assert.equal(base.protocol, 'http:');
assert.ok(['127.0.0.1', '[::1]'].includes(base.hostname), 'Use a loopback address or SSH forward');
assert.equal(base.pathname, '/api/v1/');
assert.equal(base.username + base.password + base.search + base.hash, '');
const fixtureFile = process.env.QC09_FIXTURE_PASSWORD_FILE;
assert(fixtureFile, 'Set QC09_FIXTURE_PASSWORD_FILE to the isolated fixture secret file');
async function call(path,status=200,{method='GET',token,body}={}){
 const r=await fetch(new URL(path, base),{method,headers:{...(token?{Authorization:'Bearer '+token}:{}),...(body?{'Content-Type':'application/json'}:{})},body:body&&JSON.stringify(body),signal:AbortSignal.timeout(12000)});
 const result=r.status===204?{}:await r.json();
 assert.equal(r.status,status,path+' '+r.headers.get('x-request-id')+' '+(result.errorCode??''));
 assert(r.headers.get('x-request-id'),path);
 return result;
}
async function main(){
 const offers = await call('community/posts?kind=offer&product=Corn&country=US');
 assert(offers.data.some(row => row.title === 'Synthetic current offer'));
 assert(!offers.data.some(row => ['Synthetic expired offer', 'Synthetic withdrawn offer'].includes(row.title)));
 const paths=['directory/companies?sector=SEC-01&country=US&category=CAT-02&activity=Synthetic&q=100590',
 'directory/companies?sector=SEC-01&country=EG&category=CAT-02&q=%D9%A1%D9%A0%D9%A0%D9%A5%D9%A9%D9%A0',
 'directory/companies?sector=SEC-01&country=DE&category=CAT-02&q=Corn','health/ready'];
 if (!process.argv.includes('--skip-workload')) {
  const latency=[];
  const failures=[];
  let ready=0, readinessProbes=0;
  const run=async path=>{const start=performance.now();if(path==='health/ready') readinessProbes++; try { await call(path); if(path==='health/ready') ready++; } catch(error) { failures.push({path, message:error.message}); } finally { latency.push(performance.now()-start); }};
  for(let index=0;index<80;index++) await run(paths[index%paths.length]);
  await Promise.all([...Array(4)].map(async (_,offset)=>{
    for(let i=0;i<30;i++)await run(paths[(i+offset)%paths.length]);
  }));
  latency.sort((a,b)=>a-b);
  console.log(JSON.stringify({requests:latency.length, sequential:80, concurrent:120, workers:4,
    unexpected:failures.length, errorRate:failures.length/latency.length, readiness:{ready,probes:readinessProbes},
    p50Ms:+latency[99].toFixed(1), p95Ms:+latency[189].toFixed(1), maxMs:+latency.at(-1).toFixed(1)}));
  if(failures.length) console.error(JSON.stringify(failures));
  assert.equal(failures.length,0,'Isolated workload returned unexpected outcomes');
 }
 const result=await call(paths[0]);
 const supplier=result.data.find(row=>row.nameEn==='Synthetic functional test supplier');
 assert(supplier?.products.some(p=>p.nameEn==='Corn'&&p.source&&p.reviewedAt));
 const product=supplier.products.find(p=>p.nameEn==='Corn');
 const grape=await call('directory/companies?sector=SEC-01&country=US&q=080610');
 assert.equal(grape.data.length,0);
 const fixtureId = key => {
   const hex = createHash('sha256').update('index-functional-v1:' + key).digest('hex');
   return `${hex.slice(0,8)}-${hex.slice(8,12)}-4${hex.slice(13,16)}-a${hex.slice(17,20)}-${hex.slice(20,32)}`;
 };
 const hidden = ['importer-company','qc03-directory-20','qc03-directory-21','qc03-directory-30'].map(fixtureId);
 const ids = new Set(), cursors = new Set();
 const paginated = 'directory/companies?sector=SEC-01&category=CAT-02&activity=Synthetic&q=100590&limit=2';
 let cursor;
 do {
   const page = await call(paginated + (cursor ? '&after='+encodeURIComponent(cursor) : ''));
   assert(page.data.length <= 2);
   for (const row of page.data) {
     assert(!ids.has(row.id) && !hidden.includes(row.id));
     for (const key of ['organizationId','contactEmail','contactPhone','website','sourceReference']) assert.equal(row[key],undefined);
     ids.add(row.id);
   }
   cursor = page.nextCursor;
   if (cursor) {
     assert(!cursors.has(cursor));
     cursors.add(cursor);
   }
 } while (cursor);
 assert(cursors.size > 0 && ids.has(supplier.id));
 for (const id of hidden) await call('directory/companies/'+id,404);
 const passwords=JSON.parse(readFileSync(fixtureFile, 'utf8'));
 async function login(actor){
   return (await call('auth/login',200,{method:'POST',body:{email:actor+'@functional.example.test',password:passwords[actor]}})).accessToken;
 }
 const importer=await login('importer');
 const supplierToken=await login('supplier');
 const org=(await call('community/importer-organizations',200,{token:importer})).data[0].id;
 const scope={importerOrganizationId:org};
 const contactPath='community/directory/companies/'+supplier.id+'/contact';
 const post=(path,status,token,body)=>call(path,status,{method:'POST',token,body});
 await post(contactPath,401,undefined,scope);
 await post(contactPath,403,importer,{});
 await post(contactPath,403,importer,{importerOrganizationId:randomUUID()});
 const contact=await post(contactPath,201,importer,scope);
 assert.equal(contact.state,'pending');
 assert.deepEqual(await post(contactPath,201,importer,scope),contact);
 const requestPath='community/contacts/'+contact.id+'/purchase-requests';
 const request={companyId:supplier.id,productId:product.id,quantity:'2.5',unit:'tonnes',specifications:'Synthetic purchase quality test',expiresAt:new Date(Date.now()+86400000).toISOString(),clientMessageId:randomUUID()};
 await post(requestPath,403,importer,request);
 await post('community/contacts/'+contact.id+'/response',200,supplierToken,{accept:true});
 assert.equal((await post(contactPath,201,importer,scope)).state,'accepted');
 await post(requestPath,403,supplierToken,request);
 await post(requestPath,404,importer,{...request,companyId:randomUUID()});
 await post(requestPath,400,importer,{...request,specifications:'Call 2025550199'});
 const sent=await post(requestPath,201,importer,request);
 assert.equal((await post(requestPath,201,importer,request)).id,sent.id);
 const inbox='community/contacts/'+contact.id+'/messages';
 const readable=await call(inbox,200,{token:supplierToken});
 assert.equal(readable.data.length,1);
 assert.match(readable.data[0].text,/Synthetic purchase quality test/);
 for(let i=0;i<2;i++)await post(inbox,201,importer,{text:'Synthetic reply',clientMessageId:randomUUID()});
 const locked=await call(inbox,200,{token:supplierToken});
 assert.equal(locked.paywall.locked,true);
 assert.deepEqual(locked.data,[]);
 assert.equal(locked.paywall.importerProfile,undefined);
 await post('community/contacts/'+contact.id+'/block',204,supplierToken,{});
 await post(contactPath,404,importer,scope);
 console.log('Live targeted contact, recipient approval, scoped product request, replay safety, screening, M7 third reply protection and blocking verified.');
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
