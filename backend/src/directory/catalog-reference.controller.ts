import { privateReviewEnabled } from '../config';
import { Body, Controller, Get, Headers, HttpCode, Param, Post, Query, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { z } from 'zod';
import { Database } from '../database';
import type { Prisma } from '../generated/prisma/client';
import { fail, parse, uuid } from '../identity/security';
import { fileLimit, readImportFile } from '../imports/import-file';
import { DirectoryAccess, directoryWrite } from './manage-directory.controller';
import { ReferenceImportGuard } from './reference-import.controller';

const categories = z.enum([
  'CAT-04', 'CAT-05', 'CAT-06', 'CAT-07', 'CAT-08', 'CAT-09', 'CAT-10', 'CAT-11', 'CAT-12',
  'CAT-13', 'CAT-14', 'CAT-15', 'CAT-17', 'CAT-18', 'CAT-19', 'CAT-20',
  'CAT-21', 'CAT-22', 'CAT-23', 'CAT-26', 'CAT-29', 'CAT-33', 'CAT-35',
]);
const scopeField = z.enum([
  'country', 'destination', 'region', 'product', 'service', 'equipment', 'port', 'airport',
  'permit', 'organizer', 'date', 'currency', 'carrier', 'source', 'temperature', 'language',
]);
const text = (length: number) => z.string().trim().min(1).max(length);
const normalize = (value: string) => value.normalize('NFKC').trim().toLowerCase().replace(/\s+/g, ' ');
const safeUrl = text(550).refine(value => {
  const url = URL.parse(value);
  return !!url && url.protocol === 'https:' && !url.username && !url.password && !url.search;
});
const scopeInput = z.partialRecord(scopeField, text(100)).transform(scope =>
  Object.fromEntries(Object.entries(scope).map(([key, value]) => [key, normalize(value)])));
const advisorScope = (scope: Record<string, string>) =>
  /^[a-z]{2}$/.test(scope.country ?? '') && !!scope.product && !!scope.service;
const date = z.iso.date().transform(value => new Date(value + 'T00:00:00.000Z'));
const today = () => new Date(new Date().toISOString().slice(0, 10) + 'T00:00:00.000Z');
const syntheticAllowed = () => process.env.NODE_ENV === 'test' && process.env.INDEX_FUNCTIONAL_TEST === '1';
const rowSchema = z.strictObject({
  categoryId: categories, slug: z.string().max(100).regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/),
  edition: text(80), titleEn: text(200), titleAr: text(200), summaryEn: text(2500), summaryAr: text(2500),
  scope: scopeInput, sourceTitle: text(200), sourceUrl: safeUrl, rightsReference: text(180),
  accessedOn: date, effectiveFrom: date, effectiveThrough: date, synthetic: z.boolean(),
}).refine(row => row.effectiveFrom <= row.effectiveThrough, { path: ['effectiveThrough'] })
  .refine(row => row.accessedOn <= today(), { path: ['accessedOn'] })
  .refine(row => !row.synthetic || syntheticAllowed(), { path: ['synthetic'] })
  .refine(row => row.categoryId !== 'CAT-19' || !!row.scope.country && !!row.scope.service, { path: ['scope'] })
  .refine(row => row.categoryId !== 'CAT-20' || advisorScope(row.scope), { path: ['scope'] })
  .refine(row => row.categoryId !== 'CAT-15' || z.iso.date().safeParse(row.scope.date).success, { path: ['scope', 'date'] });

const columns = [
  'categoryId', 'slug', 'edition', 'titleEn', 'titleAr', 'summaryEn', 'summaryAr', 'scope',
  'sourceTitle', 'sourceUrl', 'rightsReference', 'accessedOn', 'effectiveFrom', 'effectiveThrough', 'synthetic',
];
const pageInput = {
  after: uuid.optional(),
  limit: z.coerce.number().int().min(1).max(50).default(20),
};
const publicSelect = {
  id: true, titleEn: true, titleAr: true, summaryEn: true, summaryAr: true, scope: true,
  sourceTitle: true, sourceUrl: true, edition: true, accessedOn: true, effectiveFrom: true,
  effectiveThrough: true, reviewedAt: true, synthetic: true,
} satisfies Prisma.CatalogReferenceSelect;

function readScope(raw: string | undefined): Record<string, string> {
  if (!raw) return {};
  if (raw.length > 4096) fail(400, 'INVALID_INPUT');
  let value;
  try {
    value = JSON.parse(raw);
  } catch {
    fail(400, 'INVALID_INPUT');
  }
  return parse(scopeInput, value);
}

function parseCellJson(raw: string) {
  try { return JSON.parse(raw); } catch { return undefined; }
}

function page<T extends { id: string }>(rows: T[], limit: number) {
  const data = rows.slice(0, limit);
  return { data, nextCursor: rows.length > limit ? data[data.length - 1].id : null };
}

@Controller('catalog/references')
export class CatalogReferenceController {
  constructor(private readonly db: Database, private readonly access: DirectoryAccess) {}

