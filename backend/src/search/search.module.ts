import { Controller, Get, Injectable, Module, Query } from '@nestjs/common';
import { ApiTags } from '@nestjs/swagger';
import { createHash } from 'node:crypto';
import { z } from 'zod';
import { Database, DatabaseModule } from '../database';
import { Prisma } from '../generated/prisma/client';
import { fail, parse } from '../identity/security';
import { countryCode, cursorLimit } from '../directory/directory-input';

const entity = z.enum(['company', 'product', 'hsCode', 'category']);
const schema = z.strictObject({
  type: z.enum(['all', ...entity.options]).default('all'),
  q: z.string().trim().max(120).refine(value => !/\p{Cc}/u.test(value)).default(''),
  country: countryCode.optional(),
  sector: z.string().regex(/^SEC-0[1-8]$/).optional(),
  category: z.string().regex(/^CAT-(?:0[1-9]|[12][0-9]|3[0-5])$/).optional(),
  activity: z.string().trim().min(1).max(100).refine(value => !/\p{Cc}/u.test(value)).optional(),
  verification: z.enum(['reviewed', 'verified']).optional(),
  after: z.string().max(500).optional(),
  limit: cursorLimit,
});
const cursorSchema = z.strictObject({
  query: z.string(), rank: z.number().int().min(0).max(100000),
  type: entity, id: z.string().min(1).max(36),
});
type SearchInput = z.infer<typeof schema>;
type Entity = z.infer<typeof entity>;
export type SearchHit = {
  id: string; type: Entity; nameAr: string; nameEn: string;
  countryCode: string | null; verification: string | null;
  code: string | null; system: string | null; edition: string | null;
  rank: number;
};

const sql = Prisma.sql;
const empty = Prisma.empty;

function canonicalHsCode(query: string): string | null {
  const text = query.normalize('NFKC')
    .replace(/[٠-٩۰-۹]/gu, digit => String(digit.charCodeAt(0) - (digit >= '۰' ? 0x06f0 : 0x0660)))
    .replace(/٫/gu, '.').replace(/[‐‑‒–—]/gu, '-');
  return /^[0-9]{2}(?:[. -]?[0-9]{2}){0,5}$/.test(text)
    ? text.replace(/[. -]/g, '') : null;
}

