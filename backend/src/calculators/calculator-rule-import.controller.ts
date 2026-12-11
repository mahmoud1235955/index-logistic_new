import { Body, Controller, Get, Headers, HttpCode, Param, Post, Query, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { ApiBearerAuth, ApiConsumes, ApiTags } from '@nestjs/swagger';
import { z } from 'zod';
import { Database } from '../database';
import { Prisma } from '../generated/prisma/client';
import { DirectoryAccess, directoryWrite } from '../directory/manage-directory.controller';
import { ReferenceImportGuard } from '../directory/reference-import.controller';
import { fail, parse, uuid } from '../identity/security';
import { fileLimit, readImportFile } from '../imports/import-file';
import {
  cbamRule, coldRule, date, eligibilityRule, freightRule, queries, scopeHash, tariffRule, vehicleCustomsRule,
} from './calculator-rules';

const ruleSchemas = {
  vehicleEligibility: [queries['vehicle-eligibility'].shape.scope, eligibilityRule],
  vehicleCustoms: [queries['vehicle-customs'].shape.scope, vehicleCustomsRule],
  customs: [queries.customs.shape.scope, tariffRule],
  freight: [queries['freight-cost'].shape.scope, freightRule],
  coldChain: [queries['cold-chain'].shape.scope, coldRule],
  cbam: [queries.cbam.shape.scope, cbamRule],
} as const;
const kind = z.enum(['vehicleEligibility', 'vehicleCustoms', 'customs', 'freight', 'coldChain', 'cbam']);
const text = (limit: number) => z.string().trim().min(1).max(limit);
const asDate = date.transform(value => new Date(value + 'T00:00:00.000Z'));
const metadata = z.strictObject({
  kind,
  version: text(48),
  effectiveFrom: asDate,
  effectiveThrough: asDate,
  sourceTitle: text(180),
  sourceUrl: text(512).refine(value => {
    const url = URL.parse(value);
    return !!url && url.protocol === 'https:' && !url.username && !url.password && !url.search;
  }),
  sourceEdition: text(80),
  accessedOn: asDate,
  rightsReference: text(180),
  synthetic: z.enum(['true', 'false']).transform(value => value === 'true'),
}).refine(row => row.effectiveFrom <= row.effectiveThrough, { path: ['effectiveThrough'] })
  .refine(row => row.accessedOn <= new Date(), { path: ['accessedOn'] });

const headers = [
  'kind', 'version', 'effectiveFrom', 'effectiveThrough', 'sourceTitle', 'sourceUrl',
  'sourceEdition', 'accessedOn', 'rightsReference', 'synthetic', 'scope', 'data',
];
const fields = (error: z.ZodError, prefix?: string) => [...new Set(error.issues.map(issue =>
  [...(prefix ? [prefix] : []), ...issue.path].join('.')))];

function jsonCell(value: string): unknown {
  try { return JSON.parse(value); } catch { return undefined; }
}

export function parseCalculatorImportRow(cells: Record<string, string>) {
  const { scope, data, ...details } = cells;
  const parsed = metadata.safeParse(details);
  if (!parsed.success) return { fields: fields(parsed.error) };
  const [scopeSchema, dataSchema] = ruleSchemas[parsed.data.kind];
  const acceptedScope = scopeSchema.safeParse(jsonCell(scope));
  if (!acceptedScope.success) return { fields: fields(acceptedScope.error, 'scope') };
  const acceptedData = dataSchema.safeParse(jsonCell(data));
  if (!acceptedData.success) return { fields: fields(acceptedData.error, 'data') };
  const { accessedOn, ...record } = parsed.data;
  return { row: {
    ...record, accessedAt: accessedOn, scope: acceptedScope.data,
    scopeHash: scopeHash(acceptedScope.data), data: acceptedData.data,
  } };
}

export const syntheticCalculatorRulesAllowed = () =>
  process.env.NODE_ENV === 'test' && process.env.INDEX_FUNCTIONAL_TEST === '1';

@ApiTags('Calculator rule management')
@ApiBearerAuth()
@UseGuards(ReferenceImportGuard)
@Controller('calculators/rules')
export class CalculatorRuleImportController {
  constructor(private readonly db: Database, private readonly access: DirectoryAccess) {}

  @Get('review')
  async reviewQueue(@Query() raw: unknown) {
    const query = parse(z.strictObject({
      kind: kind.optional(), after: uuid.optional(),
      limit: z.coerce.number().int().min(1).max(50).default(20),
    }), raw);
    const rows = await this.db.calculatorRule.findMany({
      where: {
        submittedBy: { not: null }, verifiedAt: null, revokedAt: null,
        kind: query.kind, id: query.after ? { gt: query.after } : undefined,
      },
      orderBy: { id: 'asc' }, take: query.limit + 1,
    });
    const data = rows.slice(0, query.limit);
    return { data, nextCursor: rows.length > query.limit ? data[data.length - 1].id : null };
  }

  @Post('imports/:mode')
  @HttpCode(200)
  @ApiConsumes('multipart/form-data')
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: fileLimit, files: 1, fields: 0, parts: 2 } }))
  async import(@Headers('authorization') auth: string | undefined, @Param('mode') rawMode: string,
    @UploadedFile() file: Express.Multer.File | undefined) {
    const submittedBy = await this.access.reviewer(auth);
    const mode = parse(z.enum(['preview', 'apply']), rawMode);
    const sheet = await readImportFile(file, ['version', 'sourceEdition', 'scope', 'data']);
    if (sheet.headers.length !== headers.length || headers.some(header => !sheet.headers.includes(header))) {
      fail(400, 'CALCULATOR_IMPORT_HEADERS');
    }
    return directoryWrite(() => this.db.$transaction(async tx => {
      const errors: { row: number; code: string; fields?: string[] }[] = [];
      const rows: Prisma.CalculatorRuleCreateManyInput[] = [];
      const seen = new Set<string>();
      for (const [index, cells] of sheet.rows.entries()) {
        if (cells.every(cell => !cell.trim())) continue;
        const fields = Object.fromEntries(sheet.headers.map((header, offset) => [header, cells[offset].trim()]));
        const parsed = parseCalculatorImportRow(fields);
        if (!parsed.row) {
          errors.push({ row: index + 2, code: 'INVALID_CALCULATOR_RULE', fields: parsed.fields });
          continue;
        }
        const { kind, scopeHash, version, synthetic } = parsed.row;
        if (synthetic && !syntheticCalculatorRulesAllowed()) {
          errors.push({ row: index + 2, code: 'SYNTHETIC_CALCULATOR_RULE_NOT_ALLOWED' });
          continue;
        }
        const identity = JSON.stringify([kind, scopeHash, version]);
        if (seen.has(identity) || await tx.calculatorRule.findUnique({
          where: { kind_scopeHash_version: { kind, scopeHash, version } }, select: { id: true },
        })) {
          errors.push({ row: index + 2, code: 'DUPLICATE_CALCULATOR_RULE' });
          continue;
        }
        seen.add(identity);
        rows.push({ ...parsed.row, submittedBy });
      }
      const imported = mode === 'apply' && !errors.length && rows.length
        ? (await tx.calculatorRule.createMany({ data: rows })).count : 0;
      return { mode, valid: rows.length, imported, errors };
    }, { timeout: 15000 }));
  }

  @Post(':id/review')
  @HttpCode(204)
  async review(@Headers('authorization') auth: string | undefined, @Param('id') rawId: string, @Body() raw: unknown) {
    const verifiedBy = await this.access.reviewer(auth);
    const id = parse(uuid, rawId);
    const { decision } = parse(z.strictObject({ decision: z.enum(['approve', 'reject', 'revoke']) }), raw);
    await this.db.$transaction(async tx => {
      const row = await tx.calculatorRule.findFirst({
        where: { id, submittedBy: { not: null }, revokedAt: null },
        select: { kind: true, scopeHash: true, effectiveFrom: true, effectiveThrough: true,
          synthetic: true, submittedBy: true, accessedAt: true, verifiedAt: true },
      });
      const now = new Date();
      if (!row || row.submittedBy === verifiedBy) fail(409, 'INDEPENDENT_CALCULATOR_REVIEW_REQUIRED');
      if (decision === 'approve') {
        const today = new Date(now.toISOString().slice(0, 10) + 'T00:00:00.000Z');
        if (row.verifiedAt || row.accessedAt > now || row.effectiveThrough < today ||
          (row.synthetic && !syntheticCalculatorRulesAllowed())) fail(409, 'CALCULATOR_RULE_NOT_ELIGIBLE');
        const scopeKey = row.kind + ':' + row.scopeHash;
        await tx.$queryRaw`SELECT 1 FROM pg_advisory_xact_lock(hashtextextended(${scopeKey}, 0))`;
        if (await tx.calculatorRule.count({ where: {
          kind: row.kind, scopeHash: row.scopeHash, verifiedAt: { not: null }, revokedAt: null,
          effectiveFrom: { lte: row.effectiveThrough }, effectiveThrough: { gte: row.effectiveFrom },
        } })) fail(409, 'OVERLAPPING_VERIFIED_RULE');
      }
      const changed = await tx.calculatorRule.updateMany({
        where: { id, revokedAt: null, verifiedAt: decision === 'revoke' ? { not: null } : null },
        data: decision === 'approve' ? { verifiedBy, verifiedAt: now } : { revokedAt: now },
      });
      if (changed.count !== 1) fail(409, 'CALCULATOR_RULE_NOT_ELIGIBLE');
    });
  }
}
