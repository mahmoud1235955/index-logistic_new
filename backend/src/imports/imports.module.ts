import { createHash } from 'node:crypto';
import { ReferenceImportController } from '../directory/reference-import.controller';
import { Body, CanActivate, Controller, ExecutionContext, Get, Header, Headers, HttpCode, Injectable, Module, Param, Post, Query, Req, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { ApiBearerAuth, ApiConsumes, ApiTags } from '@nestjs/swagger';
import type { Request } from 'express';
import { Database, DatabaseModule } from '../database';
import { IdentityModule } from '../identity/identity.module';
import { AuthService } from '../identity/auth.service';
import { fail, parse, uuid } from '../identity/security';
import { DirectoryModule } from '../directory/directory.module';
import { DirectoryAccess } from '../directory/manage-directory.controller';
import { ImportsService } from './imports.service';
import { fileLimit } from './import-file';

type Tenant = { organizationId: string; userId: string };
type ImportRequest = Request & { tenant: Tenant };

@Injectable()
class ImportGuard implements CanActivate {
  constructor(private readonly db: Database, private readonly auth: AuthService) {}

  async canActivate(context: ExecutionContext) {
    const request = context.switchToHttp().getRequest<ImportRequest>();
    const userId = await this.auth.identify(request.headers.authorization);
    const organizationId = parse(uuid, request.params.organizationId);
    const membership = await this.db.membership.findUnique({
      where: { organizationId_userId: { organizationId, userId } },
      select: { role: true },
    });
    if (!membership || membership.role === 'member') {
      fail(membership ? 403 : 404, membership ? 'IMPORT_PERMISSION_REQUIRED' : 'ORGANIZATION_NOT_FOUND');
    }
    request.tenant = { organizationId, userId };
    return true;
  }
}

@Injectable()
class ImportReviewGuard implements CanActivate {
  constructor(private readonly access: DirectoryAccess) {}

  async canActivate(context: ExecutionContext) {
    const req = context.switchToHttp().getRequest<Request & { reviewer: string }>();
    req.reviewer = await this.access.reviewer(req.headers.authorization);
    return true;
  }
}

@ApiTags('Data import')
@ApiBearerAuth()
@UseGuards(ImportGuard)
@Controller('organizations/:organizationId/imports')
class ImportController {
  constructor(private readonly imports: ImportsService, private readonly references: ReferenceImportController) {}

  @Post()
  @ApiConsumes('multipart/form-data')
  @UseInterceptors(FileInterceptor('file', { limits: {
    fileSize: fileLimit, files: 1, fields: 4, fieldSize: 1024, parts: 6,
  } }))
  upload(@Req() request: ImportRequest, @Headers('idempotency-key') key: unknown,
    @UploadedFile() file: Express.Multer.File | undefined, @Body() body: unknown) {
    return this.imports.upload(request.tenant, key, file, body);
  }

  @Get()
  list(@Req() request: ImportRequest, @Query('after') after: unknown) {
    return this.imports.list(request.tenant, after === undefined ? undefined : parse(uuid, after));
  }

  @Get(':id')
  detail(@Req() request: ImportRequest, @Param('id') id: string) {
    return this.imports.detail(request.tenant, parse(uuid, id));
  }

  @Get(':id/errors')
  @Header('Content-Disposition', 'attachment; filename="import-errors.json"')
  async report(@Req() request: ImportRequest, @Param('id') id: string) {
    const batch = await this.imports.detail(request.tenant, parse(uuid, id));
    return { id: batch.id, rowCount: batch.rowCount, errors: batch.errors ?? [] };
  }

  @Get(':id/draft-companies')
  draftCompanies(@Req() request: ImportRequest, @Param('id') id: string) {
    return this.imports.draftCompanies(request.tenant, parse(uuid, id));
  }

  @Post(':id/companies/:companyId/classify-draft')
  @HttpCode(200)
  classifyDraft(@Req() request: ImportRequest, @Param('id') id: string,
    @Param('companyId') companyId: string, @Body() body: unknown) {
    return this.imports.classifyDraft(request.tenant, parse(uuid, id), parse(uuid, companyId), body);
  }

  @Post('draft-references/countries/:code')
  prepareCountry(@Req() request: ImportRequest, @Param('code') code: string, @Body() body: unknown) {
    return this.imports.prepareCountry(request.tenant, code, body);
  }

  @Post('draft-references/products/:mode')
  @HttpCode(200)
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: fileLimit, files: 1, fields: 0, parts: 2 } }))
  prepareProducts(@Req() request: ImportRequest, @Param('mode') mode: string,
    @UploadedFile() file: Express.Multer.File | undefined) {
    return this.imports.preparePrivateReference(request.tenant, async tx => {
      const result = await this.references.process(tx, 'products', mode, file);
      if (result.imported) await tx.billingAuditEvent.create({ data: {
        actorId: request.tenant.userId, action: 'importProductDraftsPrepared', subject: request.tenant.organizationId,
        details: { imported: result.imported, sha256: createHash('sha256').update(file!.buffer).digest('hex') },
      } });
      return result;
    });
  }

  @Post(':id/preview')
  @HttpCode(200)
  preview(@Req() request: ImportRequest, @Param('id') id: string, @Body() mapping: unknown) {
    return this.imports.preview(request.tenant, parse(uuid, id), mapping);
  }

  @Post(':id/apply')
  @HttpCode(200)
  apply(@Req() request: ImportRequest, @Param('id') id: string, @Body() body: unknown) {
    return this.imports.apply(request.tenant, parse(uuid, id), body);
  }

  @Post(':id/rollback')
  @HttpCode(200)
  rollback(@Req() request: ImportRequest, @Param('id') id: string) {
    return this.imports.rollback(request.tenant, parse(uuid, id));
  }
}

