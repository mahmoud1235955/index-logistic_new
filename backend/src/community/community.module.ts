import { commercialWorkflowsEnabled } from '../config';
import { Body, CanActivate, Controller, ExecutionContext, Get, Header, Headers, HttpCode, Injectable, Module, Param, Post, Put, Query, StreamableFile, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { uploadLimit } from './attachment-validation';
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
    if (!commercialWorkflowsEnabled()) fail(503, 'COMMUNITY_LOCAL_ONLY');
    return true;
  }
}

@Injectable()
class CommunityUploadGuard implements CanActivate {
  private readonly active = new Set<string>();
  private readonly nextAttempt = new Map<string, number>();

  constructor(private readonly auth: AuthService) {}

  async canActivate(context: ExecutionContext) {
    if (process.env.NODE_ENV === 'production') fail(503, 'ATTACHMENTS_UNAVAILABLE');
    const request = context.switchToHttp();
    const actor = await this.auth.identify(request.getRequest().headers.authorization);
    if (this.active.size >= 4 || this.active.has(actor)) fail(429, 'ATTACHMENT_RATE_LIMIT');
    const now = Date.now();
    for (const [user, until] of this.nextAttempt) if (until <= now) this.nextAttempt.delete(user);
    if (this.nextAttempt.has(actor) || this.nextAttempt.size >= 256) fail(429, 'ATTACHMENT_RATE_LIMIT');
    this.nextAttempt.set(actor, now + 3_000);
    this.active.add(actor);
    request.getResponse().once('close', () => this.active.delete(actor));
    return true;
  }
}

@Controller('community')
@UseGuards(LocalCommunityGuard)
class CommunityController {
  constructor(private readonly service: CommunityService, private readonly auth: AuthService) {}

  @Get(':scope/:id/attachments')
  @Header('Cache-Control', 'private, no-store')
  async attachments(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Param('scope') scope: string) {
    return this.service.listAttachments(auth === undefined ? undefined : await this.auth.identify(auth),
      parse(z.enum(['posts', 'contacts']), scope), parse(uuid, id));
  }

  @Post(':scope/:id/attachments')
  @UseGuards(CommunityUploadGuard)
  @UseInterceptors(FileInterceptor('file', { limits: { fileSize: uploadLimit, files: 1, fields: 0, parts: 2 } }))
  async upload(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Param('scope') scope: string,
    @UploadedFile() file?: Express.Multer.File) {
    return this.service.addAttachment(await this.auth.identify(auth), parse(z.enum(['posts', 'contacts']), scope), parse(uuid, id), file);
  }

  @Get('attachments/:id/content')
  @Header('Cache-Control', 'private, no-store')
  async download(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Query() query: unknown) {
    const { expires, token } = parse(z.strictObject({ expires: z.string().regex(/^\d{13}$/).transform(Number),
      token: z.string().length(64) }), query);
    const file = await this.service.downloadAttachment(auth === undefined ? undefined : await this.auth.identify(auth),
      parse(uuid, id), expires, token);
    return this.file(file);
  }

  @Post('attachments/:id/withdraw')
  @HttpCode(204)
  async withdrawAttachment(@Headers('authorization') auth: string | undefined, @Param('id') id: string) {
    await this.service.withdrawAttachment(await this.auth.identify(auth), parse(uuid, id));
  }

  @Get('attachment-review')
  @Header('Cache-Control', 'private, no-store')
  async attachmentReview(@Headers('authorization') auth: string | undefined) {
    return { data: await this.service.attachmentQueue((await this.auth.identifyStaff(auth, true)).userId) };
  }

  @Post('attachment-review/:id/:action')
  @Header('Cache-Control', 'private, no-store')
  @HttpCode(200)
  async reviewAttachment(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Param('action') action: string) {
    const file = await this.service.reviewAttachment((await this.auth.identifyStaff(auth, true)).userId, parse(uuid, id),
      parse(z.enum(['preview', 'approve', 'reject', 'hold', 'release']), action));
    return file ? this.file(file) : { ok: true };
  }

  private file(file: { content: Buffer; mime: string }) {
    const extensions = { 'image/png': 'png', 'image/jpeg': 'jpg', 'image/webp': 'webp', 'application/pdf': 'pdf',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'docx',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'xlsx' } as const;
    return new StreamableFile(file.content, { type: file.mime,
      disposition: `attachment; filename="attachment.${extensions[file.mime as keyof typeof extensions]}"` });
  }

  @Get('companies/:id/quote-review-options')
  @Header('Cache-Control', 'private, no-store')
  async reviewOptions(@Headers('authorization') auth: string | undefined, @Param('id') id: string) {
    return this.service.reviewOptions(await this.auth.identify(auth), parse(uuid, id));
  }

  @Get('companies/:id/quote-reviews')
  @Header('Cache-Control', 'private, no-store')
  async quoteReviews(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Query('after') after: unknown) {
    return this.service.quoteReviews(auth === undefined ? undefined : await this.auth.identify(auth),
      parse(uuid, id), after === undefined ? undefined : parse(uuid, after));
  }

  @Post('companies/:id/quote-reviews')
  async addQuoteReview(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    return this.service.addQuoteReview(await this.auth.identify(auth), parse(uuid, id), body);
  }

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
  @Header('Cache-Control', 'private, no-store')
  @Header('Vary', 'Authorization')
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

  @Post('contacts/:id/cancel')
  @HttpCode(200)
  async cancel(@Headers('authorization') auth: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    return this.service.cancel(await this.auth.identify(auth), parse(uuid, id), body);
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

  @Get('blocked-accounts')
  @Header('Cache-Control', 'private, no-store')
  async blockedAccounts(@Headers('authorization') auth: string | undefined) {
    return { data: await this.service.blockedAccounts(await this.auth.identify(auth)) };
  }

  @Post('blocked-accounts/:id/unblock')
  @HttpCode(204)
  async unblock(@Headers('authorization') auth: string | undefined, @Param('id') id: string) {
    await this.service.unblock(await this.auth.identify(auth), parse(uuid, id));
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
  providers: [CommunityService, LocalCommunityGuard, CommunityUploadGuard] })
export class CommunityModule {}
