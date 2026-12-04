import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/commercial_repository.dart';
import 'billing_screen.dart';
import 'commercial_cubit.dart';

class BillingAdminScreen extends StatelessWidget {
  const BillingAdminScreen({super.key, required this.copy});
  final AppCopy copy;

  Future<void> _edit(BuildContext context, CommercialRecord plan) async {
    final cubit = context.read<CommercialCubit>();
    var currency = plan['currency'] as String;
    int? amount = plan['monthlyMinor'] as int;
    var enabled = plan['enabled'] == true;
    final updated = await showDialog<CommercialRecord>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(copy.local('Edit monthly plan', 'تعديل الخطة الشهرية')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: currency,
                  maxLength: 3,
                  decoration: InputDecoration(
                    labelText: copy.local('Currency code', 'رمز العملة'),
                  ),
                  onChanged: (value) =>
                      setState(() => currency = value.toUpperCase().trim()),
                ),
                TextFormField(
                  initialValue: '$amount',
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: copy.local(
                      'Price in minor units',
                      'السعر بأصغر وحدة نقدية',
                    ),
                  ),
                  onChanged: (value) =>
                      setState(() => amount = int.tryParse(value)),
                ),
                SwitchListTile(
                  title: Text(copy.local('Enabled', 'مفعّلة')),
                  value: enabled,
                  onChanged: (value) => setState(() => enabled = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(copy.local('Cancel', 'إلغاء')),
            ),
            FilledButton(
              onPressed:
                  (amount ?? 0) > 0 && RegExp(r'^[A-Z]{3}$').hasMatch(currency)
                  ? () => Navigator.pop(context, <String, Object?>{
                      'currency': currency,
                      'monthlyMinor': amount,
                      'enabled': enabled,
                    })
                  : null,
              child: Text(copy.local('Save', 'حفظ')),
            ),
          ],
        ),
      ),
    );
    if (updated != null) {
      await cubit.change('PUT', 'billing/admin/plan', updated);
    }
  }

  Future<void> _revoke(BuildContext context, String id) async {
    final cubit = context.read<CommercialCubit>();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(
          copy.local(
            'Choose a reason to revoke access',
            'اختر سبب إلغاء الوصول',
          ),
        ),
        children: [
          for (final (code, label) in [
            ('privacy', copy.local('Privacy', 'الخصوصية')),
            ('policy', copy.local('Policy', 'السياسة')),
            ('paymentDispute', copy.local('Payment dispute', 'نزاع دفع')),
            ('correction', copy.local('Correction', 'تصحيح')),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, code),
              child: Text(label),
            ),
        ],
      ),
    );
    if (reason != null) {
      await cubit.change('POST', 'billing/admin/entitlements/$id/revoke', {
        'reason': reason,
      });
    }
  }

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        CommercialCubit(context.read<CommercialRepository>(), 'billing/admin')
          ..load(),
    child: BlocBuilder<CommercialCubit, CommercialState>(
      builder: (context, state) => WorkspacePage(
        title: copy.local('Billing administration', 'إدارة الفواتير'),
        icon: Icons.admin_panel_settings_outlined,
        children: [
          if (state.busy) const LinearProgressIndicator(),
          if (state.error != null)
            Text(
              copy.local(
                'Billing administration requires staff access and MFA.',
                'تتطلب إدارة الفواتير صلاحية إدارية ومصادقة متعددة العوامل.',
              ),
            ),
          if (state.data.isNotEmpty) ...[
            Text(
              '${copy.local('Active', 'نشطة')} ${state.data['active']} · ${copy.local('Expired', 'منتهية')} ${state.data['expired']}',
            ),
            for (final plan
                in (state.data['plans'] as List).cast<CommercialRecord>())
              WorkspaceLink(
                label:
                    '${copy.local('Edit monthly plan', 'تعديل الخطة الشهرية')} · ${billingAmount(plan)}',
                onTap: () => _edit(context, plan),
              ),
            for (final total
                in (state.data['revenue'] as List).cast<CommercialRecord>())
              Text(
                '${copy.local('Confirmed payments', 'المدفوعات المؤكدة')} · ${billingAmount({'currency': total['currency'], 'monthlyMinor': (total['_sum'] as CommercialRecord)['monthlyMinor']})}',
              ),
            for (final order
                in (state.data['orders'] as List).cast<CommercialRecord>())
              if (order['entitlement'] case final CommercialRecord entitlement)
                ContentPanel(
                  title: billingAmount(entitlement),
                  children: [
                    Text('${order['state']} · ${order['id']}'),
                    if (entitlement['revokedAt'] == null)
                      TextButton(
                        onPressed: state.busy
                            ? null
                            : () =>
                                  _revoke(context, entitlement['id'] as String),
                        child: Text(
                          copy.local('Revoke access', 'إلغاء الوصول'),
                        ),
                      ),
                  ],
                ),
          ],
        ],
      ),
    ),
  );
}
