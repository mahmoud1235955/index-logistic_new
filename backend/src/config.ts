export const environment = Symbol('environment');

export interface Environment {
  port: number;
  development: boolean;
  databaseUrl: string;
  webOrigin?: string;
  bindHost: string;
}

export function readEnvironment(env: NodeJS.ProcessEnv): Environment {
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
