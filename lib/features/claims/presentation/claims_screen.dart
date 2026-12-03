import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../../core/widgets/adaptive_content.dart';
import '../../access/domain/auth_repository.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/claim_repository.dart';
import '../domain/evidence_repository.dart';
import 'evidence_screen.dart';

typedef ClaimState = ({
  bool busy,
  List<ClaimEntry> entries,
  String? error,
  String? success,
  DateTime? expires,
});

class ClaimCubit extends Cubit<ClaimState> {
  ClaimCubit(this.repository, this.review)
    : super((
        busy: false,
        entries: [],
        error: null,
        success: null,
        expires: null,
      ));
  final ClaimRepository repository;
  final bool review;

  Future<void> load() => run();

  Future<void> run([Future<void> Function()? operation]) async {
    if (state.busy) return;
    emit((
      busy: true,
      entries: state.entries,
      error: null,
      success: null,
      expires: null,
    ));
    var changed = false;
    try {
      if (operation != null) {
        await operation();
        changed = true;
      }
      final items = await repository.list(review: review);
      if (!isClosed) {
        emit((
          busy: false,
          entries: items,
          error: null,
          success: changed ? 'saved' : null,
          expires: null,
        ));
      }
    } catch (error) {
      if (!isClosed) {
        emit((
          busy: false,
          entries: state.entries,
          error: error is AuthFailure ? error.code : 'UNAVAILABLE',
          success: changed ? 'saved' : null,
          expires: null,
        ));
      }
    }
  }

  Future<void> check(String id) async {
    if (state.busy) return;
    emit((
      busy: true,
      entries: state.entries,
      error: null,
      success: null,
      expires: null,
    ));
    try {
      final expires = await repository.verifiedUntil(id);
      if (!isClosed) {
        emit((
          busy: false,
          entries: state.entries,
          error: null,
          success: null,
          expires: expires,
        ));
      }
    } catch (error) {
      if (!isClosed) {
        emit((
          busy: false,
          entries: state.entries,
          error: error is AuthFailure ? error.code : 'UNAVAILABLE',
          success: null,
          expires: null,
        ));
      }
    }
  }
}

class ClaimsScreen extends StatelessWidget {
  const ClaimsScreen({
    super.key,
    required this.copy,
    this.companyId,
    this.review = false,
  });
  final AppCopy copy;
  final String? companyId;
  final bool review;

  String _label(String key) => switch (key) {
    'pending' ||
    'submitted' ||
    'resubmit' => copy.local('Pending review', 'بانتظار المراجعة'),
    'needsEvidence' || 'requestEvidence' => copy.local(
      'Additional evidence required',
      'يلزم دليل إضافي',
    ),
    'approved' ||
    'approve' => copy.local('Approved decision', 'قرار بالموافقة'),
    'rejected' || 'reject' => copy.local('Rejected', 'مرفوض'),
    'revoked' || 'revoke' => copy.local('Revoked', 'ملغى'),
    'disputed' => copy.local('Disputed', 'محل نزاع'),
    'appealed' ||
    'appeal' => copy.local('Appeal under review', 'التظلم قيد المراجعة'),
    'correctionRequested' => copy.local(
      'Correction requested',
      'تم طلب التصحيح',
    ),
    _ => copy.unavailable,
  };