function source(type: Entity, input: SearchInput, hsCode: string | null): Prisma.Sql {
  const { country, sector, category, verification, activity, q } = input;
  const countryColumn = type === 'company' || type === 'hsCode' ? sql`v."countryCode"` : sql`NULL::text`;
  const verificationColumn = type === 'company' ? sql`v."reviewStatus"::text` : sql`NULL::text`;
  const code = type === 'hsCode' ? sql`v.code` : sql`NULL::text`;
  const system = type === 'hsCode' ? sql`v.system` : sql`NULL::text`;
  const edition = type === 'hsCode' ? sql`v.edition` : sql`NULL::text`;
  const exactHs = type === 'hsCode' && hsCode ? sql`v.code = ${hsCode}` : sql`false`;
  const exactCode = type === 'category' ? sql`OR b5_normalize(v.id) = i.term` : empty;
  const rank = q ? sql`(
    CASE WHEN ${exactHs} THEN 25000
      WHEN i.term IN (b5_normalize(v."nameAr"), b5_normalize(v."nameEn")) ${exactCode} THEN 10000 ELSE 0 END
    + CASE WHEN v.search_vector @@ i.tokens THEN 1200 ELSE 0 END
    + CASE WHEN v.search_text LIKE '%' || i.term || '%' THEN 500 ELSE 0 END
    + round(400 * word_similarity(i.term, v.search_text))::int
    + round(500 * ts_rank_cd(v.search_vector, i.tokens, 32))::int
  )` : sql`0`;
  const productCode = type === 'product' && hsCode ? sql`OR v.id IN (
    SELECT link."productId" FROM "ProductHsClassification" link
    JOIN b5_hs_search hs ON hs.id = link."hsCodeId"
    WHERE link.confirmed AND hs.code = ${hsCode}
    ${country ? sql`AND hs."countryCode" = ${country}` : empty}
  )` : empty;
  const matchingDocument = type === 'company' && hsCode ? sql`false` : sql`(
    v.search_vector @@ i.tokens OR ${exactHs}
    OR (char_length(i.term) >= 3 AND (v.search_text LIKE '%' || i.term || '%' OR i.term <% v.search_text))
    ${productCode}
  )`;
  const matches = q ? sql`AND i.term <> '' AND ${matchingDocument}` : empty;
  let view: Prisma.Sql;
  let filters: Prisma.Sql;
  switch (type) {
    case 'company':
      view = sql`directory_company_search`;
      filters = sql`
        AND (v.editorial OR NOT EXISTS (SELECT 1 FROM "Company" c JOIN "CommercialProfile" profile ON profile."organizationId" = c."organizationId"
          WHERE c.id = v.id AND (profile.role = 'importer' OR profile."secondaryRole" = 'importer')))
        ${country ? sql`AND v."countryCode" = ${country}` : empty}
        ${verification ? sql`AND v."reviewStatus" = ${verification}::"CompanyVerification"` : empty}
        ${activity ? sql`AND i.activity <> '' AND v.activity LIKE '%' || i.activity || '%'` : empty}
        ${sector ? sql`AND EXISTS (SELECT 1 FROM "_CompanyToSector" m WHERE NOT v.editorial AND m."A" = v.id AND m."B" = ${sector} UNION ALL SELECT 1 FROM "_PublicBusinessProfileToSector" m WHERE v.editorial AND m."A" = v.id AND m."B" = ${sector})` : empty}
        ${category ? sql`AND EXISTS (SELECT 1 FROM service_categories c WHERE c.published AND c.id = ${category} AND (EXISTS (SELECT 1 FROM "_CompanyToServiceCategory" m WHERE NOT v.editorial AND m."A" = v.id AND m."B" = c.id) OR EXISTS (SELECT 1 FROM "_PublicBusinessProfileToServiceCategory" m WHERE v.editorial AND m."A" = v.id AND m."B" = c.id)))` : empty}
      `;
      break;
    case 'product':
      view = sql`b5_product_search`;
      filters = sql`
        ${sector ? sql`AND EXISTS (SELECT 1 FROM "_ProductToSector" m WHERE m."A" = v.id AND m."B" = ${sector})` : empty}
        ${country ? sql`AND EXISTS (SELECT 1 FROM "ProductHsClassification" link
          JOIN b5_hs_search hs ON hs.id = link."hsCodeId" WHERE link."productId" = v.id
          AND link.confirmed AND hs."countryCode" = ${country})` : empty}
      `;
      break;
    case 'hsCode':
      view = sql`b5_hs_search`;
      filters = sql`
        ${country ? sql`AND v."countryCode" = ${country}` : empty}
        ${sector ? sql`AND EXISTS (SELECT 1 FROM "ProductHsClassification" link
          JOIN b5_product_search p ON p.id = link."productId"
          JOIN "_ProductToSector" m ON m."A" = p.id WHERE link."hsCodeId" = v.id AND link.confirmed AND m."B" = ${sector})` : empty}
      `;
      break;
    case 'category':
      view = sql`b5_category_search`;
      filters = empty;
      break;
  }
  const columns = sql`v.id::text AS id, ${type}::text AS type, v."nameAr", v."nameEn",
    ${countryColumn} AS "countryCode", ${verificationColumn} AS verification,
    ${code} AS code, ${system} AS system, ${edition} AS edition`;
  const related = type === 'company' && q ? sql`
    UNION ALL
    SELECT ${columns}, 300 AS rank
    FROM (
      SELECT DISTINCT cp.company_id, cp.editorial FROM b5_product_search p
      JOIN (
        SELECT "A" AS company_id, "B" AS product_id, false AS editorial FROM "_CompanyToProduct"
        UNION ALL SELECT "B", "A", true FROM "_ProductToPublicBusinessProfile"
      ) cp ON cp.product_id = p.id CROSS JOIN input term
      WHERE ${hsCode ? sql`EXISTS (
        SELECT 1 FROM "ProductHsClassification" link
        JOIN b5_hs_search hs ON hs.id = link."hsCodeId"
        WHERE link."productId" = p.id AND link.confirmed AND hs.code = ${hsCode}
      )` : sql`term.term <> '' AND (p.search_vector @@ term.tokens OR
        (char_length(term.term) >= 3 AND p.search_text LIKE '%' || term.term || '%'))`}
    ) linked JOIN directory_company_search v ON v.id = linked.company_id AND v.editorial = linked.editorial CROSS JOIN input i
    WHERE NOT ${matchingDocument} ${filters}
  ` : empty;
  return sql`SELECT ${columns}, ${rank} AS rank
    FROM ${view} v CROSS JOIN input i WHERE true ${matches} ${filters} ${related}`;
}

