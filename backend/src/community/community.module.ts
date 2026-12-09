import { Body, CanActivate, Controller, Get, Headers, HttpCode, Injectable, Module, Param, Post, Put, Query, UseGuards } from '@nestjs/common';
import { z } from 'zod';
import { DatabaseModule } from '../database';
import { DirectoryModule } from '../directory/directory.module';
import { AuthService } from '../identity/auth.service';
import { IdentityModule } from '../identity/identity.module';
import { fail, parse, uuid } from '../identity/security';
import { CommunityService } from './community.service';
import { DisclosureController } from './disclosure.controller';

@Injectable()
class LocalCommunityGuard implements CanActivate {
  canActivate() {
    if (process.env.NODE_ENV === 'production') fail(503, 'COMMUNITY_LOCAL_ONLY');
    return true;
  }
}

@Controller('community')
@UseGuards(LocalCommunityGuard)
class CommunityController {
  constructor(private readonly service: CommunityService, private readonly auth: AuthService) {}

  @Get('posts')
  posts(@Query() query: unknown) { return this.service.posts(query); }

  @Get('consent')
  async consent(@Headers('authorization') auth: string | undefined) {
    return this.service.consent(await this.auth.identify(auth));
  }

  @Get('posts/:id/comments')
  async comments(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Query() query: unknown) {
    const input = parse(z.strictObject({ parent: uuid.optional(), after: uuid.optional() }), query);
    const viewer = auth === undefined ? undefined : await this.auth.identify(auth);
    return this.service.comments(parse(uuid, id), viewer, input.parent, input.after);
  }

  @Post('posts/:id/comments')
  async addComment(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    return this.service.addComment(await this.auth.identify(auth), parse(uuid, id), body);
  }

  @Post('comments/:id/withdraw')
  @HttpCode(204)
  async withdrawComment(@Headers('authorization') auth: string | undefined, @Param('id') id: string) {
    return this.service.withdrawComment(await this.auth.identify(auth), parse(uuid, id));
  }

  @Put('consent')
  async setConsent(@Headers('authorization') auth: string | undefined, @Body() body: unknown) {
    return this.service.setConsent(await this.auth.identify(auth), body);
  }

  @Post('posts')
  async create(@Headers('authorization') auth: string | undefined, @Body() body: unknown) {
    return this.service.create(await this.auth.identify(auth), body);
  }

  @Get('my-posts')
  async mine(@Headers('authorization') auth: string | undefined) {
    return { data: await this.service.myPosts(await this.auth.identify(auth)) };
  }

  @Get('organizations')
  async organizations(@Headers('authorization') auth: string | undefined) {
    return { data: await this.service.organizations(await this.auth.identify(auth)) };
  }

  @Get('supplier-organizations')
  async suppliers(@Headers('authorization') auth: string | undefined) {
    return { data: await this.service.supplierOrganizations(await this.auth.identify(auth)) };
  }

  @Get('importer-organizations')
  async importers(@Headers('authorization') auth: string | undefined) {
    return { data: await this.service.importerOrganizations(await this.auth.identify(auth)) };
  }

  @Post('posts/:id/withdraw')
  @HttpCode(204)
  async withdraw(@Headers('authorization') auth: string | undefined, @Param('id') id: string) {
    await this.service.withdraw(await this.auth.identify(auth), parse(uuid, id));
  }

  @Post('posts/:id/contact')
  async request(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    const input = parse(z.strictObject({ supplierOrganizationId: uuid.optional(), importerOrganizationId: uuid.optional() }).optional(), body);
    return this.service.request(await this.auth.identify(auth), parse(uuid, id), input?.supplierOrganizationId, input?.importerOrganizationId);
  }

  @Get('contacts')
  async contacts(@Headers('authorization') auth: string | undefined) {
    return { data: await this.service.contacts(await this.auth.identify(auth)) };
  }

  @Post('directory/companies/:id/contact')
  async companyContact(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    const input = parse(z.strictObject({ importerOrganizationId: uuid.optional() }), body);
    return this.service.requestCompany(await this.auth.identify(auth), parse(uuid, id), input.importerOrganizationId);
  }

  @Post('contacts/:id/purchase-requests')
  async purchaseRequest(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    return this.service.sendPurchaseRequest(await this.auth.identify(auth), parse(uuid, id), body);
  }

  @Post('contacts/:id/response')
  @HttpCode(200)
  async respond(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    return this.service.respond(await this.auth.identify(auth), parse(uuid, id), body);
  }

  @Get('contacts/:id/messages')
  async messages(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Query('before') before: unknown) {
    return this.service.messages(await this.auth.identify(auth), parse(uuid, id), before === undefined ? undefined : parse(uuid, before));
  }

  @Post('contacts/:id/messages')
  async send(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    return this.service.send(await this.auth.identify(auth), parse(uuid, id), body);
  }

  @Post('contacts/:id/block')
  @HttpCode(204)
  async block(@Headers('authorization') auth: string | undefined, @Param('id') id: string) {
    await this.service.block(await this.auth.identify(auth), parse(uuid, id));
  }

  @Post('reports')
  async report(@Headers('authorization') auth: string | undefined, @Body() body: unknown) {
    return this.service.report(await this.auth.identify(auth), body);
  }

  @Get('reports')
  async reports(@Headers('authorization') auth: string | undefined) {
    return { data: await this.service.myReports(await this.auth.identify(auth)) };
  }

  @Post('reports/:id/appeal')
  @HttpCode(200)
  async appeal(@Headers('authorization') auth: string | undefined, @Param('id') id: string) {
    return this.service.appeal(await this.auth.identify(auth), parse(uuid, id));
  }

  @Get('review/retention')
  async retentionQueue(@Headers('authorization') auth: string | undefined) {
    return { data: await this.service.retentionQueue((await this.auth.identifyStaff(auth, true)).userId) };
  }

  @Get('review/:mode')
  async queue(@Headers('authorization') auth: string | undefined, @Param('mode') mode: string) {
    return { data: await this.service.queue((await this.auth.identifyStaff(auth)).userId, this.isAppeal(mode)) };
  }

  @Get('review/:mode/:id')
  async evidence(@Headers('authorization') auth: string | undefined, @Param('mode') mode: string, @Param('id') id: string) {
    return this.service.evidence((await this.auth.identifyStaff(auth)).userId, parse(uuid, id), this.isAppeal(mode));
  }

  @Post('review/:id/decision')
  @HttpCode(200)
  async decision(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    return this.service.decision((await this.auth.identifyStaff(auth)).userId, parse(uuid, id), body);
  }

  @Post('review/:id/retention/:action')
  @HttpCode(200)
  async retention(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Param('action') action: string) {
    return this.service.reviewRetention((await this.auth.identifyStaff(auth, true)).userId, parse(uuid, id),
      parse(z.enum(['hold', 'release', 'purge']), action));
  }

  private isAppeal(mode: string) { return parse(z.enum(['reports', 'appeals']), mode) === 'appeals'; }
}

@Module({ imports: [DatabaseModule, IdentityModule, DirectoryModule], controllers: [CommunityController, DisclosureController],
  providers: [CommunityService, LocalCommunityGuard] })
export class CommunityModule {}
