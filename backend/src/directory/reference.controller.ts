import { Body, Controller, Delete, Get, Headers, HttpCode, Param, Post, Put } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { Database } from '../database';
import { fail, parse, uuid } from '../identity/security';
import { classificationInput, countryCode, countryInput, hsInput, productInput, productUpdate } from './directory-input';
import { DirectoryAccess, directoryWrite } from './manage-directory.controller';

@ApiTags('Directory reference management')
@ApiBearerAuth()
@Controller('directory/reference')
export class ReferenceController {
  constructor(private readonly db: Database, private readonly access: DirectoryAccess) {}

  @Post('countries/:code')
  async createCountry(@Headers('authorization') auth: string | undefined, @Param('code') code: string, @Body() body: unknown) {
    await this.access.reviewer(auth);
    const data = { code: parse(countryCode, code), ...parse(countryInput, body) };
    return directoryWrite(() => this.db.country.create({ data }));
  }

  @Put('countries/:code')
  async updateCountry(@Headers('authorization') auth: string | undefined, @Param('code') code: string, @Body() body: unknown) {
    await this.access.reviewer(auth);
    const where = { code: parse(countryCode, code) };
    const data = parse(countryInput, body);
    return directoryWrite(() => this.db.country.update({ where, data }));
  }

  @Post('products')
  async createProduct(@Headers('authorization') auth: string | undefined, @Body() body: unknown) {
    await this.access.reviewer(auth);
    const { sectorIds, parentId, aliases, ...fields } = parse(productInput, body);
    return directoryWrite(() => this.db.product.create({
      data: {
        ...fields, aliases: [...new Set(aliases.map(alias => alias.toLowerCase()))],
        sectors: { connect: sectorIds.map(id => ({ id })) },
        parent: parentId ? { connect: { id: parentId } } : undefined,
      },
    }));
  }

  @Put('products/:id')
  async updateProduct(@Headers('authorization') auth: string | undefined, @Param('id') key: string, @Body() body: unknown) {
    await this.access.reviewer(auth);
    const id = parse(uuid, key);
    const { sectorIds, aliases, ...fields } = parse(productUpdate, body);
    return directoryWrite(() => this.db.product.update({
      where: { id },
      data: {
        ...fields, aliases: [...new Set(aliases.map(alias => alias.toLowerCase()))],
        sectors: { set: sectorIds.map(id => ({ id })) },
      },
    }));
  }

  @Post('hs-codes')
  async createHsCode(@Headers('authorization') auth: string | undefined, @Body() body: unknown) {
    await this.access.reviewer(auth);
    const fields = parse(hsInput, body);
    return directoryWrite(() => this.db.hsCode.create({
      data: { ...fields, system: fields.system.toUpperCase(), edition: fields.edition.toUpperCase() },
    }));
  }

  @Put('hs-codes/:id')
  async updateHsCode(@Headers('authorization') auth: string | undefined, @Param('id') key: string, @Body() body: unknown) {
    await this.access.reviewer(auth);
    const id = parse(uuid, key);
    const fields = parse(hsInput, body);
    return directoryWrite(() => this.db.hsCode.update({
      where: { id }, data: { ...fields, system: fields.system.toUpperCase(), edition: fields.edition.toUpperCase() },
    }));
  }

  @Put('products/:id/hs-codes/:hsId')
  async classify(@Headers('authorization') auth: string | undefined, @Param('id') product: string, @Param('hsId') code: string, @Body() body: unknown) {
    await this.access.reviewer(auth);
    const productId = parse(uuid, product);
    const hsCodeId = parse(uuid, code);
    const data = parse(classificationInput, body);
    return directoryWrite(() => this.db.productHsClassification.upsert({
      where: { productId_hsCodeId: { productId, hsCodeId } },
      create: { ...data, productId, hsCodeId }, update: data,
    }));
  }

  @Delete('products/:id/hs-codes/:hsId')
  @HttpCode(204)
  async unclassify(@Headers('authorization') auth: string | undefined, @Param('id') product: string, @Param('hsId') code: string) {
    await this.access.reviewer(auth);
    const productId = parse(uuid, product);
    const hsCodeId = parse(uuid, code);
    await directoryWrite(() => this.db.productHsClassification.delete({
      where: { productId_hsCodeId: { productId, hsCodeId } },
    }));
  }

  @Get(':kind/:key')
  async detail(@Headers('authorization') auth: string | undefined, @Param('kind') kind: string, @Param('key') key: string) {
    await this.access.reviewer(auth);
    const row = await this.read(kind, key);
    if (!row) fail(404, 'RECORD_NOT_FOUND');
    return row;
  }

  @Delete(':kind/:key')
  @HttpCode(204)
  async remove(@Headers('authorization') auth: string | undefined, @Param('kind') kind: string, @Param('key') key: string) {
    await this.access.reviewer(auth);
    switch (kind) {
      case 'countries':
        await directoryWrite(() => this.db.country.delete({ where: { code: parse(countryCode, key) } })); return;
      case 'products':
        await directoryWrite(() => this.db.product.delete({ where: { id: parse(uuid, key) } })); return;
      case 'hs-codes':
        await directoryWrite(() => this.db.hsCode.delete({ where: { id: parse(uuid, key) } })); return;
      default:
        fail(404, 'REFERENCE_KIND_NOT_FOUND');
    }
  }

  private async read(kind: string, key: string) {
    switch (kind) {
      case 'countries':
        return this.db.country.findUnique({ where: { code: parse(countryCode, key) } });
      case 'products':
        return this.db.product.findUnique({ where: { id: parse(uuid, key) }, include: { sectors: true, hsClassifications: true } });
      case 'hs-codes':
        return this.db.hsCode.findUnique({ where: { id: parse(uuid, key) } });
      default:
        fail(404, 'REFERENCE_KIND_NOT_FOUND');
    }
  }
}
