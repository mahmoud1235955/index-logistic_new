import { privateReviewEnabled } from '../config';
import { CanActivate, Controller, ExecutionContext, HttpCode, Injectable, Param, Post, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { ApiBearerAuth, ApiBody, ApiConsumes, ApiParam, ApiTags } from '@nestjs/swagger';
import type { Request } from 'express';
import { z } from 'zod';
import { Database } from '../database';
import type { Prisma } from '../generated/prisma/client';
import { fail, parse } from '../identity/security';
import { fileLimit, readImportFile } from '../imports/import-file';
import { classificationInput, hsInput, hsKeyInput, productInput } from './directory-input';
import { DirectoryAccess, directoryWrite } from './manage-directory.controller';

const kinds = z.enum(['products', 'hs-codes', 'classifications']);
const modes = z.enum(['preview', 'apply']);
const hsKeyColumns = ['system', 'edition', 'countryCode', 'code', 'effectiveFrom'];
const headers = {
  products: ['slug', 'nameAr', 'nameEn', 'aliases', 'sectorIds', 'source', 'sourceReference'],
  'hs-codes': [...hsKeyColumns, 'effectiveUntil', 'nameAr', 'nameEn', 'source', 'sourceReference'],
  classifications: ['productSlug', ...hsKeyColumns, 'sourceReference'],
};
const list = (value: string) => value ? value.split('|').map(entry => entry.trim()) : [];
type PreparedRow = { write: () => Promise<unknown> } | { error: string; fields?: string[] };

@Injectable()
export class ReferenceImportGuard implements CanActivate {
  constructor(private readonly access: DirectoryAccess) {}

  async canActivate(context: ExecutionContext) {
    if (process.env.NODE_ENV === 'production' && !privateReviewEnabled()) fail(503, 'REFERENCE_IMPORT_LOCAL_ONLY');
    await this.access.reviewer(context.switchToHttp().getRequest<Request>().headers.authorization);
    return true;
  }
}

@ApiTags('Directory reference management')
@ApiBearerAuth()
@UseGuards(ReferenceImportGuard)
@Controller('directory/reference/imports')
export class ReferenceImportController {
  constructor(private readonly db: Database) {}

  @Post(':kind/:mode')
  @HttpCode(200)
  @ApiConsumes('multipart/form-data')
  @ApiParam({ name: 'kind', enum: kinds.options })
  @ApiParam({ name: 'mode', enum: modes.options })
  @ApiBody({ schema: { type: 'object', required: ['file'], properties: { file: { type: 'string', format: 'binary' } } } })
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: fileLimit, files: 1, fields: 0, parts: 2 } }))
  async import(@Param('kind') rawKind: string, @Param('mode') rawMode: string,
    @UploadedFile() file: Express.Multer.File | undefined) {
    return directoryWrite(() => this.db.$transaction(tx => this.process(tx, rawKind, rawMode, file), { timeout: 15000 }));
  }

  async process(tx: Prisma.TransactionClient, rawKind: string, rawMode: string, file: Express.Multer.File | undefined) {
    const kind = parse(kinds, rawKind);
    const mode = parse(modes, rawMode);
    const input = await readImportFile(file, kind === 'products' ? [] : ['code']);
    if (input.headers.length !== headers[kind].length ||
        headers[kind].some(header => !input.headers.includes(header))) fail(400, 'REFERENCE_IMPORT_HEADERS');

    const errors: { row: number; code: string; fields?: string[] }[] = [];
    const writes: (() => Promise<unknown>)[] = [];
    const seen = new Set<string>();
    for (const [index, cells] of input.rows.entries()) {
      if (cells.every(cell => !cell.trim())) continue;
      const row = index + 2;
      const values = Object.fromEntries(input.headers.map((header, i) => [header, cells[i].trim()]));
      const result = await this.prepare(tx, kind, values, seen);
      if ('error' in result) errors.push({ row, code: result.error, fields: result.fields });
      else writes.push(result.write);
    }
    if (mode === 'apply' && errors.length === 0) {
      for (const write of writes) await write();
    }
    return { mode, valid: writes.length, imported: mode === 'apply' && !errors.length ? writes.length : 0, errors };
  }

  private async prepare(tx: Prisma.TransactionClient, kind: z.infer<typeof kinds>,
    values: Record<string, string>, seen: Set<string>): Promise<PreparedRow> {
    if (kind === 'products') {
      const parsed = productInput.safeParse({
        ...values, aliases: [...new Set(list(values.aliases).map(alias => alias.toLowerCase()))],
        sectorIds: list(values.sectorIds), published: false, reviewedAt: null,
      });
      if (!parsed.success) return this.invalid(parsed.error);
      const { slug, sectorIds, ...data } = parsed.data;
      if (this.duplicate(seen, slug) || await tx.product.findUnique({ where: { slug }, select: { id: true } })) {
        return { error: 'DUPLICATE_PRODUCT' };
      }
      if (await tx.sector.count({ where: { id: { in: sectorIds } } }) !== sectorIds.length) {
        return { error: 'UNKNOWN_SECTOR' };
      }
      return { write: () => tx.product.create({ data: { ...data, slug, sectors: { connect: sectorIds.map(id => ({ id })) } } }) };
    }

    const { system, edition, countryCode, code, effectiveFrom } = values;
    const keyInput = { system: system.toUpperCase(), edition: edition.toUpperCase(), countryCode, code, effectiveFrom };
    if (kind === 'hs-codes') {
      const parsed = hsInput.safeParse({ ...values, ...keyInput, effectiveUntil: values.effectiveUntil || null, published: false });
      if (!parsed.success) return this.invalid(parsed.error);
      const key = { ...keyInput, effectiveFrom: parsed.data.effectiveFrom };
      if (this.duplicate(seen, JSON.stringify(key)) || await tx.hsCode.findUnique({
        where: { system_edition_countryCode_code_effectiveFrom: key }, select: { id: true },
      })) return { error: 'DUPLICATE_HS_CODE' };
      if (!await tx.country.findUnique({ where: { code: countryCode }, select: { code: true } })) {
        return { error: 'UNKNOWN_COUNTRY' };
      }
      return { write: () => tx.hsCode.create({ data: parsed.data }) };
    }

    const parsedKey = hsKeyInput.safeParse(keyInput);
    if (!parsedKey.success) return this.invalid(parsedKey.error);
    const parsed = classificationInput.safeParse({ sourceReference: values.sourceReference, confirmed: false, reviewedAt: null });
    if (!parsed.success) return this.invalid(parsed.error);
    if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(values.productSlug) || values.productSlug.length > 120) {
      return { error: 'INVALID_REFERENCE_ROW', fields: ['productSlug'] };
    }
    const product = await tx.product.findUnique({ where: { slug: values.productSlug }, select: { id: true } });
    const hs = await tx.hsCode.findUnique({
      where: { system_edition_countryCode_code_effectiveFrom: parsedKey.data }, select: { id: true },
    });
    if (!product || !hs) return { error: 'UNKNOWN_CLASSIFICATION_REFERENCE' };
    const key = { productId: product.id, hsCodeId: hs.id };
    if (this.duplicate(seen, JSON.stringify(key)) || await tx.productHsClassification.findUnique({
      where: { productId_hsCodeId: key }, select: { productId: true },
    })) return { error: 'DUPLICATE_CLASSIFICATION' };
    return { write: () => tx.productHsClassification.create({ data: { ...key, ...parsed.data } }) };
  }

  private invalid(error: z.ZodError) {
    return { error: 'INVALID_REFERENCE_ROW', fields: [...new Set(error.issues.flatMap(issue => issue.path.map(String)))] };
  }

  private duplicate(seen: Set<string>, key: string) {
    if (seen.has(key)) return true;
    seen.add(key);
    return false;
  }
}
