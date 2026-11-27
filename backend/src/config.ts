export const environment = Symbol('environment');

export interface Environment {
  port: number;
  development: boolean;
  databaseUrl: string;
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
  if (!databaseUrl || !url || !['postgres:', 'postgresql:'].includes(url.protocol) ||
      !['127.0.0.1', 'localhost', '[::1]'].includes(url.hostname) ||
      !url.username || !url.password || url.pathname.length < 2 ||
      url.searchParams.has('host') || url.searchParams.has('hostaddr')) {
    throw new Error('DATABASE_URL must identify a local PostgreSQL database with credentials');
  }
  return { port, development: mode === 'development', databaseUrl };
}
