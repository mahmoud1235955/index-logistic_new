import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../monetization/domain/commercial_repository.dart';
import '../../monetization/presentation/commercial_cubit.dart';
import 'workspace_widgets.dart';

class TradeExplorerAdmin extends StatelessWidget {
  const TradeExplorerAdmin({super.key, required this.copy, this.batch});
  final AppCopy copy;
  final String? batch;
  static const _path = 'trade-explorer/admin/batches';

  Future<void> _upload(
    BuildContext context,
    CommercialCubit cubit,
    TradeBatchUpload repository,
  ) async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'CSV/XLSX',
            extensions: ['csv', 'xlsx'],
            uniformTypeIdentifiers: [
              'public.comma-separated-values-text',
              'org.openxmlformats.spreadsheetml.sheet',
            ],
          ),
        ],
      );
      if (file == null || !context.mounted) return;
      if (await file.length() > 1024 * 1024) {
        throw const FormatException('FILE_LIMIT');
      }
      if (!context.mounted) return;
      var reference = '', mapping = '';
      final form = GlobalKey<FormState>();
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(copy.local('Stage trade records', 'تجهيز سجلات التجارة')),
          content: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(file.name),
                  TextFormField(
                    maxLength: 160,
                    decoration: InputDecoration(
                      labelText: copy.local(
                        'Publication license reference',
                        'مرجع ترخيص النشر',
                      ),
                    ),
                    validator: (value) => (value?.trim().length ?? 0) >= 4
                        ? null
                        : copy.local(
                            'Enter a license reference.',
                            'أدخل مرجع الترخيص.',
                          ),
                    onSaved: (value) => reference = value!.trim(),
                  ),
                  TextFormField(
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: copy.local(
                        'Column mapping JSON (optional)',
                        'تعيين الأعمدة بصيغة JSON (اختياري)',
                      ),
                    ),
                    onSaved: (value) => mapping = value?.trim() ?? '',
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
                Navigator.pop(context, true);
              },
              child: Text(copy.local('Stage for review', 'إرسال للمراجعة')),
            ),
          ],
        ),
      );
      if (accepted != true) return;
      await repository.stageTradeBatch(
        file.name,
        await file.readAsBytes(),
        reference,
        mapping.isEmpty ? '{}' : mapping,
      );
      await cubit.load();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              copy.local(
                'Trade upload failed. Check the file, mapping and permissions.',
                'تعذر رفع بيانات التجارة. تحقق من الملف والتعيين والصلاحيات.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _review(
    BuildContext context,
    CommercialCubit cubit,
    String action,
  ) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(switch (action) {
          'approve' => copy.local(
            'Publish reviewed records',
            'نشر السجلات المراجعة',
          ),
          'reject' => copy.local('Reject batch', 'رفض الدفعة'),
          _ => copy.local('Withdraw batch', 'سحب الدفعة'),
        }),
        content: action == 'approve'
            ? Text(
                copy.local(
                  'Confirm the evidence and publication license were independently reviewed.',
                  'أكد المراجعة المستقلة للأدلة وترخيص النشر.',
                ),
              )
            : null,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(copy.local('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(copy.local('Confirm', 'تأكيد')),
          ),
        ],
      ),
    );
    if (approved == true) {
      await cubit.change('POST', '$_path/$batch/decision', {
        'action': action,
        if (action == 'approve') 'licensed': true,
      });
    }
  }

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => CommercialCubit(
      context.read<CommercialRepository>(),
      batch == null ? _path : '$_path/$batch',
    )..load(),
    child: BlocBuilder<CommercialCubit, CommercialState>(
      builder: (context, state) {
        final cubit = context.read<CommercialCubit>();
        return WorkspacePage(
          title: copy.local('Trade data imports', 'استيراد بيانات التجارة'),
          children: [
            if (state.busy) const LinearProgressIndicator(),
            if (state.error != null)
              Text(
                copy.local(
                  'Trade administration operation failed.',
                  'تعذرت عملية إدارة بيانات التجارة.',
                ),
              ),
            if (batch == null) ...[
              if (context.read<CommercialRepository>()
                  case final TradeBatchUpload upload when state.error == null)
                FilledButton(
                  onPressed: state.busy
                      ? null
                      : () => _upload(context, cubit, upload),
                  child: Text(
                    copy.local('Upload CSV or XLSX', 'رفع ملف CSV أو XLSX'),
                  ),
                ),
              for (final entry
                  in (state.data['data'] as List? ?? [])
                      .cast<CommercialRecord>())
                ListTile(
                  title: Text(entry['id'] as String),
                  subtitle: Text('${entry['state']} · ${entry['createdAt']}'),
                  onTap: () => openWorkspace(
                    context,
                    TradeExplorerAdmin(
                      copy: copy,
                      batch: entry['id'] as String,
                    ),
                  ),
                ),
            ] else if (state.data.isNotEmpty) ...[
              Text(
                '${copy.local('License reference', 'مرجع الترخيص')} · ${state.data['licenseReference']}',
              ),
              Text(
                '${copy.local('Status', 'الحالة')} · ${state.data['state']}',
              ),
              if (state.data['state'] == 'pending')
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: state.busy
                          ? null
                          : () => _review(context, cubit, 'approve'),
                      child: Text(copy.local('Publish', 'نشر')),
                    ),
                    OutlinedButton(
                      onPressed: state.busy
                          ? null
                          : () => _review(context, cubit, 'reject'),
                      child: Text(copy.local('Reject', 'رفض')),
                    ),
                  ],
                ),
              if (state.data['state'] == 'approved')
                OutlinedButton(
                  onPressed: state.busy
                      ? null
                      : () => _review(context, cubit, 'revoke'),
                  child: Text(copy.local('Withdraw', 'سحب')),
                ),
              for (final row
                  in (state.data['rows'] as List? ?? [])
                      .cast<CommercialRecord>())
                ListTile(
                  title: Text(
                    '${row['originCode']} → ${row['destinationCode']} · ${row['source']}',
                  ),
                  subtitle: SelectableText(
                    row.entries
                        .map((entry) => '${entry.key} · ${entry.value}')
                        .join('\n'),
                  ),
                ),
            ],
          ],
        );
      },
    ),
  );
}
