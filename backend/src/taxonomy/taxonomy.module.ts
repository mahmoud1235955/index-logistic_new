import { BadRequestException, Controller, Get, Injectable, Module, Query, Req, Res } from '@nestjs/common';
import { ApiOperation, ApiQuery, ApiTags } from '@nestjs/swagger';
import type { Request, Response } from 'express';
import { Database, DatabaseModule } from '../database';
import { CategoryReader, listCategories } from './category-reader';

@Injectable()
class PrismaCategoryReader implements CategoryReader {
  constructor(private readonly database: Database) {}

  findPublished(after: string | undefined, take: number) {
    return this.database.serviceCategory.findMany({
      where: { published: true, id: after ? { gt: after } : undefined },
      orderBy: { id: 'asc' },
      select: { id: true, nameAr: true, nameEn: true },
      take,
    });
  }
}

@ApiTags('Taxonomy')
@Controller('catalog/categories')
class CategoryController {
  constructor(private readonly reader: CategoryReader, private readonly database: Database) {}

  @Get()
  @ApiOperation({ summary: 'List published service categories' })
  @ApiQuery({ name: 'limit', required: false, type: Number, example: 20 })
  @ApiQuery({ name: 'after', required: false, type: String, example: 'CAT-01' })
  list(
    @Query('limit') limit: unknown,
    @Query('after') after: unknown,
    @Query('include') include: unknown,
    @Req() request: Request,
    @Res({ passthrough: true }) response: Response,
  ) {
    if (limit !== undefined && (typeof limit !== 'string' || !/^(?:[1-9]|[12][0-9]|3[0-5])$/.test(limit))) {
      throw new BadRequestException({ errorCode: 'INVALID_LIMIT' });
    }
    if (after !== undefined && (typeof after !== 'string' || !/^CAT-(?:0[1-9]|[12][0-9]|3[0-5])$/.test(after))) {
      throw new BadRequestException({ errorCode: 'INVALID_CURSOR' });
    }
    const locale = request.acceptsLanguages('en', 'ar') === 'ar' ? 'ar' : 'en';
    response.vary('Accept-Language').setHeader('Content-Language', locale);
    const size = limit === undefined ? 20 : Number(limit);
    if (include === 'metadata') return this.metadata(size, after);
    if (include !== undefined) throw new BadRequestException({ errorCode: 'INVALID_INCLUDE' });
    return listCategories(this.reader, locale, size, after);
  }

  private async metadata(limit: number, after?: string) {
    const rows = await this.database.serviceCategory.findMany({
      where: { published: true, slug: { not: null }, id: after ? { gt: after } : undefined },
      orderBy: { id: 'asc' },
      take: limit + 1,
      omit: { published: true },
    });
    return { data: rows.slice(0, limit), nextCursor: rows.length > limit ? rows[limit - 1].id : null };
  }
}

@ApiTags('Taxonomy')
@Controller('catalog/sectors')
class SectorController {
  constructor(private readonly database: Database) {}

  @Get()
  async list() {
    return { data: await this.database.sector.findMany({ orderBy: { id: 'asc' } }) };
  }
}

@Module({
  imports: [DatabaseModule],
  controllers: [CategoryController, SectorController],
  providers: [{ provide: CategoryReader, useClass: PrismaCategoryReader }],
})
export class TaxonomyModule {}
