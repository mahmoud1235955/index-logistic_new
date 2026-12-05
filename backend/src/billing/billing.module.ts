import { Body, Controller, Get, Headers, HttpCode, Module, Param, Post, Query, StreamableFile } from '@nestjs/common';
import { DatabaseModule } from '../database';
import { functionalTesting } from '../config';
import { AuthService } from '../identity/auth.service';
import { IdentityModule } from '../identity/identity.module';
import { fail, parse, uuid } from '../identity/security';
import { BillingService, sandboxProvider } from './billing.service';
import { BillingAdminController } from './billing-admin.controller';
import { SubscriptionLifecycle } from './subscription-lifecycle';
import { NativeStoreBillingService } from './native-store.service';
import { storeName } from './native-store-providers';

@Controller('billing')
class BillingController {
  constructor(private readonly billing: BillingService, private readonly auth: AuthService,
    private readonly native: NativeStoreBillingService) {}

  @Get('native/:store')
  async nativeOffer(@Headers('authorization') authorization: string | undefined, @Param('store') store: string,
    @Query('organization') organization: unknown) {
    return this.native.offer(await this.auth.identify(authorization), parse(storeName, store), organization);
  }

  @Post('native/:store/verify')
  async nativeVerification(@Headers('authorization') authorization: string | undefined, @Param('store') store: string, @Body() body: unknown) {
    if (functionalTesting()) fail(503, 'PAYMENT_PROVIDER_DISABLED');
    return this.native.verify(await this.auth.identify(authorization), parse(storeName, store), body);
  }

  @Get('plans')
  async plans(@Headers('authorization') authorization: string | undefined) {
    return this.billing.plans(await this.auth.identify(authorization));
  }

  @Get('organizations/:id/history')
  async history(@Headers('authorization') authorization: string | undefined, @Param('id') id: string) {
    return this.billing.history(await this.auth.identify(authorization), parse(uuid, id));
  }

  @Post('organizations/:id/receipts/:orderId')
  @HttpCode(200)
  async receipt(@Headers('authorization') authorization: string | undefined, @Param('id') id: string, @Param('orderId') orderId: string) {
    const order = parse(uuid, orderId);
    const data = await this.billing.receipt(await this.auth.identify(authorization), parse(uuid, id), order);
    return new StreamableFile(data, { type: 'application/octet-stream', disposition: `attachment; filename="index-receipt-${order}.csv"` });
  }

  @Post('organizations/:id/checkout')
  async checkout(@Headers('authorization') authorization: string | undefined, @Param('id') id: string, @Body() body: unknown) {
    if (functionalTesting()) fail(503, 'PAYMENT_PROVIDER_DISABLED');
    const actor = await this.auth.identify(authorization);
    return this.billing.checkout(actor, parse(uuid, id), body, this.provider());
  }

  @Post('paymob/processed')
  @HttpCode(204)
  async processed(@Body() body: unknown, @Query('hmac') signature: unknown) {
    await this.billing.processed(this.provider(), body, signature);
  }

  private provider() {
    if (functionalTesting()) fail(503, 'PAYMENT_PROVIDER_DISABLED');
    const provider = sandboxProvider(process.env);
    if (!provider) fail(503, 'PAYMENT_PROVIDER_DISABLED');
    return provider;
  }
}

@Module({ imports: [DatabaseModule, IdentityModule], controllers: [BillingController, BillingAdminController],
  providers: [BillingService, SubscriptionLifecycle, NativeStoreBillingService] })
export class BillingModule {}
