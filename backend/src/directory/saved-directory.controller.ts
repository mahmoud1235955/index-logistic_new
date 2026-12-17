import { Controller, Get, Delete, Put, Headers, Param, Query } from '@nestjs/common';
import { z } from 'zod';
import { Database } from '../database';
import { AuthService } from '../identity/auth.service';
import { fail, parse, uuid } from '../identity/security';
import { publicCompanyEligibility } from './public-company';

const kinds = z.enum(['company', 'product', 'follow']);
const display = { id: true, nameEn: true, nameAr: true } as const;

@Controller('me/directory-saves')
export class SavedDirectoryController {
  constructor(private readonly db: Database, private readonly auth: AuthService) {}

  @Get()
  async list(@Headers('authorization') auth: string | undefined, @Query('includeFollows') includeFollows?: unknown) {
    const userId = await this.auth.identify(auth);
    const follows = parse(z.literal('1').optional(), includeFollows) === '1';
    const rows = await this.db.savedDirectoryItem.findMany({
      where: { userId, ...(follows ? {} : { kind: { not: 'follow' } }) },
      orderBy: [{ createdAt: 'desc' }, { recordId: 'asc' }],
    });
    const ids = (...kinds: string[]) => rows.filter(row => kinds.includes(row.kind)).map(row => row.recordId);
    const [companies, products, profiles] = await Promise.all([
      this.db.company.findMany({ where: { ...publicCompanyEligibility, id: { in: ids('company', 'follow') } }, select: display }),
      this.db.product.findMany({ where: { published: true, id: { in: ids('product') } }, select: display }),
      this.db.publicBusinessProfile.findMany({ where: { id: { in: ids('company') },
        suspendedAt: null, country: { published: true } }, select: display }),
    ]);
    const eligible = new Map([
      ...[...companies, ...profiles].map(row => ['company:' + row.id, row] as const),
      ...companies.map(row => ['follow:' + row.id, row] as const),
      ...products.map(row => ['product:' + row.id, row] as const),
    ]);
    return { data: rows.flatMap(({kind, recordId}) => {
      const row = eligible.get(kind + ':' + recordId);
      return row ? [{ kind, ...row }] : [];
    }) };
  }

  @Put(':kind/:id')
  async save(@Headers('authorization') auth: string | undefined, @Param('kind') raw: string, @Param('id') id: string) {
    const userId = await this.auth.identify(auth);
    const kind = parse(kinds, raw), recordId = parse(uuid, id);
    return this.db.$transaction(async tx => {
      await tx.$queryRaw`SELECT id FROM "User" WHERE id = ${userId}::uuid FOR NO KEY UPDATE`;
      const record = kind !== 'product'
        ? await tx.company.findFirst({ where: { ...publicCompanyEligibility, id: recordId }, select: { id: true } })
        : await tx.product.findFirst({ where: { id: recordId, published: true }, select: { id: true } });
      if (!record && (kind !== 'company' || !await tx.publicBusinessProfile.findFirst({
        where: { id: recordId, suspendedAt: null, country: { published: true } }, select: { id: true },
      }))) fail(404, 'SAVED_RECORD_UNAVAILABLE');
      const key = { userId, kind, recordId };
      if (await tx.savedDirectoryItem.findUnique({ where: { userId_kind_recordId: key } })) return { saved: true };
      if (await tx.savedDirectoryItem.count({ where: { userId } }) >= 100) fail(409, 'SAVED_RECORD_LIMIT');
      await tx.savedDirectoryItem.create({ data: key });
      return { saved: true };
    });
  }

  @Delete(':kind/:id')
  async remove(@Headers('authorization') auth: string | undefined, @Param('kind') raw: string, @Param('id') id: string) {
    const userId = await this.auth.identify(auth);
    await this.db.savedDirectoryItem.deleteMany({ where: { userId, kind: parse(kinds, raw), recordId: parse(uuid, id) } });
    return { saved: false };
  }
}
