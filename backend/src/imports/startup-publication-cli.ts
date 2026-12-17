import 'reflect-metadata';
import { HttpException } from '@nestjs/common';
import { readFileSync } from 'node:fs';
import { Database } from '../database';
import { startupOwnerId } from './startup-publication-config';
import { ownerPublication } from './startup-publication';

async function main() {
  const ownerId = startupOwnerId();
  if (!ownerId) throw new Error('Startup owner publication is disabled');
  const databaseUrl = readFileSync('/run/secrets/database_url', 'utf8').trim();
  if (process.env.DATABASE_URL && process.env.DATABASE_URL !== databaseUrl) throw new Error('Database configuration mismatch');
  const db = new Database({ databaseUrl, development: false, port: 3000, bindHost: '127.0.0.1' });
  try {
    const chunks: Buffer[] = [];
    let size = 0;
    for await (const chunk of process.stdin) {
      size += chunk.length;
      if (size > 64_000) throw new Error('Input too large');
      chunks.push(chunk);
    }
    const input: unknown = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    console.log(JSON.stringify(await ownerPublication(db, ownerId, input)));
  } finally {
    await db.$disconnect();
  }
}

void main().catch((error: unknown) => {
  const response = error instanceof HttpException ? error.getResponse() : null;
  console.error(JSON.stringify({ errorCode: typeof response === 'object' && response && 'errorCode' in response
    ? response.errorCode : 'OWNER_PUBLICATION_UNAVAILABLE' }));
  process.exitCode = 1;
});
