import { Controller, Get, Logger, Module, ServiceUnavailableException } from '@nestjs/common';
import { ApiOperation, ApiTags } from '@nestjs/swagger';
import { Database, DatabaseModule } from '../database';

@ApiTags('Health')
@Controller('health')
class HealthController {
  private readonly logger = new Logger(HealthController.name);

  constructor(private readonly database: Database) {}

  @Get('live')
  @ApiOperation({ summary: 'Check whether the API process responds' })
  live() {
    return { status: 'ok' };
  }

  @Get('ready')
  @ApiOperation({ summary: 'Check database connectivity and the initial schema' })
  async ready() {
    try {
      await Promise.all([
        this.database.serviceCategory.findFirst({ select: { id: true } }),
        this.database.user.findFirst({ select: { id: true } }),
        this.database.company.findFirst({ select: { id: true } }),
        this.database.sector.findFirst({ select: { id: true } }),
        this.database.importBatch.findFirst({ select: { id: true } }),
        this.database.staffFactor.findFirst({ select: { userId: true } }),
        this.database.evidenceDocument.findFirst({ select: { id: true } }),
        this.database.subscriptionPlan.findFirst({ select: { id: true } }),
        this.database.notificationDelivery.findFirst({ select: { id: true } }),
        this.database.tradeExplorerBatch.findFirst({ select: { id: true } }),
      ]);
      return { status: 'ready', database: 'up' };
    } catch {
      this.logger.warn('Database readiness check failed');
      throw new ServiceUnavailableException({ errorCode: 'DATABASE_NOT_READY' });
    }
  }
}

@Module({ imports: [DatabaseModule], controllers: [HealthController] })
export class HealthModule {}
