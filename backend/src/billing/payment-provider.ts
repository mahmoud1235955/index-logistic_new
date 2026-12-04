export type CheckoutOrder = Readonly<{
  id: string;
  currency: string;
  amountMinor: number;
  billing: Readonly<{
    firstName: string; lastName: string; email: string; phone: string;
    street: string; building: string; apartment: string; floor: string;
    city: string; state: string; country: string;
  }>;
}>;

export type VerifiedPayment = Readonly<{
  providerOrderId: string;
  transactionId: string;
  currency: string;
  amountMinor: number;
  integrationId: number;
  state: 'pending' | 'paid' | 'failed' | 'cancelled' | 'refunded';
}>;

export interface PaymentProvider {
  readonly name: string;
  createCheckout(order: CheckoutOrder): Promise<{ providerOrderId: string; checkoutUrl: URL }>;
  verifyNotification(body: unknown, signature: unknown): VerifiedPayment;
  inquire?(providerOrderId: string): Promise<VerifiedPayment>;
}
