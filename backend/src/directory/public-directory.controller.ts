import { Controller, Get, Param, Query } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { z } from 'zod';
import { Database } from '../database';
import { fail, parse, uuid } from '../identity/security';
import type { Prisma } from '../generated/prisma/client';
import { countryCode, cursorLimit, search } from './directory-input';

const bilingual = { nameAr: true, nameEn: true } as const;
const countryFields = { code: true, ...bilingual } as const;
const productSummary = { id: true, ...bilingual } as const;
const importPublication = {
  OR: [{ importBatchId: null }, { importBatch: { status: 'approved', allowPublication: true } }],
} satisfies Prisma.CompanyWhereInput;
const publicCompany = {
  id: true, ...bilingual, activityAr: true, activityEn: true, source: true,
  reviewedAt: true, reviewStatus: true, publicReviewReference: true,
  country: { select: countryFields },
  branches: {
    where: { country: { published: true } }, orderBy: { branchKey: 'asc' },
    select: { id: true, ...bilingual, cityAr: true, cityEn: true, country: { select: countryFields } },
  },
  sectors: { select: { id: true }, orderBy: { id: 'asc' } },
  categories: { where: { published: true }, select: { id: true }, orderBy: { id: 'asc' } },
  products: { where: { published: true }, select: productSummary, orderBy: { id: 'asc' } },
} satisfies Prisma.CompanySelect;
const publicProduct = {
  ...productSummary, slug: true, reviewedAt: true, source: true,
  sectors: { select: { id: true }, orderBy: { id: 'asc' } },
  hsClassifications: {
    where: { confirmed: true, hsCode: { published: true, country: { published: true } } },
    select: { hsCode: { select: { code: true, system: true, edition: true, countryCode: true, effectiveFrom: true, effectiveUntil: true } } },
  },
} satisfies Prisma.ProductSelect;

function page<T extends { id: string }>(rows: T[], size: number) {
  return { data: rows.slice(0, size), nextCursor: rows.length > size ? rows[size - 1].id : null };
}

function textFilter(value: string) {
  return { contains: value.replace(/[\\%_]/g, '\\$&'), mode: 'insensitive' } as const;
}

@ApiTags('Directory')
@Controller('directory')
export class PublicDirectoryController {
  constructor(private readonly db: Database) {}

  @Get('companies')
  async companies(@Query() raw: unknown) {
    const { after, limit = 20, q, sector, country, category } = parse(search, raw);
    const match = q ? textFilter(q) : undefined;
    return page(await this.db.company.findMany({
      where: {
        id: after ? { gt: after } : undefined, published: true,
        AND: [importPublication],
        country: { published: true, code: country },
        sectors: sector ? { some: { id: sector } } : undefined,
        categories: category ? { some: { id: category, published: true } } : undefined,
        OR: match ? [
          { nameAr: match }, { nameEn: match }, { activityAr: match }, { activityEn: match },
          { products: { some: { published: true, OR: [{ nameAr: match }, { nameEn: match }] } } },
        ] : undefined,
      },
      orderBy: { id: 'asc' }, take: limit + 1, select: publicCompany,
    }), limit);
  }

  @Get('companies/:id')
  async company(@Param('id') id: string) {
    const row = await this.db.company.findFirst({
      where: { id: parse(uuid, id), published: true, country: { published: true }, ...importPublication },
      select: publicCompany,
    });
    if (!row) fail(404, 'COMPANY_NOT_FOUND');
    return row;
  }

  @Get('products')
  async products(@Query() raw: unknown) {
    const { after, limit = 20, q, sector } = parse(search.omit({ country: true, category: true }), raw);
    const match = q ? textFilter(q) : undefined;
    return page(await this.db.product.findMany({
      where: {
        published: true, id: after ? { gt: after } : undefined,
        sectors: sector ? { some: { id: sector } } : undefined,
        OR: match ? [
          { nameAr: match }, { nameEn: match }, { aliases: { has: q!.toLowerCase() } },
          { hsClassifications: { some: { confirmed: true, hsCode: { published: true, code: match, country: { published: true } } } } },
        ] : undefined,
      },
      orderBy: { id: 'asc' }, take: limit + 1, select: publicProduct,
    }), limit);
  }

  @Get('products/:id')
  async product(@Param('id') id: string) {
    const row = await this.db.product.findFirst({ where: { id: parse(uuid, id), published: true }, select: publicProduct });
    if (!row) fail(404, 'PRODUCT_NOT_FOUND');
    return row;
  }

  @Get('countries')
  async countries(@Query() raw: unknown) {
    const { after, limit = 20 } = parse(z.strictObject({ after: countryCode.optional(), limit: cursorLimit }), raw);
    const rows = await this.db.country.findMany({
      where: { published: true, code: after ? { gt: after } : undefined },
      orderBy: { code: 'asc' }, take: limit + 1, select: countryFields,
    });
    return { data: rows.slice(0, limit), nextCursor: rows.length > limit ? rows[limit - 1].code : null };
  }

  @Get('hs-codes')
  async hsCodes(@Query() raw: unknown) {
    const { after, limit = 20, country } = parse(search.omit({ q: true, sector: true, category: true }), raw);
    return page(await this.db.hsCode.findMany({
      where: { published: true, id: after ? { gt: after } : undefined, country: { published: true, code: country } },
      orderBy: { id: 'asc' }, take: limit + 1,
      select: { id: true, ...bilingual, code: true, system: true, edition: true, effectiveFrom: true, effectiveUntil: true, countryCode: true },
    }), limit);
  }
}
