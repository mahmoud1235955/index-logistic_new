import { privateReviewEnabled } from '../config';
import { Controller, Get, Injectable, Param, Query } from '@nestjs/common';
import { z } from 'zod';
import { Database } from '../database';
import { commercialRole } from '../community/commercial-chat';
import type { Prisma } from '../generated/prisma/client';
import { fail, parse, uuid } from '../identity/security';

export const explorerRegion = z.enum(['Africa', 'Asia', 'Europe', 'North America', 'South America', 'Oceania', 'Antarctica']);
export const explorerCountry = z.string().regex(/^[A-Z]{2}$/);
const direction = z.enum(['import', 'export']);
const forageProduct = z.enum(['alfalfa', 'maize', 'soybeanMeal']);
const forageNames = {
  alfalfa: ['Alfalfa', 'Lucerne', 'البرسيم', 'برسيم حجازي'],
  maize: ['Corn', 'Maize', 'Corn (maize)', 'الذرة', 'ذرة'],
  soybeanMeal: ['Soybean Meal', 'كسب الصويا', 'كسب فول الصويا'],
};
const queryInput = z.strictObject({
  forage: forageProduct.optional(),
  role: z.enum(['supplier', 'importer']).optional(),
  company: z.string().trim().min(1).max(100).optional(),
  sector: z.string().regex(/^SEC-0[1-8]$/).optional(),
  product: uuid.optional(),
  q: z.string().trim().max(100).optional(),
  hs: z.string().regex(/^\d{2,12}$/).optional(),
  partner: explorerCountry.optional(),
  year: z.coerce.number().int().min(1900).max(2100).optional(),
  activity: z.string().trim().min(1).max(100).optional(),
  verification: z.enum(['unverified', 'reviewed', 'verified']).optional(),
  after: z.string().max(36).optional(),
});
export const countrySelect = { code: true, nameAr: true, nameEn: true, region: true } as const;
type QueryInput = z.infer<typeof queryInput>;
const searchText = (value: string) => value.replace(/[\\%_]/g, '\\$&');
const pageSize = 20;
const page = <T>(rows: T[], key: (row: T) => string) => ({
  data: rows.slice(0, pageSize), nextCursor: rows.length > pageSize ? key(rows[pageSize - 1]) : null,
});

export function explorerAvailable() {
  if (process.env.NODE_ENV === 'production' && !privateReviewEnabled()) fail(503, 'TRADE_EXPLORER_UNAVAILABLE');
}

function productFilter(query: QueryInput): Prisma.ProductWhereInput {
  const term = query.q ? searchText(query.q) : undefined;
  return { published: true, reviewedAt: { not: null }, id: query.product,
    sectors: query.sector ? { some: { id: query.sector } } : undefined,
    OR: term ? [{ nameAr: { contains: term, mode: 'insensitive' } }, { nameEn: { contains: term, mode: 'insensitive' } }] : undefined,
    AND: query.forage ? [{ OR: [
      { nameAr: { in: forageNames[query.forage], mode: 'insensitive' } },
      { nameEn: { in: forageNames[query.forage], mode: 'insensitive' } },
    ] }] : undefined };
}

const yearStart = (year: number) => new Date(Date.UTC(year, 0, 1));
const productSelect = { id: true, nameAr: true, nameEn: true, sectors: { select: { id: true, nameAr: true, nameEn: true }, orderBy: { id: 'asc' } } } as const;
const hsSelect = { code: true, edition: true, system: true } as const;

@Injectable()
export class TradeExplorerService {
  constructor(private readonly db: Database) {}

