import 'dotenv/config';
import { defineConfig } from 'prisma/config';
import { readEnvironment } from './src/config';

export default defineConfig({
  schema: 'prisma/schema.prisma',
  migrations: { path: 'prisma/migrations' },
  datasource: {
    url: process.env.DATABASE_URL ? readEnvironment(process.env).databaseUrl : undefined,
  },
});
