import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../access/domain/auth_repository.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/evidence_repository.dart';
import 'private_pdf_save.dart';

typedef _EvidenceState = ({
  bool busy,
  List<EvidenceRecord> rows,
  String? error,
});

class _EvidenceCubit extends Cubit<_EvidenceState> {
  _EvidenceCubit(this.repo, this.claimId)
    : super((busy: false, rows: [], error: null));
  final EvidenceRepository repo;
  final String claimId;

  Future<void> run([Future<void> Function()? operation]) async {
    if (isClosed || state.busy) return;
    emit((busy: true, rows: state.rows, error: null));
    try {
      await operation?.call();
      final rows = await repo.documents(claimId);
      if (!isClosed) emit((busy: false, rows: rows, error: null));
    } catch (error) {
      if (!isClosed) {
        emit((
          busy: false,
          rows: [],
          error: error is AuthFailure ? error.code : 'UNAVAILABLE',
        ));
      }
    }
  }
}

class EvidenceScreen extends StatelessWidget {
  const EvidenceScreen({
    super.key,
    required this.copy,
    required this.claimId,
    this.canUpload = false,
  });
  final AppCopy copy;
  final String claimId;
  final bool canUpload;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        _EvidenceCubit(context.read<EvidenceRepository>(), claimId)..run(),
    child: BlocBuilder<_EvidenceCubit, _EvidenceState>(
      builder: (context, state) {
        final cubit = context.read<_EvidenceCubit>();
        return WorkspacePage(
          icon: Icons.lock_outline,
          title: copy.local('Private claim evidence', 'أدلة المطالبات الخاصة'),
          children: [
            WorkspaceNotice(
              copy: copy,
              message: copy.local(
                'Local review. PDFs remain private and are unavailable while quarantined. Keep any downloaded copy private.',
                'مراجعة محلية. تظل ملفات PDF خاصة ولا تتاح أثناء الحجر. احفظ أي نسخة مُنزّلة بشكل خاص.',
              ),
            ),
            if (state.busy) const LinearProgressIndicator(),
            if (state.error != null)
              Text(switch (state.error) {
                'EVIDENCE_STAFF_MFA_REQUIRED' => copy.local(
                  'This action requires a recent staff authenticator sign-in.',
                  'يتطلب هذا الإجراء تسجيل دخول حديثاً بمصادقة الموظفين.',
                ),
                'EVIDENCE_LOCAL_ONLY' => copy.local(
                  'Evidence handling is unavailable in this environment.',
                  'معالجة الأدلة غير متاحة في هذه البيئة.',
                ),
                'EVIDENCE_PDF_REQUIRED' => copy.local(
                  'Select a PDF up to 2 MB.',
                  'اختر ملف PDF بحجم لا يتجاوز 2 ميغابايت.',
                ),
                _ => copy.local(
                  'Unable to complete the action. Reload to check current access.',
                  'تعذر إكمال الإجراء. أعد التحميل للتحقق من صلاحية الوصول.',
                ),
              }),
            OutlinedButton(
              onPressed: state.busy ? null : cubit.run,
              child: Text(copy.local('Reload', 'إعادة التحميل')),
            ),
            if (canUpload)
              FilledButton(
                onPressed: state.busy
                    ? null
                    : () => cubit.run(() async {
                        final file = await openFile(
                          acceptedTypeGroups: const [
                            XTypeGroup(
                              label: 'PDF',
                              extensions: ['pdf'],
                              mimeTypes: ['application/pdf'],
                              uniformTypeIdentifiers: ['com.adobe.pdf'],
                            ),
                          ],
                        );
                        if (file == null) return;
                        if (await file.length() > 2 * 1024 * 1024) {
                          throw const AuthFailure('EVIDENCE_PDF_REQUIRED');
                        }
                        await cubit.repo.upload(
                          claimId,
                          await file.readAsBytes(),
                        );
                      }),
                child: Text(
                  copy.local('Upload private PDF', 'رفع ملف PDF خاص'),
                ),
              ),
            if (state.rows.isEmpty && !state.busy && state.error == null)
              Text(
                copy.local(
                  'No evidence in this view.',
                  'لا توجد أدلة في هذا العرض.',
                ),
              ),
            for (final row in state.rows)
              ContentPanel(
                title: _status(row['status']),
                children: [
                  SelectableText(
                    row['id'] as String,
                    textDirection: TextDirection.ltr,
                  ),
                  if (!state.busy)
                    Wrap(
                      spacing: 8,
                      children: [
                        if (row['status'] == 'quarantined')
                          TextButton(
                            onPressed: () => cubit.run(
                              () => cubit.repo.action(
                                row['id'] as String,
                                'rescan',
                              ),
                            ),
                            child: Text(
                              copy.local('Retry scan', 'إعادة الفحص'),
                            ),
                          ),
                        if (row['status'] == 'clean')
                          TextButton(
                            onPressed: () => cubit.run(
                              () => savePrivatePdf(
                                () => cubit.repo.download(row['id'] as String),
                              ),
                            ),
                            child: Text(
                              copy.local(
                                'Download private copy',
                                'تنزيل نسخة خاصة',
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
          ],
        );
      },
    ),
  );

  String _status(Object? value) => switch (value) {
    'clean' => copy.local('Scan passed', 'اجتاز الفحص'),
    'rejected' => copy.local('Rejected by scanner', 'رفضه الفاحص'),
    'purged' => copy.local('Content purged', 'تم حذف المحتوى'),
    _ => copy.local('Quarantined', 'قيد الحجر'),
  };
}
