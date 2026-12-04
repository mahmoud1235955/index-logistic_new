import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/network/request_id.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../claims/presentation/private_pdf_save.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/commercial_repository.dart';
import 'checkout_link.dart';
import 'commercial_cubit.dart';
import 'native_store_panel.dart';

String billingAmount(CommercialRecord terms) {
  final minor = terms['monthlyMinor'] as int? ?? 0;
  final currency = terms['currency'] as String? ?? '';
  final decimals = switch (currency) {
    'OMR' || 'BHD' || 'KWD' => 3,
    'JPY' => 0,
    _ => 2,
  };
  final scale = switch (decimals) {
    3 => 1000,
    0 => 1,
    _ => 100,
  };
  return '$currency ${(minor / scale).toStringAsFixed(decimals)}';
}

class BillingScreen extends StatelessWidget {
  const BillingScreen({super.key, required this.copy});
  final AppCopy copy;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        CommercialCubit(context.read<CommercialRepository>(), 'billing/plans')
          ..load(),
    child: BlocBuilder<CommercialCubit, CommercialState>(
      builder: (context, state) {
        final terms = state.data['plan'] as CommercialRecord?;
        final sandbox =
            kIsWeb &&
            const bool.fromEnvironment('INDEX_SANDBOX_CHECKOUT') &&
            state.data['sandboxCheckout'] == true;
        return WorkspacePage(
          title: copy.local('Supplier subscription', 'اشتراك المورد'),
          icon: Icons.payments_outlined,
          children: [
            if (state.busy) const LinearProgressIndicator(),
            if (state.error != null)
              Text(
                copy.local(
                  'Sign in to view subscription plans.',
                  'سجّل الدخول لعرض خطط الاشتراك.',
                ),
              ),
            if (terms != null) ...[
              ContentPanel(
                title:
                    '${billingAmount(terms)} ${copy.local('per month', 'شهريًا')}',
                children: [
                  Text(
                    copy.local(
                      'Renew manually each month. Access ends at expiration. Checkout does not renew automatically.',
                      'جدّد الاشتراك يدويًا كل شهر. ينتهي الوصول بانتهاء الاشتراك. لا يتجدد الدفع تلقائيًا.',
                    ),
                  ),
                  if (!sandbox)
                    Text(
                      copy.local(
                        'Checkout is unavailable on this platform or environment.',
                        'الدفع غير متاح على هذه المنصة أو في هذه البيئة.',
                      ),
                    ),
                ],
              ),
              for (final org
                  in (state.data['organizations'] as List? ?? [])
                      .cast<CommercialRecord>())
                WorkspaceLink(
                  label: org['name'] as String,
                  onTap: () => openWorkspace(
                    context,
                    _BillingHistory(
                      copy: copy,
                      id: org['id'] as String,
                      sandbox: sandbox,
                    ),
                  ),
                ),
            ],
          ],
        );
      },
    ),
  );
}

class _BillingHistory extends StatelessWidget {
  const _BillingHistory({
    required this.copy,
    required this.id,
    required this.sandbox,
  });
  final AppCopy copy;
  final String id;
  final bool sandbox;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => CommercialCubit(
      context.read<CommercialRepository>(),
      'billing/organizations/$id/history',
      refresh: true,
    )..load(),
    child: BlocBuilder<CommercialCubit, CommercialState>(
      builder: (context, state) => WorkspacePage(
        title: copy.local('Billing history', 'سجل الفواتير'),
        icon: Icons.receipt_long_outlined,
        children: [
          NativeStorePanel(copy: copy, organization: id),
          if (sandbox)
            FilledButton(
              onPressed: () =>
                  openWorkspace(context, _CheckoutForm(copy: copy, id: id)),
              child: Text(
                copy.local('Start sandbox checkout', 'بدء الدفع التجريبي'),
              ),
            ),
          if (state.error != null)
            Text(
              copy.local(
                'Billing history is unavailable.',
                'سجل الفواتير غير متاح.',
              ),
            ),
          for (final order
              in (state.data['data'] as List? ?? []).cast<CommercialRecord>())
            if (order['entitlement'] case final CommercialRecord terms)
              ContentPanel(
                title: billingAmount(terms),
                children: [
                  Text(switch (order['state']) {
                    'paid' => copy.local('Payment confirmed', 'تم تأكيد الدفع'),
                    'failed' => copy.local('Payment failed', 'تعذر الدفع'),
                    'cancelled' => copy.local(
                      'Payment cancelled',
                      'تم إلغاء الدفع',
                    ),
                    'refunded' => copy.local(
                      'Payment refunded',
                      'تم رد المبلغ',
                    ),
                    'disputed' => copy.local(
                      'Payment disputed',
                      'الدفع محل نزاع',
                    ),
                    _ => copy.local(
                      'Awaiting payment confirmation',
                      'بانتظار تأكيد الدفع',
                    ),
                  }),
                  if (terms['expiresAt'] case final String expires)
                    Text(
                      '${copy.local('Access ends', 'ينتهي الوصول')} ${expires.split('T').first}',
                    ),
                  if (terms['revokedAt'] != null)
                    Text(copy.local('Access revoked', 'تم إلغاء الوصول')),
                  if (order['receiptAvailable'] == true)
                    if (context.read<CommercialRepository>()
                        case final PaymentReceipts receipts)
                      TextButton(
                        onPressed: () async {
                          try {
                            await savePrivateReceipt(
                              () => receipts.receipt(id, order['id'] as String),
                            );
                          } catch (_) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    copy.local(
                                      'Receipt unavailable.',
                                      'الإيصال غير متاح.',
                                    ),
                                  ),
                                ),
                              );
                            }
                          }
                        },
                        child: Text(
                          copy.local(
                            'Download payment receipt',
                            'تنزيل إيصال الدفع',
                          ),
                        ),
                      ),
                ],
              ),
        ],
      ),
    ),
  );
}

