import { z } from 'zod';
import { digest } from '../identity/security';

export const sha256 = z.string().regex(/^[0-9a-f]{64}$/);
export const note = z.string().trim().min(8).max(300);
export const reference = z.url().max(300).refine(value => {
  const url = new URL(value);
  return url.protocol === 'https:' && !url.username && !url.password && !url.search && !url.hash;
});
export const rights = z.strictObject({
  source: reference, evidenceHash: sha256, basis: z.enum(['independentlyDocumentedFacts', 'explicitPermission']),
  decisionReference: note, evidence: z.string().min(16).max(2500),
}).refine(value => digest(value.evidence) === value.evidenceHash);