  async countries(raw: unknown) {
    const { q, region, after, forage, flow } = parse(z.strictObject({
      forage: forageProduct.optional(), flow: direction.optional(),
      q: z.string().trim().max(100).optional(), region: explorerRegion.optional(), after: explorerCountry.optional(),
    }), raw);
    const term = q ? searchText(q) : undefined;
    const stats = forage && flow ? { some: { direction: flow, batch: { state: 'approved' as const },
        origin: { published: true }, destination: { published: true }, hsCode: { published: true },
        product: productFilter({ forage }) } } : undefined;
    const rows = await this.db.country.findMany({ where: { published: true, region, code: after ? { gt: after } : undefined,
      tradeStatsOrigin: flow === 'export' ? stats : undefined,
      tradeStatsDestination: flow === 'import' ? stats : undefined,
      OR: term ? [{ nameAr: { contains: term, mode: 'insensitive' } }, { nameEn: { contains: term, mode: 'insensitive' } },
        { code: { equals: q!.toUpperCase() } }] : undefined }, select: countrySelect, take: pageSize + 1, orderBy: { code: 'asc' } });
    return page(rows, row => row.code);
  }

  async dashboard(rawCountry: string, rawDirection: string, rawTab: string, raw: unknown) {
    const country = parse(explorerCountry, rawCountry);
    const flow = parse(direction, rawDirection);
    const tab = parse(z.enum(['products', 'partners', 'companies']), rawTab);
    const query = parse(queryInput, raw);
    if (!await this.db.country.findFirst({ where: { code: country, published: true }, select: { code: true } })) {
      fail(404, 'TRADE_COUNTRY_UNAVAILABLE');
    }
    if (tab === 'companies') return this.companies(country, flow, query);
    const where: Prisma.NationalTradeRecordWhereInput = {
      batch: { state: 'approved' },
      reporterCode: country, direction: flow,
      originCode: flow === 'import' ? query.partner : country,
      destinationCode: flow === 'export' ? query.partner : country,
      origin: { published: true }, destination: { published: true },
      product: productFilter(query),
      hsCode: { published: true, countryCode: country, code: query.hs ? { startsWith: query.hs } : undefined },
      periodStart: query.year ? { lt: yearStart(query.year + 1) } : undefined,
      periodEnd: query.year ? { gte: yearStart(query.year) } : undefined,
    };
    if (tab === 'partners') {
      const rows = await this.db.country.findMany({ where: { published: true,
        code: query.after ? { gt: parse(explorerCountry, query.after) } : undefined,
        ...(flow === 'import' ? { tradeStatsOrigin: { some: where } } : { tradeStatsDestination: { some: where } }),
      }, select: countrySelect, orderBy: { code: 'asc' }, take: pageSize + 1 });
      return page(rows, row => row.code);
    }
    const rows = await this.db.nationalTradeRecord.findMany({
      where: { ...where, id: query.after ? { gt: parse(uuid, query.after) } : undefined },
      select: { id: true, origin: { select: countrySelect }, destination: { select: countrySelect },
        product: { select: productSelect }, hsCode: { select: hsSelect }, periodStart: true, periodEnd: true,
        value: true, currency: true, quantity: true, unit: true, source: true, reviewedAt: true },
      orderBy: { id: 'asc' }, take: pageSize + 1,
    });
    return page(rows, row => row.id);
  }

