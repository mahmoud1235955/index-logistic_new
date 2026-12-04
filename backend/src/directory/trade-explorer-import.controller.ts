import { Body, Controller, Get, Headers, Param, Post, Put, UploadedFile, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { z } from 'zod';
import { Database } from '../database';
import type { Prisma } from '../generated/prisma/client';
import { AuthService } from '../identity/auth.service';
import { digest, fail, parse, uuid } from '../identity/security';
import { fileLimit, readImportFile } from '../imports/import-file';
import { directoryWrite } from './manage-directory.controller';
import { explorerAvailable, explorerCountry, explorerRegion } from './trade-explorer.controller';
import { commercialRole } from '../community/commercial-chat';

const source = z.string().trim().min(2).max(120).regex(/^[\p{L}\p{N}\p{M} .,&()'-]+$/u);
const reference = z.string().trim().min(4).max(160).regex(/^[\p{L}\p{N}\p{M} ._:/-]+$/u);
const amount = z.string().regex(/^\d{1,18}(?:\.\d{1,6})?$/);
const route = { originCode: explorerCountry, destinationCode: explorerCountry, productId: uuid, hsCodeId: uuid, source };
const statistic = z.strictObject({ ...route, type: z.literal('national'), reporterCode: explorerCountry,
  direction: z.enum(['import', 'export']), periodStart: z.iso.date(), periodEnd: z.iso.date(),
  value: amount.optional(), currency: z.string().regex(/^[A-Z]{3}$/).optional(),
  quantity: amount.optional(), unit: z.string().regex(/^[\p{L}\p{N} .-]{1,30}$/u).optional(),
}).refine(row => row.periodStart <= row.periodEnd &&
  row.reporterCode === (row.direction === 'import' ? row.destinationCode : row.originCode) &&
  Boolean(row.value) === Boolean(row.currency) && Boolean(row.quantity) === Boolean(row.unit));
const evidence = z.strictObject({ ...route, type: z.literal('company'), companyId: uuid,
  companyRole: z.enum(['supplier', 'importer']), observedOn: z.iso.date(), sourceReference: reference, postId: uuid.optional(),
});
const rowInput = z.union([statistic, evidence]).refine(row => row.originCode !== row.destinationCode);
const rowsInput = z.array(rowInput).min(1).max(200);
type Row = z.infer<typeof rowInput>;
const date = (value: string) => new Date(value + 'T00:00:00Z');
const batchSummary = { id: true, state: true, submittedBy: true, reviewedBy: true, createdAt: true, reviewedAt: true,
  revokedBy: true, revokedAt: true } as const;
const columns = new Set(['type', 'reporterCode', 'direction', 'originCode', 'destinationCode', 'productId', 'hsCodeId',
  'periodStart', 'periodEnd', 'value', 'currency', 'quantity', 'unit', 'source', 'companyId', 'companyRole',
  'observedOn', 'sourceReference', 'postId']);

function key(row: Row) {
  return digest(JSON.stringify(row.type === 'national'
    ? ['national', row.reporterCode, row.direction, row.originCode, row.destinationCode, row.productId, row.hsCodeId,
        row.periodStart, row.periodEnd, row.source.toLowerCase()]
    : ['company', row.companyId, row.productId, row.originCode, row.destinationCode, row.observedOn, row.sourceReference]));
}

@Controller('trade-explorer/admin')
export class TradeExplorerImportController {
  constructor(private readonly db: Database, private readonly auth: AuthService) {}

  private async staff(authorization: string | undefined) {
    explorerAvailable();
    const { userId } = await this.auth.identifyStaff(authorization, true);
    if (!await this.db.user.findFirst({ where: { id: userId, directoryReviewer: true }, select: { id: true } })) {
      fail(403, 'TRADE_REVIEW_REQUIRED');
    }
    return userId;
  }

  @Get('batches')
  async batches(@Headers('authorization') auth: string | undefined) {
    await this.staff(auth);
    return { data: await this.db.tradeExplorerBatch.findMany({ select: batchSummary, orderBy: [{ state: 'asc' }, { createdAt: 'desc' }], take: 50 }) };
  }

  @Get('batches/:id')
  async batch(@Headers('authorization') auth: string | undefined, @Param('id') raw: string) {
    await this.staff(auth);
    const row = await this.db.tradeExplorerBatch.findUnique({ where: { id: parse(uuid, raw) } });
    if (!row) fail(404, 'TRADE_BATCH_UNAVAILABLE');
    return row;
  }

  @Post('batches')
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: fileLimit, files: 1, fields: 3, parts: 5, fieldSize: 8000 } }))
  async stage(@Headers('authorization') auth: string | undefined, @UploadedFile() file: Express.Multer.File | undefined,
    @Body('mapping') raw: unknown, @Body('licenseReference') rawLicense: unknown) {
    const submittedBy = await this.staff(auth);
    const licenseReference = parse(reference, rawLicense);
    const mapping = parse(z.record(z.string().regex(/^[A-Za-z][A-Za-z0-9]*$/), z.string().trim().min(1).max(120)),
      this.mapping(parse(z.string().min(2).max(8000), raw)));
    if (new Set(Object.values(mapping)).size !== Object.keys(mapping).length) fail(400, 'TRADE_IMPORT_INVALID_MAPPING');
    const sheet = await readImportFile(file, Object.entries(mapping).filter(([field]) => field.endsWith('Id')).map(([, header]) => header));
    const configured = Object.keys(mapping).length ? Object.entries(mapping) :
      sheet.headers.filter(header => columns.has(header)).map(header => [header, header]);
    const fields = configured.map(([field, header]) => [field, sheet.headers.indexOf(header)] as const);
    if (!fields.length || fields.some(([field, index]) => index < 0 || !columns.has(field))) fail(400, 'TRADE_IMPORT_INVALID_MAPPING');
    const rows = parse(rowsInput, sheet.rows.filter(cells => cells.some(cell => cell.trim())).map(cells =>
      Object.fromEntries(fields.flatMap(([field, index]) => cells[index].trim() ? [[field, cells[index].trim()]] : []))));
    if (new Set(rows.map(key)).size !== rows.length) fail(409, 'DUPLICATE_TRADE_ROWS');
    return directoryWrite(() => this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "User" WHERE id = ${submittedBy}::uuid FOR NO KEY UPDATE`;
      if (await tx.tradeExplorerBatch.count({ where: { submittedBy, state: 'pending' } }) >= 5) fail(429, 'TRADE_IMPORT_LIMIT');
      for (const row of rows) await this.check(tx, row);
      return tx.tradeExplorerBatch.create({ data: { submittedBy, licenseReference, rows }, select: batchSummary });
    }, { timeout: 20000 }));
  }

  private mapping(value: string): unknown {
    try { return JSON.parse(value); } catch { fail(400, 'TRADE_IMPORT_INVALID_MAPPING'); }
  }

  private async check(tx: Prisma.TransactionClient, row: Row, reviewer?: string) {
    const reporter = row.type === 'national' ? row.reporterCode : undefined;
    const start = date(row.type === 'national' ? row.periodStart : row.observedOn);
    const end = date(row.type === 'national' ? row.periodEnd : row.observedOn);
    const [countries, classification] = await Promise.all([
      tx.country.count({ where: { code: { in: [row.originCode, row.destinationCode] }, published: true } }),
      tx.productHsClassification.findFirst({ where: { productId: row.productId, hsCodeId: row.hsCodeId, confirmed: true,
        product: { published: true, reviewedAt: { not: null } },
        hsCode: { published: true, countryCode: reporter ?? { in: [row.originCode, row.destinationCode] },
          effectiveFrom: { lte: start }, OR: [{ effectiveUntil: null }, { effectiveUntil: { gte: end } }] },
      }, select: { productId: true } }),
    ]);
    if (countries !== 2 || !classification || end > new Date()) fail(400, 'TRADE_REFERENCE_UNAVAILABLE');
    if (row.type === 'national') {
      if (await tx.nationalTradeRecord.findUnique({ where: { identity: key(row) }, select: { id: true } })) fail(409, 'DUPLICATE_TRADE_ROWS');
      return;
    }
    const company = await tx.company.findFirst({ where: { id: row.companyId, published: true, suspendedAt: null,
      countryCode: row.companyRole === 'supplier' ? row.originCode : row.destinationCode,
      OR: [{ importBatchId: null }, { importBatch: { status: 'approved', allowPublication: true } }],
      organization: { commercialProfile: commercialRole(row.companyRole, true) },
    }, select: { organizationId: true } });
    if (!company) fail(400, 'TRADE_COMPANY_UNAVAILABLE');
    if (reviewer && await tx.membership.findFirst({ where: { userId: reviewer, organizationId: company.organizationId }, select: { userId: true } })) {
      fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
    }
    if (row.postId && !await tx.communityPost.findFirst({ where: { id: row.postId, organizationId: company.organizationId,
      kind: row.companyRole === 'supplier' ? 'offer' : undefined,
      published: true, hiddenAt: null, author: { communityConsent: { version: 'm3-local-v1', posting: true, contact: true } },
    }, select: { id: true } })) fail(400, 'TRADE_CONTACT_UNAVAILABLE');
    if (await tx.tradeEvidence.findFirst({ where: { companyId: row.companyId, productId: row.productId, originCode: row.originCode,
      destinationCode: row.destinationCode, observedOn: start, sourceReference: row.sourceReference }, select: { id: true } })) {
      fail(409, 'DUPLICATE_TRADE_ROWS');
    }
  }

  @Post('batches/:id/decision')
  async review(@Headers('authorization') auth: string | undefined, @Param('id') raw: string, @Body() body: unknown) {
    const reviewedBy = await this.staff(auth);
    const id = parse(uuid, raw);
    const { action } = parse(z.strictObject({ action: z.enum(['approve', 'reject', 'revoke']), licensed: z.literal(true).optional() })
      .refine(value => value.action !== 'approve' || value.licensed === true), body);
    return directoryWrite(() => this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "TradeExplorerBatch" WHERE id = ${id}::uuid FOR UPDATE`;
      const batch = await tx.tradeExplorerBatch.findUnique({ where: { id } });
      if (!batch) fail(404, 'TRADE_BATCH_UNAVAILABLE');
      if (batch.submittedBy === reviewedBy) fail(403, 'INDEPENDENT_REVIEW_REQUIRED');
      const now = new Date();
      if (action === 'revoke') {
        if (batch.state !== 'approved') fail(409, 'TRADE_BATCH_STALE');
        return tx.tradeExplorerBatch.update({ where: { id }, data: { state: 'revoked', revokedBy: reviewedBy, revokedAt: now }, select: batchSummary });
      }
      if (batch.state !== 'pending') fail(409, 'TRADE_BATCH_STALE');
      if (action === 'approve') {
        for (const row of parse(rowsInput, batch.rows)) {
          await this.check(tx, row, reviewedBy);
          if (row.type === 'national') {
            const { type, periodStart, periodEnd, ...data } = row;
            await tx.nationalTradeRecord.create({ data: { ...data, batchId: id, identity: key(row), reviewedBy, reviewedAt: now,
              periodStart: date(periodStart), periodEnd: date(periodEnd) } });
          } else {
            const { companyId, productId, originCode, destinationCode, source, sourceReference, hsCodeId, postId, companyRole } = row;
            await tx.tradeEvidence.create({ data: { companyId, productId, originCode, destinationCode, source, sourceReference,
              observedOn: date(row.observedOn), reviewedAt: now, explorerReviewer: reviewedBy, explorerHsCodeId: hsCodeId,
              explorerRole: companyRole, explorerPostId: postId, explorerBatchId: id } });
          }
        }
      }
      return tx.tradeExplorerBatch.update({ where: { id }, data: { state: action === 'approve' ? 'approved' : 'rejected',
        reviewedAt: now, reviewedBy }, select: batchSummary });
    }, { timeout: 20000 }));
  }

  @Put('countries/:code/region')
  async region(@Headers('authorization') auth: string | undefined, @Param('code') code: string, @Body() body: unknown) {
    await this.staff(auth);
    const { region } = parse(z.strictObject({ region: explorerRegion.nullable() }), body);
    const result = await this.db.country.updateMany({ where: { code: parse(explorerCountry, code), published: true }, data: { region } });
    if (!result.count) fail(404, 'TRADE_COUNTRY_UNAVAILABLE');
    return { region };
  }
}
