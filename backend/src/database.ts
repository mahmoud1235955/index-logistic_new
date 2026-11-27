import { Inject, Injectable, Module, OnModuleDestroy } from '@nestjs/common';
import { PrismaPg } from '@prisma/adapter-pg';
import { environment, readEnvironment } from './config';
import type { Environment } from './config';
import { PrismaClient } from './generated/prisma/client';

@Injectable()
export class Database extends PrismaClient implements OnModuleDestroy {
  constructor(@Inject(environment) config: Environment) {
    super({
      adapter: new PrismaPg({
        connectionString: config.databaseUrl,
        connectionTimeoutMillis: 2000,
        statement_timeout: 2000,
      }),
    });
  }

  onModuleDestroy() {
    return this.$disconnect();
  }
}

@Module({
  providers: [
    { provide: environment, useFactory: () => readEnvironment(process.env) },
    Database,
  ],
  exports: [environment, Database],
})
export class DatabaseModule {}