@ApiTags('Data import review')
@ApiBearerAuth()
@UseGuards(ImportReviewGuard)
@Controller('directory/import-review')
class ImportReviewController {
  constructor(private readonly imports: ImportsService) {}

  @Get()
  list(@Query('after') after: unknown) {
    return this.imports.reviewList(after === undefined ? undefined : parse(uuid, after));
  }

  @Get(':id')
  detail(@Param('id') id: string) {
    return this.imports.reviewDetail(parse(uuid, id));
  }

  @Post(':id/companies/:companyId/reconcile')
  @HttpCode(200)
  reconcile(@Req() request: Request & { reviewer: string }, @Param('id') id: string,
    @Param('companyId') companyId: string, @Body() body: unknown) {
    return this.imports.reconcile(parse(uuid, id), parse(uuid, companyId), request.reviewer, body);
  }

  @Post(':id/source-rights')
  @HttpCode(200)
  sourceRights(@Req() request: Request & { reviewer: string }, @Param('id') id: string, @Body() body: unknown) {
    return this.imports.determineSourceRights(parse(uuid, id), request.reviewer, body);
  }

  @Post(':id/approve')
  @HttpCode(200)
  approve(@Req() request: Request & { reviewer: string }, @Param('id') id: string, @Body() body: unknown) {
    return this.imports.approve(parse(uuid, id), request.reviewer, body);
  }

  @Post(':id/rollback')
  @HttpCode(200)
  rollback(@Req() request: Request & { reviewer: string }, @Param('id') id: string) {
    return this.imports.rollbackApproved(parse(uuid, id), request.reviewer);
  }
}

@ApiTags('Data import')
@ApiBearerAuth()
@Controller('directory/import-access')
class ImportAccessController {
  constructor(private readonly db: Database, private readonly auth: AuthService) {}

  @Get()
  async options(@Headers('authorization') authorization: string | undefined) {
    const userId = await this.auth.identify(authorization);
    const [user, rows] = await Promise.all([
      this.db.user.findUnique({ where: { id: userId }, select: { directoryReviewer: true } }),
      this.db.membership.findMany({
        where: { userId, role: { in: ['owner', 'admin'] } },
        select: { organization: { select: { id: true, name: true } } },
        orderBy: { organizationId: 'asc' }, take: 100,
      }),
    ]);
    return { organizations: rows.map(row => row.organization), reviewer: user?.directoryReviewer === true };
  }
}

@Module({
  imports: [DatabaseModule, IdentityModule, DirectoryModule],
  controllers: [ImportController, ImportReviewController, ImportAccessController],
  providers: [ImportsService, ImportGuard, ImportReviewGuard, ReferenceImportController],
})
export class ImportsModule {}
