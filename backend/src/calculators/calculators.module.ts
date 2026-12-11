import { Body, CanActivate, Controller, HttpCode, Injectable, Module, Param, Post, UseGuards } from '@nestjs/common';
import { z } from 'zod';
import { Database, DatabaseModule } from '../database';
import { DirectoryModule } from '../directory/directory.module';
import type { CalculatorKind } from '../generated/prisma/client';
import { fail, parse } from '../identity/security';
import {
  cbamRule, coldRule, dgRule, eligibilityRule, exact, freightRule, queries, scopeHash, tariffRule,
  vehicleCustomsRule,
} from './calculator-rules';
import type { Provider } from './calculator-rules';
import { CalculatorRuleImportController, syntheticCalculatorRulesAllowed } from './calculator-rule-import.controller';

const kindByProvider: Record<Provider, CalculatorKind> = {
  'vehicle-eligibility': 'vehicleEligibility', 'vehicle-customs': 'vehicleCustoms', customs: 'customs',
  'freight-cost': 'freight', 'landed-cost': 'customs', 'dangerous-goods': 'dangerousGoods', 'cold-chain': 'coldChain', cbam: 'cbam',
};
const unavailable = (reason: string) => ({ status: 'unavailable' as const, reason });

@Injectable()
class LocalCalculatorsGuard implements CanActivate {
  canActivate() {
    if (process.env.NODE_ENV === 'production') fail(503, 'CALCULATORS_LOCAL_ONLY');
    return true;
  }
}

@Injectable()
class CalculatorService {
  constructor(private readonly db: Database) {}

  private async lookup<S extends z.ZodType>(kind: CalculatorKind, asOf: string, scope: Record<string, unknown>, schema: S) {
    const day = new Date(asOf + 'T00:00:00.000Z');
    const now = new Date();
    const rows = await this.db.calculatorRule.findMany({ where: {
      kind, scopeHash: scopeHash(scope), effectiveFrom: { lte: day }, effectiveThrough: { gte: day },
      revokedAt: null, verifiedAt: { lte: now }, verifiedBy: { not: null }, accessedAt: { lte: now },
      ...(syntheticCalculatorRulesAllowed() ? {} : { synthetic: false }),
    }, take: 2 });
    if (rows.length !== 1) return unavailable(rows.length ? 'AMBIGUOUS_VERIFIED_RULES' : 'NO_VERIFIED_RULE');
    const row = rows[0];
    if (row.scope == null || typeof row.scope !== 'object' || Array.isArray(row.scope) ||
        scopeHash(row.scope) !== scopeHash(scope)) return unavailable('INVALID_RULE_SCOPE');
    const url = URL.parse(row.sourceUrl);
    if (!url || url.protocol !== 'https:' || url.username || url.password || url.search ||
        !row.sourceTitle.trim() || !row.sourceEdition.trim() || !row.rightsReference.trim() ||
        row.verifiedAt! < row.accessedAt) return unavailable('INVALID_SOURCE');
    const data = schema.safeParse(row.data);
    if (!data.success) return unavailable('UNSUPPORTED_VERIFIED_RULE');
    return { status: 'available' as const, data: data.data, source: {
      title: row.sourceTitle, url: url.href, edition: row.sourceEdition, version: row.version,
      effectiveFrom: row.effectiveFrom.toISOString().slice(0, 10),
      effectiveThrough: row.effectiveThrough.toISOString().slice(0, 10),
      accessedAt: row.accessedAt.toISOString(), verifiedAt: row.verifiedAt!.toISOString(),
    } };
  }