class _CheckoutForm extends StatefulWidget {
  const _CheckoutForm({required this.copy, required this.id});
  final AppCopy copy;
  final String id;

  @override
  State<_CheckoutForm> createState() => _CheckoutFormState();
}

class _CheckoutFormState extends State<_CheckoutForm> {
  final _key = GlobalKey<FormState>();
  final _values = <String, Object?>{};
  Uri? _checkout;
  bool _waiting = false, _failed = false;
  AppCopy get copy => widget.copy;

  Future<void> _submit() async {
    if (!_key.currentState!.validate()) return;
    _key.currentState!.save();
    final repository = context.read<CommercialRepository>();
    setState(() {
      _waiting = true;
      _failed = false;
    });
    try {
      final result = await repository.write(
        'POST',
        'billing/organizations/${widget.id}/checkout',
        {'id': createRequestId(), 'billing': _values},
      );
      if (mounted) {
        setState(() => _checkout = Uri.parse(result['checkoutUrl'] as String));
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _waiting = false);
    }
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: copy.local('Sandbox checkout', 'الدفع التجريبي'),
    icon: Icons.lock_outline,
    children: [
      Text(
        copy.local(
          'Use synthetic billing details for this test.',
          'استخدم بيانات فوترة اصطناعية لهذا الاختبار.',
        ),
      ),
      if (_failed)
        Text(
          copy.local(
            'Checkout could not be started. Check billing history before retrying.',
            'تعذر بدء الدفع. تحقق من سجل الفواتير قبل إعادة المحاولة.',
          ),
        ),
      if (_checkout case final Uri link)
        FilledButton(
          onPressed: () => openCheckout(link),
          child: Text(
            copy.local(
              'Open Paymob test checkout',
              'فتح صفحة دفع Paymob التجريبية',
            ),
          ),
        )
      else
        Form(
          key: _key,
          child: Column(
            children: [
              for (final (key, label) in [
                ('firstName', copy.local('First name', 'الاسم الأول')),
                ('lastName', copy.local('Last name', 'اسم العائلة')),
                (
                  'phone',
                  copy.local('Phone with country code', 'الهاتف مع رمز الدولة'),
                ),
                ('street', copy.local('Street', 'الشارع')),
                ('building', copy.local('Building', 'المبنى')),
                ('apartment', copy.local('Apartment', 'الشقة')),
                ('floor', copy.local('Floor', 'الطابق')),
                ('city', copy.local('City', 'المدينة')),
                (
                  'state',
                  copy.local('State or province', 'المحافظة أو الولاية'),
                ),
                (
                  'country',
                  copy.local('Two-letter country code', 'رمز الدولة من حرفين'),
                ),
              ])
                TextFormField(
                  decoration: InputDecoration(labelText: label),
                  enabled: !_waiting,
                  validator: (value) => value?.trim().isNotEmpty == true
                      ? null
                      : copy.local('Required', 'مطلوب'),
                  onSaved: (value) => _values[key] = value!.trim(),
                ),
              FilledButton(
                onPressed: _waiting ? null : _submit,
                child: Text(
                  copy.local('Create test order', 'إنشاء طلب تجريبي'),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