  String _error(String code) => switch (code) {
    'CLAIM_VERIFICATION_UNAVAILABLE' => copy.local(
      'Representation verification is unavailable in this environment.',
      'التحقق من التمثيل غير متاح في هذه البيئة.',
    ),
    'AUTH_REQUIRED' => copy.local(
      'Sign in to continue.',
      'سجّل الدخول للمتابعة.',
    ),
    'CLAIM_REVIEW_REQUIRED' || 'INDEPENDENT_REVIEW_REQUIRED' => copy.local(
      'An independent claim reviewer is required.',
      'يلزم مراجع مطالبات مستقل.',
    ),
    'TRUSTED_EVIDENCE_REQUIRED' => copy.local(
      'Current trusted evidence is required.',
      'يلزم دليل موثوق وساري.',
    ),
    'CLAIM_ALREADY_EXISTS' || 'CLAIM_UNAVAILABLE' => copy.local(
      'A claim already exists or this company is unavailable for claiming.',
      'توجد مطالبة مسبقة أو أن الشركة غير متاحة للمطالبة.',
    ),
    'REPRESENTATION_INACTIVE' => copy.local(
      'Representation is inactive.',
      'التمثيل غير نشط.',
    ),
    _ => copy.local('The request could not be completed.', 'تعذر إكمال الطلب.'),
  };

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        ClaimCubit(context.read<ClaimRepository>(), review)..load(),
    child: BlocBuilder<ClaimCubit, ClaimState>(
      builder: (context, state) {
        final cubit = context.read<ClaimCubit>();
        final repo = cubit.repository;
        final protectedEvidence = context.read<EvidenceRepository?>() != null;
        return WorkspacePage(
          icon: Icons.domain_verification_outlined,
          title: review
              ? copy.local('Review company claims', 'مراجعة مطالبات الشركات')
              : copy.local('Company representation', 'تمثيل الشركة'),
          children: [
            WorkspaceNotice(
              copy: copy,
              message: copy.local(
                protectedEvidence
                    ? 'Representation requires independent review of trusted evidence. Private evidence handling is available for local testing.'
                    : 'Representation requires independent review of trusted evidence. Document uploads are unavailable. Representation does not verify company information or professional licenses.',
                protectedEvidence
                    ? 'يتطلب التمثيل مراجعة مستقلة لدليل موثوق. معالجة الأدلة الخاصة متاحة للاختبار المحلي.'
                    : 'يتطلب التمثيل مراجعة مستقلة لدليل موثوق. رفع المستندات غير متاح. التمثيل لا يوثّق بيانات الشركة أو التراخيص المهنية.',
              ),
            ),
            if (state.busy) const LinearProgressIndicator(),
            if (state.error != null) Text(_error(state.error!)),
            if (state.success != null)
              Text(copy.local('Action recorded.', 'تم تسجيل الإجراء.')),
            if (state.expires != null)
              Text(
                copy.local(
                  'Verified at last check. Evidence expires ${MaterialLocalizations.of(context).formatMediumDate(state.expires!)}',
                  'التمثيل موثّق عند آخر تحقق. ينتهي الدليل في ${MaterialLocalizations.of(context).formatMediumDate(state.expires!)}',
                ),
              ),
            if (!state.busy)
              OutlinedButton(
                onPressed: cubit.load,
                child: Text(copy.local('Refresh', 'تحديث')),
              ),
            if (!review && companyId != null && !state.busy) ...[
              FilledButton(
                onPressed: () => cubit.run(() => repo.submit(companyId!)),
                child: Text(
                  copy.local(
                    'Request to represent this company',
                    'طلب تمثيل هذه الشركة',
                  ),
                ),
              ),
              OutlinedButton(
                onPressed: () => _confirm(
                  context,
                  copy.local('Dispute representation', 'الاعتراض على التمثيل'),
                  () => cubit.run(() => repo.dispute(companyId!)),
                ),
                child: Text(
                  copy.local(
                    'Dispute as organization admin',
                    'اعتراض بصفة مدير المؤسسة',
                  ),
                ),
              ),
            ],
            if (state.entries.isEmpty && !state.busy && state.error == null)
              Text(
                copy.local(
                  'No claims in this view.',
                  'لا توجد مطالبات في هذا العرض.',
                ),
              ),
            for (final entry in state.entries)
              ContentPanel(
                title: copy.local(entry.nameEn, entry.nameAr),
                children: [
                  Text(_label(entry.state)),
                  if (protectedEvidence && !state.busy)
                    WorkspaceLink(
                      label: copy.local('Private evidence', 'الأدلة الخاصة'),
                      onTap: () => openWorkspace(
                        context,
                        EvidenceScreen(
                          copy: copy,
                          claimId: entry.id,
                          reviewer: review,
                          canUpload:
                              !review &&
                              [
                                'pending',
                                'needsEvidence',
                              ].contains(entry.state),
                        ),
                      ),
                    ),
                  for (final step in entry.history) Text(_label(step)),
                  if (!state.busy && review)
                    ..._reviewActions(context, cubit, entry),
                  if (!state.busy && !review) ...[
                    if (entry.state == 'approved') ...[
                      OutlinedButton(
                        onPressed: () => cubit.check(entry.id),
                        child: Text(
                          copy.local(
                            'Check current authorization',
                            'تحقق من التفويض الحالي',
                          ),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () => cubit.run(
                          () => repo.action(entry.id, 'correction'),
                        ),
                        child: Text(
                          copy.local(
                            'Request company profile correction',
                            'طلب تصحيح ملف الشركة',
                          ),
                        ),
                      ),
                    ],
                    if (entry.state == 'needsEvidence')
                      OutlinedButton(
                        onPressed: () =>
                            cubit.run(() => repo.action(entry.id, 'resubmit')),
                        child: Text(
                          copy.local(
                            'Request another review',
                            'طلب مراجعة أخرى',
                          ),
                        ),
                      ),
                    if (entry.state == 'rejected' || entry.state == 'revoked')
                      OutlinedButton(
                        onPressed: () =>
                            cubit.run(() => repo.action(entry.id, 'appeal')),
                        child: Text(copy.local('Appeal', 'تظلم')),
                      ),
                  ],
                ],
              ),
          ],
        );
      },
    ),
  );

  Iterable<Widget> _reviewActions(
    BuildContext context,
    ClaimCubit cubit,
    ClaimEntry entry,
  ) sync* {
    if (entry.state != 'approved') {
      yield _decision(
        context,
        cubit,
        entry,
        'approve',
        'authorityConfirmed',
        copy.local('Approve verified authority', 'اعتماد التفويض الموثق'),
      );
      yield _decision(
        context,
        cubit,
        entry,
        'reject',
        'insufficientEvidence',
        copy.local('Reject for insufficient evidence', 'رفض لعدم كفاية الدليل'),
      );
      yield _decision(
        context,
        cubit,
        entry,
        'requestEvidence',
        'insufficientEvidence',
        copy.local('Request additional evidence', 'طلب دليل إضافي'),
      );
    }
    if (entry.state == 'approved' || entry.state == 'disputed') {
      yield _decision(
        context,
        cubit,
        entry,
        'revoke',
        'authorityWithdrawn',
        copy.local('Revoke representation', 'إلغاء التمثيل'),
      );
    }
  }

  Widget _decision(
    BuildContext context,
    ClaimCubit cubit,
    ClaimEntry entry,
    String action,
    String reason,
    String label,
  ) => OutlinedButton(
    onPressed: () => _confirm(
      context,
      label,
      () => cubit.run(() => cubit.repository.decide(entry.id, action, reason)),
    ),
    child: Text(label),
  );

  Future<void> _confirm(
    BuildContext context,
    String label,
    Future<void> Function() action,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label),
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
    if (confirm == true && context.mounted) await action();
  }
}
