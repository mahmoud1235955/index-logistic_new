import { readFileSync } from 'node:fs';
import { runtimeProfile } from '../config';

export function startupOwnerId(env = process.env, profile = runtimeProfile()) {
  if (env.INDEX_STARTUP_PUBLICATION !== '1' || profile !== 'production' ||
      env.NODE_ENV !== 'production' || env.INDEX_CONTAINER !== '1' ||
      env.INDEX_FUNCTIONAL_TEST === '1' || env.INDEX_PRIVATE_REVIEW === '1') return undefined;
  const databaseUrl = env.DATABASE_URL ?? readFileSync('/run/secrets/database_url', 'utf8').trim();
  const url = URL.parse(databaseUrl);
  const owner = env.INDEX_STARTUP_OWNER_ID;
  if (url?.protocol !== 'postgresql:' || url.hostname !== 'db' ||
      url.pathname !== '/index_logistics_production' || url.search || url.hash ||
      !owner || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(owner)) return undefined;
  return owner;
}