  private async companies(country: string, flow: z.infer<typeof direction>, query: QueryInput) {
    const visibleIdentity = { commercialProfile: { role: 'supplier', secondaryRole: null } } satisfies Prisma.OrganizationWhereInput;
    const identityFilter = query.activity != null || query.verification != null || query.company != null;
    const companyFilters: Prisma.CompanyWhereInput[] = [];
    if (query.activity) {
      const activity = { contains: searchText(query.activity), mode: 'insensitive' } as const;
      companyFilters.push({ OR: [{ activityAr: activity }, { activityEn: activity }] });
    }
    if (query.company) {
      const name = { contains: searchText(query.company), mode: 'insensitive' } as const;
      companyFilters.push({ OR: [{ nameAr: name }, { nameEn: name }] });
    }
    const rows = await this.db.tradeEvidence.findMany({ where: {
      id: query.after ? { gt: parse(uuid, query.after) } : undefined,
      originCode: flow === 'import' ? query.partner : country,
      destinationCode: flow === 'export' ? query.partner : country,
      origin: { published: true }, destination: { published: true }, reviewedAt: { not: null }, explorerReviewer: { not: null },
      explorerBatch: { state: 'approved' },
      explorerRole: query.role,
      observedOn: query.year ? { gte: yearStart(query.year), lt: yearStart(query.year + 1) } : undefined,
      product: productFilter(query),
      explorerHsCode: { published: true, code: query.hs ? { startsWith: query.hs } : undefined },
      company: { published: true, suspendedAt: null, reviewStatus: query.verification, country: { published: true },
        OR: [{ importBatchId: null }, { importBatch: { status: 'approved', allowPublication: true } }],
        organization: identityFilter ? visibleIdentity : undefined,
        AND: companyFilters,
      },
      OR: [
        { explorerRole: 'supplier', company: { countryCode: flow === 'export' ? country : query.partner,
          organization: { commercialProfile: commercialRole('supplier', true) } } },
        ...(identityFilter ? [] : [{ explorerRole: 'importer' as const, company: { countryCode: flow === 'import' ? country : query.partner,
          organization: { commercialProfile: commercialRole('importer', true) } } }]),
      ],
    }, orderBy: { id: 'asc' }, take: pageSize + 1, select: {
      id: true, originCode: true, destinationCode: true, explorerRole: true, explorerPostId: true, observedOn: true, source: true,
      explorerHsCode: { select: hsSelect }, product: { select: productSelect },
      company: { select: { id: true, nameAr: true, nameEn: true, countryCode: true, reviewStatus: true,
        organizationId: true, organization: { select: { commercialProfile: { select: { role: true, secondaryRole: true } } } } } },
    } });
    const valid = rows.filter(row => row.company.countryCode === (row.explorerRole === 'importer' ? row.destinationCode : row.originCode));
    const posts = await this.db.communityPost.findMany({ where: {
      id: { in: valid.flatMap(row => row.explorerPostId ? [row.explorerPostId] : []) },
      published: true, hiddenAt: null, OR: [{ expiresAt: null }, { expiresAt: { gt: new Date() } }],
      author: { communityConsent: { version: 'm3-local-v1', posting: true, contact: true } },
    }, select: { id: true, organizationId: true, kind: true } });
    const byPost = new Map(posts.map(post => [post.id, post]));
    return {
      data: rows.slice(0, pageSize).filter(row => valid.includes(row)).map(row => {
        const profile = row.company.organization.commercialProfile;
        const protectedIdentity = row.explorerRole === 'importer' || profile?.role === 'importer' || profile?.secondaryRole === 'importer';
        const post = row.explorerPostId ? byPost.get(row.explorerPostId) : undefined;
        const canContact = post && post.organizationId === row.company.organizationId &&
          (row.explorerRole === 'importer' || (!protectedIdentity && post.kind === 'offer'));
        return {
          role: row.explorerRole, countryCode: row.company.countryCode, product: row.product, hsCode: row.explorerHsCode,
          protectedImporter: protectedIdentity,
          communityPostId: canContact ? post.id : undefined,
          company: protectedIdentity ? undefined : { id: row.company.id, nameAr: row.company.nameAr, nameEn: row.company.nameEn,
            verification: row.company.reviewStatus },
          observedOn: protectedIdentity ? undefined : row.observedOn,
          source: protectedIdentity ? undefined : row.source,
        };
      }),
      nextCursor: rows.length > pageSize ? rows[pageSize - 1].id : null,
    };
  }
}

@Controller('trade-explorer')
export class TradeExplorerController {
  constructor(private readonly explorer: TradeExplorerService) {}

  @Get('countries')
  countries(@Query() query: unknown) {
    explorerAvailable();
    return this.explorer.countries(query);
  }

  @Get('countries/:country/:direction/:tab')
  dashboard(@Param('country') country: string, @Param('direction') direction: string,
    @Param('tab') tab: string, @Query() query: unknown) {
    explorerAvailable();
    return this.explorer.dashboard(country, direction, tab, query);
  }
}
