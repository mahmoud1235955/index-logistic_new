import { createHash, randomBytes } from 'node:crypto';
import { Algorithm, hash, verify } from '@node-rs/argon2';
import { HttpException } from '@nestjs/common';
import { z } from 'zod';

export const email = z.string().trim().max(254).pipe(z.email()).transform(value => value.toLowerCase());
export const password = z.string().max(128).min(12);
export const loginPassword = z.string().min(1).max(128);
export const name = z.string().trim().min(1).max(120);
export const token = z.string().regex(/^[A-Za-z0-9_-]{43}$/);
export const accountType = z.enum(['importer', 'exporter', 'serviceProvider']);
export const uuid = z.uuid();

export function fail(status: number, errorCode: string): never {
  throw new HttpException({ errorCode }, status);
}

export function parse<T>(schema: z.ZodType<T>, input: unknown): T {
  const result = schema.safeParse(input);
  if (!result.success) fail(400, 'INVALID_INPUT');
  return result.data;
}

export const issueToken = () => randomBytes(32).toString('base64url');
export const digest = (value: string) => createHash('sha256').update(value).digest('hex');
export const expiresIn = (seconds: number) => new Date(Date.now() + seconds * 1000);
export const passwordHash = (value: string) => hash(value, {
  algorithm: Algorithm.Argon2id, memoryCost: 19456, timeCost: 2, parallelism: 1,
});
export const matchesPassword = verify;
