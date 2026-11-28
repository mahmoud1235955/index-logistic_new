import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fail } from './security';

export function privateKey() {
  let encoded: string | undefined;
  try {
    encoded = process.env.M6_KEY_FILE
      ? readFileSync(process.env.M6_KEY_FILE, 'utf8').trim()
      : process.env.NODE_ENV !== 'production' ? process.env.M6_KEY : undefined;
  } catch {
    fail(503, 'PRIVATE_STORAGE_UNAVAILABLE');
  }
  if (!encoded || !/^[A-Za-z0-9+/]{43}=$/.test(encoded)) fail(503, 'PRIVATE_STORAGE_UNAVAILABLE');
  const key = Buffer.from(encoded, 'base64');
  if (key.length !== 32) fail(503, 'PRIVATE_STORAGE_UNAVAILABLE');
  return key;
}

export function seal(value: Uint8Array, purpose: string) {
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', privateKey(), iv);
  cipher.setAAD(Buffer.from(purpose));
  const content = Buffer.concat([cipher.update(value), cipher.final()]);
  return Buffer.concat([iv, cipher.getAuthTag(), content]);
}

export function openPrivate(value: Uint8Array, purpose: string) {
  const decipher = createDecipheriv('aes-256-gcm', privateKey(), value.subarray(0, 12));
  decipher.setAAD(Buffer.from(purpose));
  decipher.setAuthTag(value.subarray(12, 28));
  return Buffer.concat([decipher.update(value.subarray(28)), decipher.final()]);
}
