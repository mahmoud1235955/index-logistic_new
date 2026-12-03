import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/localization/app_copy.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../domain/auth_repository.dart';

typedef _Enrollment = ({
  bool busy,
  String? secret,
  bool confirmed,
  String? error,
});

class _StaffEnrollmentCubit extends Cubit<_Enrollment> {
  _StaffEnrollmentCubit(this.repo)
    : super((busy: false, secret: null, confirmed: false, error: null));
  final StaffMfaRepository repo;

  Future<void> submit(String value) async {
    if (state.busy || state.confirmed || value.isEmpty) return;
    final secret = state.secret;
    emit((busy: true, secret: secret, confirmed: false, error: null));
    try {
      if (secret == null) {
        final key = await repo.beginStaffEnrollment(value);
        if (!isClosed) {
          emit((busy: false, secret: key, confirmed: false, error: null));
        }
      } else {
        await repo.confirmStaffEnrollment(value);
        if (!isClosed) {
          emit((busy: false, secret: null, confirmed: true, error: null));
        }
      }
    } on AuthFailure catch (error) {
      if (!isClosed) {
        emit((
          busy: false,
          secret: secret,
          confirmed: false,
          error: error.code,
        ));
      }
    }
  }
}

class StaffMfaScreen extends StatelessWidget {
  const StaffMfaScreen({super.key, required this.copy, required this.repo});
  final AppCopy copy;
  final StaffMfaRepository repo;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => _StaffEnrollmentCubit(repo),
    child: _StaffEnrollmentForm(copy),
  );
}

class _StaffEnrollmentForm extends StatefulWidget {
  const _StaffEnrollmentForm(this.copy);
  final AppCopy copy;

  @override
  State<_StaffEnrollmentForm> createState() => _StaffEnrollmentFormState();
}

class _StaffEnrollmentFormState extends State<_StaffEnrollmentForm> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<_StaffEnrollmentCubit, _Enrollment>(
    builder: (context, state) {
      final copy = widget.copy;
      final pending = state.secret != null;
      return WorkspacePage(
        icon: Icons.security_outlined,
        title: copy.local('Staff authenticator', 'مصادقة الموظفين'),
        children: [
          if (state.busy) const LinearProgressIndicator(),
          if (state.error != null)
            Text(switch (state.error) {
              'STAFF_REQUIRED' => copy.local(
                'This action requires a staff role.',
                'يتطلب هذا الإجراء صلاحية موظف.',
              ),
              'STAFF_MFA_ALREADY_ACTIVE' => copy.local(
                'An authenticator is already active.',
                'تطبيق المصادقة مفعّل بالفعل.',
              ),
              'STAFF_MFA_INVALID' => copy.local(
                'Check the current six-digit code.',
                'تحقق من الرمز الحالي المكون من ستة أرقام.',
              ),
              _ => copy.local(
                'Unable to complete setup. Check your session and try again.',
                'تعذر إكمال الإعداد. تحقق من جلستك وأعد المحاولة.',
              ),
            }),
          if (state.confirmed)
            Text(
              copy.local(
                'Staff authenticator enabled. Other sessions were signed out.',
                'تم تفعيل مصادقة الموظفين وإنهاء الجلسات الأخرى.',
              ),
            )
          else ...[
            if (state.secret case final secret?) ...[
              Text(
                copy.local(
                  'Enter this time-based setup key into your authenticator app. Keep it private.',
                  'أدخل مفتاح الإعداد الزمني التالي في تطبيق المصادقة وحافظ على سريته.',
                ),
              ),
              SelectableText(secret, textDirection: TextDirection.ltr),
            ],
            TextField(
              key: ValueKey(pending),
              controller: _input,
              obscureText: !pending,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: pending
                  ? TextInputType.number
                  : TextInputType.visiblePassword,
              decoration: InputDecoration(
                labelText: pending
                    ? copy.local('Six-digit code', 'الرمز المكون من ستة أرقام')
                    : copy.local('Current password', 'كلمة المرور الحالية'),
              ),
            ),
            FilledButton(
              onPressed: state.busy
                  ? null
                  : () {
                      final value = pending ? _input.text.trim() : _input.text;
                      _input.clear();
                      context.read<_StaffEnrollmentCubit>().submit(value);
                    },
              child: Text(
                pending
                    ? copy.local('Confirm setup', 'تأكيد الإعداد')
                    : copy.local('Start setup', 'بدء الإعداد'),
              ),
            ),
          ],
        ],
      );
    },
  );
}
