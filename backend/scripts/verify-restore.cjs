const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { randomUUID, randomBytes, createHash } = require('node:crypto');
const { Client } = require('pg');

function command(program, args, options = {}) {
  const result = spawnSync(program, args, { stdio: ['ignore', 'ignore', 'inherit'], timeout: 120_000, ...options });
  if (result.error || result.status !== 0) throw new Error(program + ' did not complete successfully');
}

async function using(connection, operation) {
  const db = new Client({ connectionString: connection.href });
  await db.connect();
  try { return await operation(db); }
  finally { await db.end(); }
}

async function main() {
  const base = new URL(process.env.DATABASE_URL);
  if (!['localhost', '127.0.0.1', '[::1]'].includes(base.hostname)) throw new Error('Restore drill requires a loopback PostgreSQL database');
  const nonce = randomUUID().replaceAll('-', '');
  const original = 'index_backup_' + nonce, restored = 'index_restore_' + nonce;
  const dump = '/tmp/index-restore-' + nonce + '.dump';
  const source = new URL(base), target = new URL(base);
  source.pathname = '/' + original;
  target.pathname = '/' + restored;
  const docker = args => command('docker', ['compose', 'exec', '-T', 'db', ...args]);
  await using(base, async root => {
    const created = [];
    try {
      for (const name of [original, restored]) {
        await root.query(`CREATE DATABASE "${name}"`);
        created.push(name);
      }
      command(process.execPath, ['node_modules/prisma/build/index.js','migrate','deploy'], { env: { ...process.env,DATABASE_URL: source.href } });
      const user = randomUUID(), company = randomUUID(), organization = randomUUID(), claim = randomUUID(), doc = randomUUID();
      const { seal, openPrivate } = require('../dist/identity/private-content');
      process.env.M6_KEY = randomBytes(32).toString('base64');
      const bytes = Buffer.from('%PDF-1.7\nLocal backup drill fixture only\n%%EOF');
      const checksum = createHash('sha256').update(bytes).digest('hex');
      const ciphertext = seal(bytes, 'claim-document:' + doc);
      await using(source, async db => {
        await db.query('INSERT INTO "User" (id,email,name,"passwordHash") VALUES($1,$2,$3,$4)', [user,'restore@example.test','Synthetic fixture','disabled']);
        await db.query('INSERT INTO "Organization" (id,name) VALUES($1,$2)', [organization,'Synthetic fixture']);
        await db.query('INSERT INTO "Country" (code,"nameAr","nameEn",published) VALUES(\'XQ\',\'Fixture\',\'Fixture\',true)');
        await db.query(`INSERT INTO "Company" (id,"organizationId","countryCode","nameAr","nameEn","normalizedName","activityAr","activityEn",source,"sourceReference")
          VALUES($1,$2,'XQ','Fixture','Fixture','fixture','Fixture','Fixture','Synthetic fixture','Test only')`, [company,organization]);
        await db.query('INSERT INTO "CompanyClaim" (id,"companyId","applicantId","updatedAt",state) VALUES($1,$2,$3,now(),\'revoked\')', [claim,company,user]);
        await db.query(`INSERT INTO "EvidenceDocument" (id,"claimId","applicantId","encryptedContent",checksum,"byteLength","retainUntil")
          VALUES($1,$2,$3,$4,$5,$6,now()+interval '1 day')`, [doc,claim,user,ciphertext,checksum,bytes.length]);
        await db.query('INSERT INTO "EvidenceDocumentEvent" ("documentId","actorId",action) VALUES($1,$2,\'quarantined\')',[doc,user]);
      });
      const role = decodeURIComponent(base.username);
      docker(['pg_dump','-U',role,'-Fc','-f',dump,original]);
      docker(['pg_restore','-U',role,'--exit-on-error','-d',restored,dump]);
      await using(target, async db => {
        const { rows: [row] } = await db.query(`SELECT e."encryptedContent",e.checksum,e.status,c.state,event.action
          FROM "EvidenceDocument" e JOIN "CompanyClaim" c ON c.id=e."claimId"
          JOIN "EvidenceDocumentEvent" event ON event."documentId"=e.id WHERE e.id=$1`, [doc]);
        assert.equal(row.checksum,checksum);
        assert.equal(row.status,'quarantined');
        assert.equal(row.state,'revoked');
        assert.equal(row.action,'quarantined');
        assert.deepEqual(openPrivate(row.encryptedContent,'claim-document:' + doc),bytes);
        await assert.rejects(db.query('DELETE FROM "EvidenceDocumentEvent" WHERE "documentId"=$1',[doc]));
        assert.equal((await db.query('SELECT count(*)::int AS count FROM "Company" WHERE id=$1',[company])).rows[0].count,1);
      });
      console.log('Restored synthetic directory, revoked claim, private encrypted document and append-only history in a separate database.');
    } finally {
      try { docker(['rm','-f','--',dump]); }
      finally { for (const name of created.reverse()) await root.query(`DROP DATABASE "${name}"`); }
    }
  });
}

main().catch(error => { console.error(error.message); process.exitCode = 1; });
