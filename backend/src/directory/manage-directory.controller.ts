import { Body, Controller, Delete, Get, Headers, HttpCode, Injectable, Param, Post, Put, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import type { Prisma } from '../generated/prisma/client';
import { Prisma as PrismaErrors } from '../generated/prisma/client';
import { Database } from '../database';
import { AuthService } from '../identity/auth.service';
import { fail, parse, uuid } from '../identity/security';
import { branchInput, companyInput, reviewInput, search, tradeInput } from './directory-input';

export async function directoryWrite<T>(operation: () => Promise<T>) {
  try {
    return await operation();
  } catch (error) {
    if (error instanceof PrismaErrors.PrismaClientKnownRequestError) {
      if (error.code === 'P2002') fail(409, 'DUPLICATE_RECORD');
      if (error.code === 'P2003' || error.code === 'P2014') fail(409, 'INVALID_RELATION');
      if (error.code === 'P2025' || error.code === 'P2018') fail(404, 'RECORD_NOT_FOUND');
    }
    throw error;
  }
}

@Injectable()
export class DirectoryAccess {
  constructor(private readonly db: Database, private readonly auth: AuthService) {}

  async reviewer(authorization: string | undefined, db: Prisma.TransactionClient = this.db) {
    const { userId: id } = await this.auth.identifyStaff(authorization);
    const user = await db.user.findUnique({ where: { id }, select: { directoryReviewer: true } });
    if (!user?.directoryReviewer) fail(403, 'DIRECTORY_REVIEW_REQUIRED');
    return id;
  }

  async member(db: Prisma.TransactionClient, userId: string, organizationId: string, write = false) {
    if (write) await db.$queryRaw`SELECT id FROM "Organization" WHERE id = ${organizationId}::uuid FOR UPDATE`;
    const membership = await db.membership.findUnique({
      where: { organizationId_userId: { organizationId, userId } }, select: { role: true },
    });
    if (!membership) fail(404, 'ORGANIZATION_NOT_FOUND');
    if (write && membership.role === 'member') fail(403, 'FORBIDDEN');
  }
}

const draft = {
  published: false, reviewStatus: 'unverified', reviewedAt: null, reviewedBy: null, publicReviewReference: null,
  revision: { increment: 1 },
} as const;

const links = (ids: string[]) => ids.map(id => ({ id }));
const normalize = (value: string) => value.normalize('NFKC').trim().toLowerCase().replace(/\s+/g, ' ');

@ApiTags('Directory management')
@ApiBearerAuth()
@Controller('organizations/:organizationId/directory/companies')
export class ManageDirectoryController {
  constructor(private readonly db: Database, private readonly auth: AuthService, private readonly access: DirectoryAccess) {}

  @Get()
  async list(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Query() input: unknown) {
    const organizationId = parse(uuid, organization);
    const userId = await this.auth.identify(auth);
    await this.access.member(this.db, userId, organizationId);
    const { after, limit = 20 } = parse(search.pick({ after: true, limit: true }), input);
    const rows = await this.db.company.findMany({
      where: { organizationId, id: after ? { gt: after } : undefined, organization: { memberships: { some: { userId } } } },
      orderBy: { id: 'asc' }, take: limit + 1,
    });
    return { data: rows.slice(0, limit), nextCursor: rows.length > limit ? rows[limit - 1].id : null };
  }

  @Get(':id')
  async detail(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Param('id') id: string) {
    const organizationId = parse(uuid, organization);
    const userId = await this.auth.identify(auth);
    await this.access.member(this.db, userId, organizationId);
    const row = await this.db.company.findFirst({
      where: { organizationId, id: parse(uuid, id), organization: { memberships: { some: { userId } } } },
      include: { branches: true, sectors: { select: { id: true } }, categories: { select: { id: true } }, products: { select: { id: true } } },
    });
    if (!row) fail(404, 'COMPANY_NOT_FOUND');
    return row;
  }

  @Post()
  async create(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Body() input: unknown) {
    const organizationId = parse(uuid, organization);
    const userId = await this.auth.identify(auth);
    const { sectorIds, categoryIds, productIds, registrationId, countryCode, ...fields } = parse(companyInput, input);
    return directoryWrite(() => this.db.$transaction(async tx => {
      await this.access.member(tx, userId, organizationId, true);
      return tx.company.create({ data: {
        ...fields, normalizedName: normalize(fields.nameEn),
        registrationId: registrationId ? normalize(registrationId) : null,
        country: { connect: { code: countryCode } },
        organization: { connect: { id: organizationId } },
        sectors: { connect: links(sectorIds) },
        categories: { connect: links(categoryIds) },
        products: { connect: links(productIds) },
      } });
    }));
  }

  @Put(':id')
  async update(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Param('id') id: string, @Body() input: unknown) {
    const { sectorIds, categoryIds, productIds, registrationId, countryCode, ...fields } = parse(companyInput, input);
    return this.withCompany(auth, organization, id, (tx, companyId) => tx.company.update({
      where: { id: companyId }, data: {
        ...fields, ...draft, normalizedName: normalize(fields.nameEn),
        registrationId: registrationId ? normalize(registrationId) : null,
        country: { connect: { code: countryCode } },
        sectors: { set: links(sectorIds) }, categories: { set: links(categoryIds) },
        products: { set: links(productIds) },
      },
    }));
  }

  @Delete(':id')
  @HttpCode(204)
  async remove(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Param('id') id: string) {
    await this.withCompany(auth, organization, id, (tx, companyId) => tx.company.delete({ where: { id: companyId } }));
  }

  @Post(':id/branches')
  async createBranch(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Param('id') id: string, @Body() input: unknown) {
    const fields = parse(branchInput, input);
    return this.withCompany(auth, organization, id, async (tx, companyId) => {
      const branch = await tx.branch.create({ data: { companyId, ...fields } });
      await tx.company.update({ where: { id: companyId }, data: draft });
      return branch;
    });
  }

  @Put(':id/branches/:branchId')
  async updateBranch(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Param('id') id: string, @Param('branchId') branchId: string, @Body() input: unknown) {
    const fields = parse(branchInput, input);
    return this.withCompany(auth, organization, id, async (tx, companyId) => {
      const branch = await tx.branch.update({ where: { id: parse(uuid, branchId), companyId }, data: fields });
      await tx.company.update({ where: { id: companyId }, data: draft });
      return branch;
    });
  }

  @Delete(':id/branches/:branchId')
  @HttpCode(204)
  async deleteBranch(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Param('id') id: string, @Param('branchId') branchId: string) {
    await this.withCompany(auth, organization, id, async (tx, companyId) => {
      await tx.branch.delete({ where: { id: parse(uuid, branchId), companyId } });
      await tx.company.update({ where: { id: companyId }, data: draft });
    });
  }

  @Get(':id/trade-evidence')
  async evidence(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Param('id') id: string, @Query() input: unknown) {
    const organizationId = parse(uuid, organization);
    const companyId = parse(uuid, id);
    const userId = await this.auth.identify(auth);
    const { after, limit = 20 } = parse(search.pick({ after: true, limit: true }), input);
    await this.access.member(this.db, userId, organizationId);
    if (!await this.db.company.findFirst({ where: { id: companyId, organizationId }, select: { id: true } })) {
      fail(404, 'COMPANY_NOT_FOUND');
    }
    const rows = await this.db.tradeEvidence.findMany({
      where: { companyId, id: after ? { gt: after } : undefined,
        company: { organizationId, organization: { memberships: { some: { userId } } } } },
      orderBy: { id: 'asc' }, take: limit + 1,
    });
    return { data: rows.slice(0, limit), nextCursor: rows.length > limit ? rows[limit - 1].id : null };
  }

  @Post(':id/trade-evidence')
  async createEvidence(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Param('id') id: string, @Body() input: unknown) {
    const fields = parse(tradeInput, input);
    return this.withCompany(auth, organization, id, (tx, companyId) => tx.tradeEvidence.create({ data: { ...fields, companyId } }));
  }

  @Put(':id/trade-evidence/:evidenceId')
  async updateEvidence(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Param('id') id: string, @Param('evidenceId') evidenceId: string, @Body() input: unknown) {
    const fields = parse(tradeInput, input);
    return this.withCompany(auth, organization, id, (tx, companyId) => tx.tradeEvidence.update({
      where: { id: parse(uuid, evidenceId), companyId }, data: { ...fields, reviewedAt: null },
    }));
  }

  @Delete(':id/trade-evidence/:evidenceId')
  @HttpCode(204)
  async deleteEvidence(@Headers('authorization') auth: string | undefined, @Param('organizationId') organization: string, @Param('id') id: string, @Param('evidenceId') evidenceId: string) {
    await this.withCompany(auth, organization, id, (tx, companyId) => tx.tradeEvidence.delete({
      where: { id: parse(uuid, evidenceId), companyId },
    }));
  }

  private async withCompany<T>(auth: string | undefined, organization: string, id: string, action: (tx: Prisma.TransactionClient, id: string) => Promise<T>) {
    const userId = await this.auth.identify(auth);
    const organizationId = parse(uuid, organization);
    const companyId = parse(uuid, id);
    return directoryWrite(() => this.db.$transaction(async tx => {
      await this.access.member(tx, userId, organizationId, true);
      const company = await tx.company.findFirst({ where: { id: companyId, organizationId },
        select: { importBatch: { select: { status: true } } } });
      if (!company) fail(404, 'COMPANY_NOT_FOUND');
      if (company.importBatch?.status === 'applied') fail(409, 'IMPORT_REVIEW_PENDING');
      return action(tx, companyId);
    }));
  }
}

@ApiTags('Directory review')
@ApiBearerAuth()
@Controller('directory/review/companies')
export class DirectoryReviewController {
  constructor(private readonly db: Database, private readonly access: DirectoryAccess) {}

  @Get(':id')
  async detail(@Headers('authorization') auth: string | undefined, @Param('id') id: string) {
    await this.access.reviewer(auth);
    const result = await this.db.company.findUnique({
      where: { id: parse(uuid, id) },
      include: { branches: true, sectors: { select: { id: true } }, categories: { select: { id: true } }, products: { select: { id: true } } },
    });
    if (!result) fail(404, 'COMPANY_NOT_FOUND');
    return result;
  }

  @Put(':id')
  async review(@Headers('authorization') auth: string | undefined, @Param('id') rawId: string, @Body() input: unknown) {
    const reviewedBy = await this.access.reviewer(auth);
    const id = parse(uuid, rawId);
    const { revision, ...review } = parse(reviewInput, input);
    const result = await this.db.company.updateMany({
      where: { id, revision, suspendedAt: review.published ? null : undefined,
        country: review.published ? { published: true } : undefined,
        OR: [{ importBatchId: null }, { importBatch: { status: 'approved', allowPublication: true } }] },
      data: { ...review, reviewedBy, reviewedAt: new Date(), revision: { increment: 1 } },
    });
    if (!result.count) fail(409, 'COMPANY_CHANGED_OR_UNPUBLISHABLE');
    return { id, revision: revision + 1 };
  }
}
