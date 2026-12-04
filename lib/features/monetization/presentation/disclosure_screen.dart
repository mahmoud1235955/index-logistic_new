import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/commercial_repository.dart';
import 'commercial_cubit.dart';

class DisclosureScreen extends StatelessWidget {
  const DisclosureScreen({
    super.key,
    required this.copy,
    this.organization,
    this.review = false,
  });
  final AppCopy copy;
  final String? organization;
  final bool review;

  Future<void> _consent(BuildContext context) async {
    final cubit = context.read<CommercialCubit>();
    final repository = context.read<CommercialRepository>();
    final companies = await repository
        .read('organizations/$organization/directory/companies')
        .catchError((Object _) => <String, Object?>{});
    final eligible = (companies['data'] as List? ?? [])
        .cast<CommercialRecord>()
        .where((row) => row['published'] == true)
        .toList();
    if (!context.mounted) return;
    final fields = <String>{};
    String? company;
    final input = await showDialog<CommercialRecord>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(
            copy.local(
              'Consent to share importer details',
              'الموافقة على مشاركة بيانات المستورد',
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  copy.local(
                    'Select the fields eligible paid suppliers may see after independent approval. Consent expires in 90 days.',
                    'اختر الحقول التي يمكن للموردين المشتركين المؤهلين رؤيتها بعد الموافقة المستقلة. تنتهي الموافقة بعد تسعين يومًا.',
                  ),
                ),
                DropdownButton<String>(
                  value: company,
                  isExpanded: true,
                  hint: Text(
                    copy.local('Published company', 'الشركة المنشورة'),
                  ),
                  items: [
                    for (final row in eligible)
                      DropdownMenuItem(
                        value: row['id'] as String,
                        child: Text(
                          (row[copy.isArabic ? 'nameAr' : 'nameEn'] ??
                                  row['id'])
                              as String,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => company = value),
                ),
                for (final (key, label) in [
                  ('companyName', copy.local('Company name', 'اسم الشركة')),
                  (
                    'contactEmail',
                    copy.local('Email address', 'البريد الإلكتروني'),
                  ),
                  ('contactPhone', copy.local('Phone number', 'رقم الهاتف')),
                  ('website', copy.local('Website', 'الموقع الإلكتروني')),
                ])
                  CheckboxListTile(
                    value: fields.contains(key),
                    title: Text(label),
                    onChanged: (value) => setState(() {
                      if (value == true) {
                        fields.add(key);
                      } else {
                        fields.remove(key);
                      }
                    }),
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
              onPressed: company == null || fields.isEmpty
                  ? null
                  : () => Navigator.pop(context, <String, Object?>{
                      'companyId': company,
                      'fields': fields.toList(),
                      'consent': true,
                      'expiresAt': DateTime.now()
                          .toUtc()
                          .add(const Duration(days: 90))
                          .toIso8601String(),
                    }),
              child: Text(
                copy.local(
                  'Submit consent for review',
                  'إرسال الموافقة للمراجعة',
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (input != null) {
      await cubit.change(
        'POST',
        'community/disclosures/organizations/$organization',
        input,
      );
    }
  }

  Future<void> _review(BuildContext context, String id, bool approve) async {
    final cubit = context.read<CommercialCubit>();
    var reference = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          approve
              ? copy.local('Approve disclosure', 'الموافقة على الإفصاح')
              : copy.local('Reject disclosure', 'رفض الإفصاح'),
        ),
        content: approve
            ? TextField(
                maxLength: 160,
                onChanged: (value) => reference = value.trim(),
                decoration: InputDecoration(
                  labelText: copy.local(
                    'Legal approval reference',
                    'مرجع الموافقة القانونية',
                  ),
                ),
              )
            : null,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(copy.local('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(copy.local('Confirm', 'تأكيد')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await cubit.change('POST', 'community/disclosures/review/$id', {
        'approve': approve,
        if (approve) 'reference': reference,
      });
    }
  }

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => CommercialCubit(
      context.read<CommercialRepository>(),
      review
          ? 'community/disclosures/review'
          : organization == null
          ? 'community/organizations'
          : 'community/disclosures/organizations/$organization',
    )..load(),
    child: BlocBuilder<CommercialCubit, CommercialState>(
      builder: (context, state) {
        final cubit = context.read<CommercialCubit>();
        return WorkspacePage(
          title: copy.local(
            'Importer disclosure consent',
            'الموافقة على الإفصاح عن بيانات المستورد',
          ),
          children: [
            if (state.error != null)
              Text(
                copy.local(
                  'Disclosure operation unavailable.',
                  'عملية الإفصاح غير متاحة.',
                ),
              ),
            if (!review && organization == null)
              for (final row
                  in (state.data['data'] as List? ?? [])
                      .cast<CommercialRecord>())
                WorkspaceLink(
                  label: row['name'] as String,
                  onTap: () => openWorkspace(
                    context,
                    DisclosureScreen(
                      copy: copy,
                      organization: row['id'] as String,
                    ),
                  ),
                ),
            if (review)
              for (final row
                  in (state.data['data'] as List? ?? [])
                      .cast<CommercialRecord>())
                ListTile(
                  title: Text('${row['companyId']}'),
                  subtitle: Text('${row['fields']}'),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        tooltip: copy.local('Approve', 'موافقة'),
                        onPressed: state.busy
                            ? null
                            : () => _review(context, row['id'] as String, true),
                        icon: const Icon(Icons.check),
                      ),
                      IconButton(
                        tooltip: copy.local('Reject', 'رفض'),
                        onPressed: state.busy
                            ? null
                            : () =>
                                  _review(context, row['id'] as String, false),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
            if (!review && organization != null && !state.busy) ...[
              FilledButton(
                onPressed: () => _consent(context),
                child: Text(copy.local('Record consent', 'تسجيل الموافقة')),
              ),
              TextButton(
                onPressed: () => cubit.change(
                  'POST',
                  'community/disclosures/organizations/$organization/revoke',
                  {},
                ),
                child: Text(
                  copy.local(
                    'Revoke all disclosure consent',
                    'سحب كل موافقات الإفصاح',
                  ),
                ),
              ),
              for (final row
                  in (state.data['audit'] as List? ?? [])
                      .cast<CommercialRecord>())
                ListTile(
                  title: Text('${row['action']}'),
                  subtitle: Text('${row['createdAt']}'),
                ),
            ],
          ],
        );
      },
    ),
  );
}
