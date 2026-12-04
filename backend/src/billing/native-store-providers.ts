import { AppStoreServerAPIClient, Environment, SignedDataVerifier } from '@apple/app-store-server-library';
import { readFile } from 'node:fs/promises';
import { z } from 'zod';
import { digest, fail, uuid } from '../identity/security';

export const storeName = z.enum(['google-play', 'app-store']);
export type StoreName = z.infer<typeof storeName>;
export type StoreStatus = { subscriptionHash: string; startsAt: Date; expiresAt: Date; active: boolean };
export interface StoreVerifier {
  readonly productId: string;
  account(organizationId: string): string;
  verify(evidence: string, account: string): Promise<StoreStatus>;
}

const periodDate = z.iso.datetime({ offset: true }).transform(value => new Date(value));
const googleResponse = z.object({ testPurchase: z.object({}), startTime: periodDate, subscriptionState: z.string(),
  externalAccountIdentifiers: z.object({ obfuscatedExternalAccountId: z.string() }),
  lineItems: z.array(z.object({ productId: z.string(), expiryTime: periodDate })),
});

export class GooglePlaySandbox implements StoreVerifier {
  constructor(readonly productId: string, private readonly packageName: string, private readonly accessToken: () => Promise<string>,
    private readonly transport = fetch) {}

  account(organizationId: string) { return digest(`index-store:${organizationId}`); }

  async verify(evidence: string, account: string): Promise<StoreStatus> {
    if (!/^[A-Za-z0-9._~-]{10,2048}$/.test(evidence)) fail(400, 'INVALID_STORE_EVIDENCE');
    const key = await this.accessToken().catch(() => '');
    if (!/^[A-Za-z0-9._~-]{20,4096}$/.test(key)) fail(503, 'STORE_VERIFICATION_UNAVAILABLE');
    const url = `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${this.packageName}/purchases/subscriptionsv2/tokens/${encodeURIComponent(evidence)}`;
    const response = await this.transport(url, { redirect: 'error', signal: AbortSignal.timeout(10000),
      headers: { authorization: `Bearer ${key}` } }).catch(() => null);
    if (!response || response.status === 429 || response.status >= 500 || [401, 403].includes(response.status)) {
      fail(503, 'STORE_VERIFICATION_UNAVAILABLE');
    }
    const result = googleResponse.safeParse(response.ok ? await response.json().catch(() => null) : null);
    if (!result.success || result.data.externalAccountIdentifiers.obfuscatedExternalAccountId !== account) fail(422, 'STORE_PURCHASE_MISMATCH');
    const purchase = result.data;
    const lines = purchase.lineItems.filter(line => line.productId === this.productId);
    if (lines.length !== 1 || lines[0].expiryTime <= purchase.startTime) fail(422, 'STORE_PURCHASE_MISMATCH');
    return { subscriptionHash: digest(evidence), startsAt: purchase.startTime, expiresAt: lines[0].expiryTime,
      active: ['SUBSCRIPTION_STATE_ACTIVE', 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD', 'SUBSCRIPTION_STATE_CANCELED'].includes(purchase.subscriptionState) };
  }
}

class AppStoreSandbox implements StoreVerifier {
  constructor(readonly productId: string, private readonly signing: SignedDataVerifier, private readonly client: AppStoreServerAPIClient) {}

  account(organizationId: string) { return uuid.parse(organizationId); }

  async verify(evidence: string, account: string): Promise<StoreStatus> {
    const received = await this.signing.verifyAndDecodeTransaction(evidence).catch(() => null);
    if (!received?.transactionId || received.productId !== this.productId ||
      received.appAccountToken?.toLowerCase() !== account.toLowerCase()) fail(422, 'STORE_PURCHASE_MISMATCH');
    const current = await this.client.getTransactionInfo(received.transactionId).catch(() => null);
    if (!current?.signedTransactionInfo) fail(503, 'STORE_VERIFICATION_UNAVAILABLE');
    const record = await this.signing.verifyAndDecodeTransaction(current.signedTransactionInfo).catch(() => null);
    if (!record?.originalTransactionId || record.transactionId !== received.transactionId || record.productId !== this.productId ||
      record.appAccountToken?.toLowerCase() !== account.toLowerCase() || !record.purchaseDate || !record.expiresDate ||
      record.expiresDate <= record.purchaseDate) fail(422, 'STORE_PURCHASE_MISMATCH');
    return { subscriptionHash: digest(record.originalTransactionId), startsAt: new Date(record.purchaseDate),
      expiresAt: new Date(record.expiresDate), active: !record.revocationDate && !record.isUpgraded };
  }
}

export async function nativeSandbox(store: StoreName, env: NodeJS.ProcessEnv): Promise<StoreVerifier | undefined> {
  if (env.NODE_ENV === 'production' || env.M7_NATIVE_SANDBOX !== '1') return undefined;
  const productId = store === 'google-play' ? env.M7_PLAY_PRODUCT_ID : env.M7_APP_STORE_PRODUCT_ID;
  if (!productId || !/^[A-Za-z0-9._-]{1,150}$/.test(productId)) return undefined;
  if (store === 'google-play') {
    const packageName = env.M7_PLAY_PACKAGE_NAME;
    const file = env.M7_PLAY_ACCESS_TOKEN_FILE;
    if (!file || !packageName || !/^[A-Za-z0-9]+(?:\.[A-Za-z0-9_]+)+$/.test(packageName)) return undefined;
    if (!(await readFile(file, 'utf8').catch(() => '')).trim()) return undefined;
    return new GooglePlaySandbox(productId, packageName, async () => (await readFile(file, 'utf8')).trim());
  }
  const { M7_APP_STORE_BUNDLE_ID: bundle, M7_APP_STORE_KEY_ID: key, M7_APP_STORE_ISSUER_ID: issuer,
    M7_APP_STORE_KEY_FILE: secret, M7_APP_STORE_ROOT_CA_FILE: root } = env;
  if (!bundle || !key || !issuer || !secret || !root || !uuid.safeParse(issuer).success) return undefined;
  try {
    const [privateKey, appleRoot] = await Promise.all([readFile(secret, 'utf8'), readFile(root)]);
    return new AppStoreSandbox(productId, new SignedDataVerifier([appleRoot], true, Environment.SANDBOX, bundle),
      new AppStoreServerAPIClient(privateKey, key, issuer, bundle, Environment.SANDBOX));
  } catch {
    return undefined;
  }
}
