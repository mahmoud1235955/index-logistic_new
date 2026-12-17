import { Controller, Get, Param, Query } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { z } from 'zod';
import { Database } from '../database';
import { fail, parse, uuid } from '../identity/security';
import type { Prisma } from '../generated/prisma/client';
import { SearchService } from '../search/search.module';
import { countryCode, cursorLimit, search } from './directory-input';
import { publicCompanyEligibility } from './public-company';

const bilingual = { nameAr: true, nameEn: true } as const;
const countryFields = { code: true, ...bilingual } as const;
const productSummary = { id: true, ...bilingual } as const;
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
  products: { where: { published: true }, select: { ...productSummary, source: true, reviewedAt: true }, orderBy: { id: 'asc' } },
} satisfies Prisma.CompanySelect;
const editorialCompany = {
  id: true, ...bilingual, activityAr: true, activityEn: true, website: true, approvedAt: true,
  country: { select: countryFields }, sectors: publicCompany.sectors, categories: publicCompany.categories,
  products: publicCompany.products,
} satisfies Prisma.PublicBusinessProfileSelect;

function editorialProjection({ approvedAt, ...profile }: Prisma.PublicBusinessProfileGetPayload<{ select: typeof editorialCompany }>) {
  return { ...profile, reviewedAt: approvedAt, reviewStatus: 'reviewed' as const,
    source: 'Index Logistics owner-approved public profile', publicReviewReference: null, branches: [] };
}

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

const rankedSearch = search.extend({ after: z.string().max(500).optional() });
const companySearch = rankedSearch.extend({ product: uuid.optional(), activity: z.string().trim().min(1).max(100).optional() });

@ApiTags('Directory')
@Controller('directory')
export class PublicDirectoryController {
  constructor(private readonly db: Database, private readonly index: SearchService) {}

  @Get('companies')
  async companies(@Query() raw: unknown) {
    const { after, limit = 20, q, sector, country, category, activity, product } = parse(companySearch, raw);
    const products = product ? { some: { id: product, published: true } } : undefined;
    const matchCategories = category ? { some: { id: category, published: true } } : undefined;
    const matchSectors = sector ? { some: { id: sector } } : undefined;
    const editorialWhere = {
      suspendedAt: null, country: { published: true, code: country },
      products, categories: matchCategories, sectors: matchSectors,
    } satisfies Prisma.PublicBusinessProfileWhereInput;
    const companyWhere = {
      ...publicCompanyEligibility, country: editorialWhere.country,
      products, categories: matchCategories, sectors: matchSectors,
    } satisfies Prisma.CompanyWhereInput;
    if (q || activity) {
      const { data, nextCursor } = await this.index.find({ type: 'company', q, sector, country, category, activity, after, limit: String(limit) });
      const id = { in: data.map(hit => hit.id) };
      const [rows, editorial] = await Promise.all([
        this.db.company.findMany({ where: { ...companyWhere, id }, select: publicCompany }),
        this.db.publicBusinessProfile.findMany({ where: { ...editorialWhere, id }, select: editorialCompany }),
      ]);
      const byId = new Map([...rows, ...editorial.map(editorialProjection)].map(row => [row.id, row]));
      return { data: data.flatMap(hit => byId.get(hit.id) ?? []), nextCursor };
    }
    const id = after ? { gt: parse(uuid, after) } : undefined;
    const orderBy = { id: 'asc' } as const;
    const [rows, editorial] = await Promise.all([
      this.db.company.findMany({ where: { ...companyWhere, id }, orderBy, take: limit + 1, select: publicCompany }),
      this.db.publicBusinessProfile.findMany({ where: { ...editorialWhere, id }, orderBy, take: limit + 1, select: editorialCompany }),
    ]);
    return page([...rows, ...editorial.map(editorialProjection)].sort((left, right) => left.id.localeCompare(right.id)), limit);
  }

  @Get('companies/:id')
  async company(@Param('id') rawId: string) {
    const id = parse(uuid, rawId);
    const row = await this.db.company.findFirst({ where: { ...publicCompanyEligibility, id }, select: publicCompany });
    if (row) return row;
    const profile = await this.db.publicBusinessProfile.findFirst({
      where: { id, suspendedAt: null, country: { published: true } }, select: editorialCompany,
    });
    if (!profile) fail(404, 'COMPANY_NOT_FOUND');
    return editorialProjection(profile);
  }

  @Get('products')
  async products(@Query() raw: unknown) {
    const { after, limit = 20, q, sector } = parse(rankedSearch.omit({ country: true, category: true }), raw);
    if (q) {
      const { data, nextCursor } = await this.index.find({ type: 'product', q, sector, after, limit: String(limit) });
      const rows = await this.db.product.findMany({
        where: { id: { in: data.map(hit => hit.id) }, published: true }, select: publicProduct,
      });
      const byId = new Map(rows.map(row => [row.id, row]));
      return { data: data.flatMap(hit => byId.get(hit.id) ?? []), nextCursor };
    }
    return page(await this.db.product.findMany({
      where: {
        published: true, id: after ? { gt: parse(uuid, after) } : undefined,
        sectors: sector ? { some: { id: sector } } : undefined,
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
