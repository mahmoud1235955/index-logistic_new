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
  constructor(private readonly reader: CategoryReader) {}

  @Get()
  @ApiOperation({ summary: 'List published service categories' })
  @ApiQuery({ name: 'limit', required: false, type: Number, example: 20 })
  @ApiQuery({ name: 'after', required: false, type: String, example: 'CAT-01' })
  list(
    @Query('limit') limit: unknown,
    @Query('after') after: unknown,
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
    return listCategories(this.reader, locale, limit === undefined ? 20 : Number(limit), after);
  }
}

@Module({
  imports: [DatabaseModule],
  controllers: [CategoryController],
  providers: [{ provide: CategoryReader, useClass: PrismaCategoryReader }],
})
export class TaxonomyModule {}