  @Get()
  async browse(@Query() raw: unknown) {
    const input = parse(z.strictObject({ category: categories, scope: z.string().optional(), ...pageInput }), raw);
    const day = today();
    const scope = readScope(input.scope);
    if (input.category === 'CAT-20' && !advisorScope(scope)) return { data: [], nextCursor: null };
    if (input.category === 'CAT-15' && scope.date && !z.iso.date().safeParse(scope.date).success) {
      fail(400, 'INVALID_INPUT');
    }
    const rows = await this.db.catalogReference.findMany({
      where: {
        categoryId: input.category, category: { published: true }, status: 'approved',
        reviewedAt: { lte: new Date() }, effectiveFrom: { lte: day }, effectiveThrough: { gte: day },
        ...(syntheticAllowed() && input.category !== 'CAT-20' ? {} : { synthetic: false }),
        id: input.after ? { gt: input.after } : undefined,
        AND: Object.entries(scope).map(([key, value]) => ({ scope: { path: [key], equals: value } })),
      },
      orderBy: { id: 'asc' }, take: input.limit + 1, select: publicSelect,
    });
    return page(rows, input.limit);
  }

  private async editor(auth: string | undefined) {
    if (process.env.NODE_ENV === 'production' && !privateReviewEnabled()) fail(503, 'REFERENCE_IMPORT_LOCAL_ONLY');
    return this.access.reviewer(auth);
  }

  @Get('review')
  async reviewQueue(@Headers('authorization') auth: string | undefined, @Query() raw: unknown) {
    await this.editor(auth);
    const query = parse(z.strictObject({ category: categories.optional(),
      status: z.enum(['draft', 'approved', 'rejected', 'retired']).default('draft'), ...pageInput }), raw);
    return page(await this.db.catalogReference.findMany({
      where: { categoryId: query.category, status: query.status, id: query.after ? { gt: query.after } : undefined },
      orderBy: { id: 'asc' }, take: query.limit + 1,
    }), query.limit);
  }

  @Post('imports/:mode')
  @HttpCode(200)
  @UseGuards(ReferenceImportGuard)
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: fileLimit, files: 1, fields: 0, parts: 2 } }))
  async upload(@Headers('authorization') auth: string | undefined, @Param('mode') rawMode: string,
    @UploadedFile() file: Express.Multer.File | undefined) {
    const submittedById = await this.editor(auth);
    const mode = parse(z.enum(['preview', 'apply']), rawMode);
    const sheet = await readImportFile(file, ['edition']);
    if (sheet.headers.length !== columns.length || columns.some(column => !sheet.headers.includes(column))) {
      fail(400, 'REFERENCE_IMPORT_HEADERS');
    }
    return directoryWrite(() => this.db.$transaction(async tx => {
      const valid: z.output<typeof rowSchema>[] = [];
      const errors: { row: number; code: string; fields?: string[] }[] = [];
      const seen = new Set<string>();
      for (const [index, row] of sheet.rows.entries()) {
        if (row.every(cell => !cell.trim())) continue;
        const cells = Object.fromEntries(sheet.headers.map((header, offset) => [header, row[offset].trim()]));
        const parsed = rowSchema.safeParse({ ...cells, scope: parseCellJson(cells.scope),
          synthetic: cells.synthetic === 'true' ? true : cells.synthetic === 'false' ? false : null });
        if (!parsed.success) {
          errors.push({ row: index + 2, code: 'INVALID_REFERENCE_ROW',
            fields: [...new Set(parsed.error.issues.map(issue => issue.path.join('.')))] });
          continue;
        }
        const { categoryId, slug, edition } = parsed.data;
        const key = { categoryId, slug, edition };
        const identity = JSON.stringify(key);
        if (seen.has(identity) || await tx.catalogReference.findUnique({
          where: { categoryId_slug_edition: key }, select: { id: true },
        })) {
          errors.push({ row: index + 2, code: 'DUPLICATE_REFERENCE' });
        } else {
          seen.add(identity);
          valid.push(parsed.data);
        }
      }
      const imported = mode === 'apply' && errors.length === 0 && valid.length
        ? (await tx.catalogReference.createMany({ data: valid.map(row => ({ ...row, submittedById })) })).count : 0;
      return { mode, valid: valid.length, imported, errors };
    }, { timeout: 15000 }));
  }

  @Post(':id/review')
  @HttpCode(204)
  async review(@Headers('authorization') auth: string | undefined, @Param('id') rawId: string, @Body() raw: unknown) {
    const reviewedById = await this.editor(auth);
    const id = parse(uuid, rawId);
    const { decision } = parse(z.strictObject({ decision: z.enum(['approved', 'rejected', 'retired']) }), raw);
    await this.db.$transaction(async tx => {
      if (decision === 'approved') {
        const row = await tx.catalogReference.findFirst({
          where: { id, status: 'draft', submittedById: { not: reviewedById }, effectiveThrough: { gte: today() } },
          select: { categoryId: true, slug: true, synthetic: true, effectiveFrom: true, effectiveThrough: true },
        });
        if (!row) fail(409, 'REFERENCE_REVIEW_NOT_ELIGIBLE');
        await tx.$queryRaw`SELECT id FROM "service_categories" WHERE id = ${row.categoryId} FOR UPDATE`;
        if (await tx.catalogReference.count({ where: {
          categoryId: row.categoryId, slug: row.slug, synthetic: row.synthetic, status: 'approved',
          effectiveFrom: { lte: row.effectiveThrough }, effectiveThrough: { gte: row.effectiveFrom },
        } })) fail(409, 'OVERLAPPING_REFERENCE_EDITION');
      }
      const changed = await tx.catalogReference.updateMany({
        where: decision === 'retired'
          ? { id, status: 'approved' }
          : { id, status: 'draft', submittedById: { not: reviewedById } },
        data: decision === 'retired' ? { status: decision, retiredAt: new Date(), retiredById: reviewedById }
          : { status: decision, reviewedById, reviewedAt: new Date() },
      });
      if (changed.count !== 1) fail(409, 'REFERENCE_REVIEW_NOT_ELIGIBLE');
    });
  }
}
