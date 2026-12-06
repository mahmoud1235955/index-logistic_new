import { readFileSync } from 'node:fs';

export const environment = Symbol('environment');
export const functionalDatabase = 'index_logistics_functional_test';
const runtimeFile = '/app/.index-runtime';
export const functionalTesting = () => process.env.INDEX_FUNCTIONAL_TEST === '1';
export const functionalMailbox = () => functionalTesting() && process.env.INDEX_FUNCTIONAL_MAILPIT === '1';

export function runtimeProfile(): string | undefined {
  try {
    return readFileSync(runtimeFile, 'utf8').trim();
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;
    return undefined;
  }
}

export interface Environment {
  port: number;
  development: boolean;
  databaseUrl: string;
  webOrigin?: string;
  bindHost: string;
}

export function readEnvironment(env: NodeJS.ProcessEnv, profile = runtimeProfile()): Environment {
  const mode = env.NODE_ENV ?? 'development';
  if (!['development', 'test', 'production'].includes(mode)) {
    throw new Error('NODE_ENV must be development, test or production');
  }
  const port = Number(env.PORT ?? '3000');
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error('PORT must be an integer from 1 to 65535');
  }
  const databaseUrl = env.DATABASE_URL;
  const url = databaseUrl ? URL.parse(databaseUrl) : null;
  const container = env.INDEX_CONTAINER === '1';
  const functional = env.INDEX_FUNCTIONAL_TEST === '1';
  if (env.INDEX_FUNCTIONAL_MAILPIT === '1' && (!functional || profile !== 'functional' || mode !== 'test')) {
    throw new Error('NODE_ENV must use the isolated functional profile for Mailpit');
  }
  if ((profile && !['production', 'functional'].includes(profile)) ||
      (profile === 'production' && (!container || mode !== 'production' || functional)) ||
      (profile === 'functional' && (!container || !functional || mode !== 'test')) ||
      (container && !profile) || (functional && profile !== 'functional') ||
      (functional && (url?.pathname !== '/' + functionalDatabase || url.username !== 'index_functional_app' ||
        !['', '5432'].includes(url.port) || url.search || url.hash ||
        Object.entries(env).some(([key, value]) => key.startsWith('M7_') && value && value !== '0')))) {
    throw new Error('NODE_ENV must match the immutable image profile and its isolated database and provider settings');
  }
  const databaseHosts = container ? ['db'] : ['127.0.0.1', 'localhost', '[::1]'];
  if (!databaseUrl || !url || !['postgres:', 'postgresql:'].includes(url.protocol) ||
      !databaseHosts.includes(url.hostname) ||
      !url.username || !url.password || url.pathname.length < 2 ||
      url.searchParams.has('host') || url.searchParams.has('hostaddr')) {
    throw new Error('DATABASE_URL must identify the configured private PostgreSQL database with credentials');
  }
  const webOrigin = env.WEB_ORIGIN ?? (mode === 'development' ? 'http://127.0.0.1:8765' : undefined);
  if (webOrigin && !/^http:\/\/(?:127\.0\.0\.1|localhost):\d{1,5}$/.test(webOrigin)) {
    throw new Error('WEB_ORIGIN must be a loopback HTTP origin with a port');
  }
  const mailpitPort = Number(env.MAILPIT_PORT ?? '8025');
  if (!Number.isInteger(mailpitPort) || mailpitPort < 1 || mailpitPort > 65535) {
    throw new Error('MAILPIT_PORT must be an integer from 1 to 65535');
  }
  return { port, development: mode === 'development', databaseUrl, webOrigin, bindHost: container ? '0.0.0.0' : '127.0.0.1' };
}