  async resolve(provider: Provider, raw: unknown) {
    switch (provider) {
      case 'vehicle-eligibility': {
        const { asOf, scope } = parse(queries[provider], raw);
        return this.lookup(kindByProvider[provider], asOf, scope, eligibilityRule);
      }
      case 'vehicle-customs': {
        const { asOf, scope } = parse(queries[provider], raw);
        return this.lookup(kindByProvider[provider], asOf, scope, vehicleCustomsRule);
      }
      case 'customs':
      case 'landed-cost': {
        const landed = provider === 'landed-cost' ? parse(queries['landed-cost'], raw) : null;
        const input = landed ?? parse(queries.customs, raw);
        const result = await this.lookup(kindByProvider[provider], input.asOf, input.scope, tariffRule);
        if (result.status === 'unavailable') return result;
        const value = exact(input.customsValue);
        const amount = (line: z.infer<typeof tariffRule>['duty'], duty?: ReturnType<typeof exact> | null) => {
          if (line.status === 'unknown') return null;
          if (line.status !== 'rated') return exact(0);
          const base = line.basis === 'customsValue' ? value : duty ? value.plus(duty) : null;
          return base?.times(exact(line.rate)) ?? null;
        };
        const duty = amount(result.data.duty);
        const taxes = amount(result.data.taxes, duty);
        const charges = {
          duty: { ...result.data.duty, amount: duty?.toFixed() ?? null },
          taxes: { ...result.data.taxes, amount: taxes?.toFixed() ?? null },
        };
        const breakdown = { ...result, data: { currency: input.scope.currency, customsValue: input.customsValue, ...charges } };
        if (duty == null || taxes == null) return { ...breakdown, status: 'partial', reason: 'MANDATORY_CHARGE_UNKNOWN' };
        if (!landed) return breakdown;
        const total = Object.values(landed.additional).reduce((sum, cost) => sum.plus(exact(cost)), exact(landed.invoice).plus(duty).plus(taxes));
        return { ...breakdown, data: { ...breakdown.data, invoice: landed.invoice, additional: landed.additional,
          total: total.toFixed(), assumption: 'ADDITIONAL_COSTS_EXCLUDE_INVOICE_INCLUSIONS' } };
      }
      case 'freight-cost': {
        const input = parse(queries[provider], raw);
        const result = await this.lookup(kindByProvider[provider], input.asOf, input.scope, freightRule);
        if (result.status === 'unavailable') return result;
        const basis = result.data.basis;
        const units = basis === 'flat' ? '1' : input[basis];
        if (units == null) return { ...unavailable('MISSING_RATE_BASIS_INPUT'), source: result.source, basis };
        const subtotal = exact(units).times(exact(result.data.amount));
        const minimum = exact(result.data.minimum ?? '0');
        return { ...result, data: { ...result.data, units: String(units),
          amount: (subtotal.gte(minimum) ? subtotal : minimum).toFixed(),
          rateAmount: result.data.amount, currency: input.scope.currency, classification: 'referenceEstimate' } };
      }
      case 'dangerous-goods': {
        const { asOf, scope } = parse(queries[provider], raw);
        const result = await this.lookup(kindByProvider[provider], asOf, scope, dgRule);
        return { ...result, review: 'needsSpecialistReview' };
      }
      case 'cold-chain': {
        const input = parse(queries[provider], raw);
        const min = exact(input.targetMinC), max = exact(input.targetMaxC);
        if (min.gt(max)) fail(400, 'INVALID_INPUT');
        const result = await this.lookup(kindByProvider[provider], input.asOf, input.scope, coldRule);
        if (result.status === 'unavailable') return result;
        return { ...result, data: { ...result.data, targetMinC: input.targetMinC, targetMaxC: input.targetMaxC, unit: 'C',
          rangeComparison: min.gte(exact(result.data.minC)) && max.lte(exact(result.data.maxC)) ? 'withinReference' : 'outsideReference' } };
      }
      case 'cbam': {
        const input = parse(queries[provider], raw);
        const result = await this.lookup(kindByProvider[provider], input.asOf, input.scope, cbamRule);
        if (result.status === 'unavailable') return result;
        return { ...result, status: 'partial', reason: 'CBAM_CHARGE_UNAVAILABLE', data: { ...result.data,
          tonnes: input.tonnes, embeddedEmissionsTco2e: exact(input.tonnes).times(exact(result.data.factor)).toFixed(),
          boundary: input.scope.boundary, method: input.scope.method, cnCode: input.scope.cnCode } };
      }
    }
  }
}

@Controller('calculators')
@UseGuards(LocalCalculatorsGuard)
class CalculatorsController {
  constructor(private readonly service: CalculatorService) {}

  @Post(':provider')
  @HttpCode(200)
  async resolve(@Param('provider') provider: string, @Body() body: unknown) {
    if (!Object.hasOwn(queries, provider)) fail(404, 'CALCULATOR_NOT_FOUND');
    const kind = provider as Provider;
    const result = await this.service.resolve(kind, body);
    return { ...result, provider: kind, precision: 'exact-decimal' };
  }
}

@Module({ imports: [DatabaseModule, DirectoryModule], controllers: [CalculatorsController, CalculatorRuleImportController], providers: [CalculatorService, LocalCalculatorsGuard] })
export class CalculatorsModule {}
