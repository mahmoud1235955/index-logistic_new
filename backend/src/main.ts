import 'dotenv/config';
import 'reflect-metadata';
import { ArgumentsHost, Catch, ExceptionFilter, HttpException, Logger, Module } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import type { NestExpressApplication } from '@nestjs/platform-express';
import { DocumentBuilder, SwaggerModule } from '@nestjs/swagger';
import type { Request, Response, NextFunction } from 'express';
import helmet from 'helmet';
import { json } from 'express';
import { randomUUID } from 'node:crypto';
import { readEnvironment } from './config';
import { HealthModule } from './health/health.module';
import { errorDiagnostics } from './health/database-diagnostics';
import { DirectoryModule } from './directory/directory.module';
import { IdentityModule } from './identity/identity.module';
import { TaxonomyModule } from './taxonomy/taxonomy.module';
import { ImportsModule } from './imports/imports.module';
import { ClaimsModule } from './claims/claims.module';
import { CommunityModule } from './community/community.module';
import { FreightModule } from './freight/freight.module';
import { CalculatorsModule } from './calculators/calculators.module';
import { EvidenceModule } from './evidence/evidence.module';
import { BillingModule } from './billing/billing.module';
import { NotificationsModule } from './notifications/notifications.module';

@Module({ imports: [HealthModule, TaxonomyModule, IdentityModule, DirectoryModule, ImportsModule, ClaimsModule, CommunityModule, FreightModule, CalculatorsModule, EvidenceModule, BillingModule, NotificationsModule] })
class AppModule {}

@Catch()
class ApiErrorFilter implements ExceptionFilter {
  private readonly logger = new Logger(ApiErrorFilter.name);

  catch(error: unknown, host: ArgumentsHost) {
    const response = host.switchToHttp().getResponse<Response>();
    const statusCode = error instanceof HttpException ? error.getStatus() : 500;
    const details = error instanceof HttpException ? error.getResponse() : null;
    const requestId = String(response.getHeader('X-Request-Id') ?? randomUUID());
    const errorCode = details && typeof details === 'object' && 'errorCode' in details
      ? details.errorCode
      : statusCode === 404 ? 'NOT_FOUND' : statusCode >= 500 ? 'INTERNAL_ERROR' : 'REQUEST_ERROR';
    if (statusCode >= 500) {
      const request = host.switchToHttp().getRequest<Request>();
      this.logger.error(JSON.stringify({ event: 'api_request_failed', statusCode, errorCode, requestId,
        method: request.method, route: typeof request.route?.path === 'string' ? request.route.path : undefined,
        elapsedMs: response.locals.started === undefined ? undefined : Math.round(performance.now() - response.locals.started),
        ...(statusCode === 500 ? errorDiagnostics(error) : {}) }));
    }
    if (!response.headersSent) response.status(statusCode).json({ statusCode, errorCode, requestId });
  }
}

async function bootstrap() {
  const config = readEnvironment(process.env);
  const app = await NestFactory.create<NestExpressApplication>(AppModule, { bodyParser: false });
  app.getHttpAdapter().getInstance().disable('x-powered-by');
  if (config.trustedProxyIp) app.set('trust proxy', config.trustedProxyIp);
  app.use(helmet({
    strictTransportSecurity: false,
    contentSecurityPolicy: { directives: { upgradeInsecureRequests: null } },
  }));
  app.use((_request: Request, response: Response, next: NextFunction) => {
    response.locals.started = performance.now();
    response.setHeader('X-Request-Id', randomUUID());
    response.setHeader('Cache-Control', 'no-store');
    next();
  });
  app.useGlobalFilters(new ApiErrorFilter());
  app.use('/api/v1/billing/paymob/processed', json({ limit: '64kb' }));
  app.use('/api/v1/billing/native', json({ limit: '32kb' }));
  app.useBodyParser('json', { limit: '8kb' });
  if (config.webOrigin) app.enableCors({ origin: config.webOrigin, methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'] });
  app.setGlobalPrefix('api/v1');
  app.enableShutdownHooks();

  if (config.development) {
    const spec = new DocumentBuilder().setTitle('Index Logistics API').setVersion('1').addBearerAuth().build();
    SwaggerModule.setup('docs', app, () => SwaggerModule.createDocument(app, spec));
  }
  await app.listen(config.port, config.bindHost);
}

void bootstrap().catch((error: unknown) => {
  const message = error instanceof Error && /^(PORT|NODE_ENV|DATABASE_URL|WEB_ORIGIN|MAILPIT_PORT) must /.test(error.message)
    ? error.message
    : 'Backend startup failed. Check local configuration and port availability.';
  Logger.error(message);
  process.exitCode = 1;
});
