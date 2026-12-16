import { Controller, Get, Logger, Module, Res, ServiceUnavailableException } from '@nestjs/common';
import { ApiOperation, ApiTags } from '@nestjs/swagger';
import { Database, DatabaseModule } from '../database';
import type { Response } from 'express';
import { errorDiagnostics } from './database-diagnostics';

@ApiTags('Health')
@Controller('health')
class HealthController {
  private readonly logger = new Logger(HealthController.name);
  private unavailable = false;

  constructor(private readonly database: Database) {}

  @Get('live')
  @ApiOperation({ summary: 'Check whether the API process responds' })
  live() {
    return { status: 'ok' };
  }

  @Get('ready')
  @ApiOperation({ summary: 'Check database connectivity and the initial schema' })
  async ready(@Res({ passthrough: true }) response: Response) {
    const started = performance.now();
    try {
      await this.database.$queryRaw`
        SELECT EXISTS (SELECT 1 FROM service_categories),
               EXISTS (SELECT 1 FROM "User"),
               EXISTS (SELECT 1 FROM "Company"),
               EXISTS (SELECT 1 FROM "Sector"),
               EXISTS (SELECT 1 FROM "ImportBatch"),
               EXISTS (SELECT 1 FROM "StaffFactor"),
               EXISTS (SELECT 1 FROM "EvidenceDocument"),
               EXISTS (SELECT 1 FROM "SubscriptionPlan"),
               EXISTS (SELECT 1 FROM "NotificationDelivery"),
               EXISTS (SELECT 1 FROM "TradeExplorerBatch"),
               EXISTS (SELECT 1 FROM "AuthEmailJob")
      `;
      if (this.unavailable) {
        this.unavailable = false;
        this.logger.log(JSON.stringify({ event: 'database_readiness_recovered',
          requestId: response.getHeader('X-Request-Id'), elapsedMs: Math.round(performance.now() - started) }));
      }
      return { status: 'ready', database: 'up' };
    } catch (error) {
      this.unavailable = true;
      this.logger.warn(JSON.stringify({ event: 'database_readiness_failed',
        requestId: response.getHeader('X-Request-Id'), elapsedMs: Math.round(performance.now() - started),
        ...errorDiagnostics(error) }));
      throw new ServiceUnavailableException({ errorCode: 'DATABASE_NOT_READY' });
    }
  }
}

@Module({ imports: [DatabaseModule], controllers: [HealthController] })
export class HealthModule {}