@Injectable()
export class SearchService {
  private active = 0;

  constructor(private readonly db: Database) {}

  async find(raw: unknown) {
    const input = parse(schema, raw);
    const { type, q, activity, after, limit = 20, country, sector, category, verification } = input;
    const fingerprint = createHash('sha256').update(JSON.stringify([type, q, country, sector, category, verification, activity])).digest('hex');
    let cursor: z.infer<typeof cursorSchema> | undefined;
    if (after !== undefined) {
      try {
        if (!/^[A-Za-z0-9_-]+$/.test(after)) throw new Error('Invalid cursor');
        cursor = cursorSchema.parse(JSON.parse(Buffer.from(after, 'base64url').toString('utf8')));
        if (cursor.query !== fingerprint) throw new Error('Different search');
      } catch {
        fail(400, 'INVALID_SEARCH_CURSOR');
      }
    }
    const available = activity || verification || category ? ['company'] as const
      : country || sector ? ['company', 'product', 'hsCode'] as const : entity.options;
    const branches = available.filter(kind => type === 'all' || type === kind);
    if (!branches.length) return { data: [], nextCursor: null };
    const hsCode = canonicalHsCode(q);
    const queries = Prisma.join(branches.map(kind => source(kind, input, hsCode)), ' UNION ALL ');
    if (this.active >= 6) fail(429, 'SEARCH_BUSY');
    this.active++;
    const rows = await this.db.$queryRaw<SearchHit[]>`
      WITH input AS NOT MATERIALIZED (
        SELECT b5_normalize(${q}) AS term, b5_normalize(${activity ?? ''}) AS activity,
          plainto_tsquery('pg_catalog.english'::regconfig, b5_normalize(${q})) AS tokens
      ), hits AS (${queries})
      SELECT * FROM hits
      ${cursor ? sql`WHERE rank < ${cursor.rank} OR (
        rank = ${cursor.rank} AND (type COLLATE "C", id COLLATE "C") >
        (${cursor.type}::text COLLATE "C", ${cursor.id}::text COLLATE "C"))` : empty}
      ORDER BY rank DESC, type COLLATE "C", id COLLATE "C" LIMIT ${limit + 1}
    `.finally(() => this.active--);
    const data = rows.slice(0, limit);
    const tail = data.at(-1);
    const nextCursor = rows.length > limit && tail
      ? Buffer.from(JSON.stringify({ query: fingerprint, id: tail.id, type: tail.type, rank: tail.rank })).toString('base64url')
      : null;
    return { data, nextCursor };
  }
}

@ApiTags('Search')
@Controller('search')
class SearchController {
  constructor(private readonly search: SearchService) {}

  @Get()
  find(@Query() raw: unknown) {
    return this.search.find(raw);
  }
}

@Module({ imports: [DatabaseModule], controllers: [SearchController], providers: [SearchService], exports: [SearchService] })
export class SearchModule {}
