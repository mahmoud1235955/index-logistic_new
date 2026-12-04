import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/commercial_repository.dart';
import 'commercial_cubit.dart';

class NotificationTemplatesScreen extends StatelessWidget {
  const NotificationTemplatesScreen({super.key, required this.copy, this.kind});
  final AppCopy copy;
  final String? kind;

  Future<void> _edit(
    BuildContext context,
    String event,
    CommercialRecord previous,
  ) async {
    final cubit = context.read<CommercialCubit>();
    final form = GlobalKey<FormState>();
    final data = <String, Object?>{'revision': previous['revision'] ?? 0};
    final result = await showDialog<CommercialRecord>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          copy.local('Edit bilingual template', 'تعديل قالب ثنائي اللغة'),
        ),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (key, label, limit) in [
                  (
                    'titleEn',
                    copy.local('English title', 'العنوان بالإنجليزية'),
                    80,
                  ),
                  (
                    'bodyEn',
                    copy.local('English body', 'النص بالإنجليزية'),
                    200,
                  ),
                  (
                    'titleAr',
                    copy.local('Arabic title', 'العنوان بالعربية'),
                    80,
                  ),
                  ('bodyAr', copy.local('Arabic body', 'النص بالعربية'), 200),
                ])
                  TextFormField(
                    initialValue: previous[key] as String?,
                    maxLength: limit,
                    decoration: InputDecoration(labelText: label),
                    validator: (value) => (value?.trim().length ?? 0) >= 2
                        ? null
                        : copy.local('Required', 'مطلوب'),
                    onSaved: (value) => data[key] = value!.trim(),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(copy.local('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              form.currentState!.save();
              Navigator.pop(context, data);
            },
            child: Text(copy.local('Save', 'حفظ')),
          ),
        ],
      ),
    );
    if (result != null) {
      await cubit.change('PUT', 'notifications/templates/$event', result);
    }
  }

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => CommercialCubit(
      context.read<CommercialRepository>(),
      kind == null
          ? 'notifications/templates'
          : 'notifications/templates/$kind/history',
    )..load(),
    child: BlocBuilder<CommercialCubit, CommercialState>(
      builder: (context, state) {
        final rows = (state.data['data'] as List? ?? [])
            .cast<CommercialRecord>();
        return WorkspacePage(
          title: copy.local('Notification templates', 'قوالب الإشعارات'),
          children: [
            if (state.error != null)
              Text(
                copy.local(
                  'The template operation failed.',
                  'تعذر تنفيذ عملية القالب.',
                ),
              ),
            if (kind == null)
              for (final event
                  in (state.data['kinds'] as List? ?? []).cast<String>())
                ListTile(
                  title: Text(event),
                  onTap: state.busy
                      ? null
                      : () => _edit(
                          context,
                          event,
                          rows
                                  .where((row) => row['kind'] == event)
                                  .firstOrNull ??
                              {},
                        ),
                  trailing: IconButton(
                    tooltip: copy.local('Revision history', 'سجل المراجعات'),
                    icon: const Icon(Icons.history),
                    onPressed: () => openWorkspace(
                      context,
                      NotificationTemplatesScreen(copy: copy, kind: event),
                    ),
                  ),
                ),
            if (kind != null)
              for (final row in rows)
                ListTile(
                  title: Text(
                    '${copy.local('Revision', 'المراجعة')} ${row['revision']}',
                  ),
                  subtitle: Text('${row['createdAt']} · ${row['actorId']}'),
                ),
          ],
        );
      },
    ),
  );
}
