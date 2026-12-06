import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/commercial_repository.dart';
import 'commercial_cubit.dart';

class NotificationScreen extends StatelessWidget {
  const NotificationScreen({
    super.key,
    required this.copy,
    this.preferences = false,
  });

  final AppCopy copy;
  final bool preferences;

  Future<void> _configureOpportunities(
    BuildContext context,
    CommercialState state,
  ) async {
    final cubit = context.read<CommercialCubit>();
    var country = state.data['opportunityCountry'] as String? ?? '';
    var sector = state.data['opportunitySector'] as String? ?? '';
    var enabled = state.data['opportunities'] == true;
    final values = await showDialog<CommercialRecord>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(
            copy.local(
              'Commercial opportunity alerts',
              'تنبيهات الفرص التجارية',
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                title: Text(
                  copy.local(
                    'Receive matching alerts',
                    'استلام التنبيهات المطابقة',
                  ),
                ),
                value: enabled,
                onChanged: (value) => setState(() => enabled = value),
              ),
              TextFormField(
                initialValue: country,
                maxLength: 2,
                decoration: InputDecoration(
                  labelText: copy.local('Country code', 'رمز البلد'),
                ),
                onChanged: (value) =>
                    setState(() => country = value.trim().toUpperCase()),
              ),
              TextFormField(
                initialValue: sector,
                maxLength: 6,
                decoration: InputDecoration(
                  labelText: copy.local('Sector code', 'رمز القطاع'),
                ),
                onChanged: (value) =>
                    setState(() => sector = value.trim().toUpperCase()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(copy.local('Cancel', 'إلغاء')),
            ),
            FilledButton(
              onPressed: enabled && country.isEmpty && sector.isEmpty
                  ? null
                  : () => Navigator.pop(context, <String, Object?>{
                      'email': state.data['email'] == true,
                      'push': state.data['push'] == true,
                      'opportunities': enabled,
                      'opportunityCountry': country.isEmpty ? null : country,
                      'opportunitySector': sector.isEmpty ? null : sector,
                      'language': copy.isArabic ? 'ar' : 'en',
                    }),
              child: Text(copy.local('Save', 'حفظ')),
            ),
          ],
        ),
      ),
    );
    if (values != null) {
      await cubit.change('PUT', 'notifications/preferences', values);
    }
  }

  String _label(Object? kind) => switch (kind) {
    'message' => copy.local('New message', 'رسالة جديدة'),
    'importerReply' => copy.local('New importer reply', 'رد جديد من المستورد'),
    'secondFreeReply' => copy.local(
      'Second free reply received',
      'تم استلام الرد المجاني الثاني',
    ),
    'conversationLocked' => copy.local(
      'A conversation was locked',
      'تم قفل محادثة',
    ),
    'paymentSucceeded' => copy.local('Payment confirmed', 'تم تأكيد الدفع'),
    'subscriptionActivated' => copy.local(
      'Subscription activated',
      'تم تفعيل الاشتراك',
    ),
    'subscriptionExpiring' => copy.local(
      'Subscription expiring soon',
      'ينتهي الاشتراك قريبًا',
    ),
    'subscriptionExpired' => copy.local(
      'Subscription expired',
      'انتهى الاشتراك',
    ),
    'paymentFailed' => copy.local('Payment failed', 'تعذر الدفع'),
    'paymentReversed' => copy.local(
      'Payment refunded or cancelled',
      'تم رد المبلغ أو إلغاء الدفع',
    ),
    'opportunity' => copy.local(
      'New commercial opportunity',
      'فرصة تجارية جديدة',
    ),
    'quotationResponse' => copy.local(
      'New quotation response',
      'رد جديد على طلب عرض سعر',
    ),
    'leopardRequestUpdate' => copy.local(
      'Leopard request updated',
      'تم تحديث طلب ليوبارد',
    ),
    _ => copy.local('Account update', 'تحديث الحساب'),
  };

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => CommercialCubit(
      context.read<CommercialRepository>(),
      preferences ? 'notifications/preferences' : 'notifications',
      refresh: !preferences,
    )..load(),
    child: BlocBuilder<CommercialCubit, CommercialState>(
      builder: (context, state) {
        final cubit = context.read<CommercialCubit>();
        final unread = state.data['unread'] as int?;
        return WorkspacePage(
          title: preferences
              ? copy.local('Notification preferences', 'تفضيلات الإشعارات')
              : copy.local('Notifications', 'الإشعارات'),
          icon: Icons.notifications_outlined,
          children: [
            if (state.error != null)
              Text(
                copy.local(
                  'Sign in to view your notifications or try again.',
                  'سجّل الدخول لعرض إشعاراتك أو حاول مجددًا.',
                ),
              ),
            if (state.busy && state.data.isEmpty)
              const LinearProgressIndicator(),
            if (preferences && state.data.isNotEmpty) ...[
              for (final (key, label) in [
                ('email', copy.local('Email', 'البريد الإلكتروني')),
                ('push', copy.local('Push notifications', 'الإشعارات الفورية')),
              ])
                SwitchListTile(
                  title: Text(label),
                  value: state.data[key] == true,
                  onChanged: state.busy
                      ? null
                      : (value) =>
                            cubit.change('PUT', 'notifications/preferences', {
                              'email': state.data['email'] == true,
                              'push': state.data['push'] == true,
                              key: value,
                            }),
                ),
              TextButton(
                onPressed: state.busy
                    ? null
                    : () => _configureOpportunities(context, state),
                child: Text(
                  copy.local(
                    'Commercial opportunity alerts',
                    'تنبيهات الفرص التجارية',
                  ),
                ),
              ),
              TextButton(
                onPressed: () =>
                    openWorkspace(context, _NotificationDevices(copy: copy)),
                child: Text(
                  copy.local('Manage push devices', 'إدارة أجهزة الإشعارات'),
                ),
              ),
              Text(
                copy.local(
                  'External delivery depends on provider availability.',
                  'يعتمد الإرسال الخارجي على توفر مزوّد الخدمة.',
                ),
              ),
            ],
            if (!preferences) ...[
              Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (unread != null)
                    Badge(
                      label: Text('$unread'),
                      child: const Icon(Icons.notifications_outlined),
                    ),
                  TextButton(
                    onPressed: unread == null || unread == 0 || state.busy
                        ? null
                        : () => cubit.change(
                            'POST',
                            'notifications/read-all',
                            {},
                          ),
                    child: Text(
                      copy.local('Mark all as read', 'تحديد الكل كمقروء'),
                    ),
                  ),
                  TextButton(
                    onPressed: () => openWorkspace(
                      context,
                      NotificationScreen(copy: copy, preferences: true),
                    ),
                    child: Text(copy.local('Preferences', 'التفضيلات')),
                  ),
                ],
              ),
              for (final row
                  in (state.data['data'] as List? ?? [])
                      .cast<CommercialRecord>())
                ListTile(
                  leading: Icon(
                    row['readAt'] == null
                        ? Icons.circle
                        : Icons.check_circle_outline,
                  ),
                  title: Text(
                    (row['template'] as CommercialRecord?)?[copy.isArabic
                                ? 'titleAr'
                                : 'titleEn']
                            as String? ??
                        _label(row['kind']),
                  ),
                  subtitle: Text(
                    (row['template'] as CommercialRecord?)?[copy.isArabic
                                ? 'bodyAr'
                                : 'bodyEn']
                            as String? ??
                        (row['createdAt'] as String).split('T').first,
                  ),
                  trailing: TextButton(
                    onPressed: state.busy
                        ? null
                        : () => cubit.change(
                            'PUT',
                            'notifications/${row['id']}/read',
                            {'read': row['readAt'] == null},
                          ),
                    child: Text(
                      row['readAt'] == null
                          ? copy.local('Mark read', 'تحديد كمقروء')
                          : copy.local('Mark unread', 'تحديد كغير مقروء'),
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

class _NotificationDevices extends StatelessWidget {
  const _NotificationDevices({required this.copy});
  final AppCopy copy;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => CommercialCubit(
      context.read<CommercialRepository>(),
      'notifications/devices',
    )..load(),
    child: BlocBuilder<CommercialCubit, CommercialState>(
      builder: (context, state) {
        final cubit = context.read<CommercialCubit>();
        return WorkspacePage(
          title: copy.local('Push devices', 'أجهزة الإشعارات'),
          children: [
            if (context.read<CommercialRepository>()
                case final DeviceControls controls
                when controls.devicePushConfigured)
              FilledButton(
                onPressed: () async {
                  try {
                    await controls.enableDevicePush();
                    await cubit.load();
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            copy.local(
                              'Device registration unavailable.',
                              'تسجيل الجهاز غير متاح.',
                            ),
                          ),
                        ),
                      );
                    }
                  }
                },
                child: Text(
                  copy.local(
                    'Register this test device',
                    'تسجيل جهاز الاختبار هذا',
                  ),
                ),
              ),
            for (final device
                in (state.data['data'] as List? ?? []).cast<CommercialRecord>())
              ListTile(
                title: Text(device['platform'] as String),
                subtitle: Text(device['createdAt'] as String),
                trailing: TextButton(
                  onPressed: state.busy
                      ? null
                      : () => cubit.change(
                          'POST',
                          'notifications/devices/${device['id']}/revoke',
                          {},
                        ),
                  child: Text(copy.local('Revoke', 'إلغاء الوصول')),
                ),
              ),
          ],
        );
      },
    ),
  );
}
