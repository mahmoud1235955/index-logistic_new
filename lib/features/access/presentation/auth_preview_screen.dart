import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/cubit/app_cubit.dart';
import '../../../app/cubit/app_state.dart';
import '../../../core/localization/app_copy.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/workspace_header.dart';
import '../../journeys/presentation/business_account_screen.dart';
import '../domain/access_flow.dart';
import '../domain/auth_repository.dart';
import 'access_brand.dart';
import 'access_copy.dart';
import 'cubit/access_cubit.dart';

class AuthPreviewScreen extends StatelessWidget {
  const AuthPreviewScreen({
    super.key,
    required this.initialStep,
    this.fromHome = false,
    this.signedOutRoot = false,
  });
  final AccessStep initialStep;
  final bool fromHome;
  final bool signedOutRoot;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => AccessCubit(
      initialStep: initialStep,
      repository: context.read<AuthRepository?>(),
    ),
    child: BlocBuilder<AppCubit, AppState>(
      builder: (context, appState) => BlocBuilder<AccessCubit, AccessState>(
        builder: (context, state) => _AuthBody(
          language: appState.language,
          state: state,
          fromHome: fromHome,
          signedOutRoot: signedOutRoot,
        ),
      ),
    ),
  );
}

class _AuthBody extends StatefulWidget {
  const _AuthBody({
    required this.language,
    required this.state,
    required this.fromHome,
    required this.signedOutRoot,
  });
  final AppLanguage language;
  final AccessState state;
  final bool fromHome;
  final bool signedOutRoot;
  @override
  State<_AuthBody> createState() => _AuthBodyState();
}

class _PasswordField extends StatefulWidget {
  const _PasswordField({
    super.key,
    required this.controller,
    required this.label,
    required this.copy,
    required this.validator,
  });

  final TextEditingController controller;
  final String label;
  final AccessCopy copy;
  final String? Function(String?) validator;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    keyboardType: TextInputType.visiblePassword,
    obscureText: !_visible,
    autocorrect: false,
    enableSuggestions: false,
    validator: widget.validator,
    textInputAction: TextInputAction.next,
    decoration: InputDecoration(
      labelText: widget.label,
      prefixIcon: const Icon(Icons.lock_outline),
      suffixIcon: TextFieldTapRegion(
        child: IconButton(
          tooltip: _visible
              ? widget.copy.text('Hide password', 'إخفاء كلمة المرور')
              : widget.copy.text('Show password', 'إظهار كلمة المرور'),
          icon: Icon(_visible ? Icons.visibility_off : Icons.visibility),
          onPressed: () => setState(() => _visible = !_visible),
        ),
      ),
    ),
  );
}

class _AuthBodyState extends State<_AuthBody> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _company = TextEditingController();
  final _code = TextEditingController();
  final _staffCode = TextEditingController();
  AccessCopy get copy => AccessCopy(widget.language);
  AccessCubit get cubit => context.read<AccessCubit>();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _company.dispose();
    _code.dispose();
    _staffCode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final isSignedOutEntry =
        widget.signedOutRoot && state.step == AccessStep.signIn;
    return PopScope(
      canPop: !widget.signedOutRoot,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading:
              isSignedOutEntry ||
                  (widget.signedOutRoot && state.step == AccessStep.signedIn)
              ? null
              : IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: state.busy
                      ? null
                      : () {
                          if (widget.signedOutRoot &&
                              state.step == AccessStep.signUp) {
                            cubit.goTo(AccessStep.signIn);
                            return;
                          }
                          if (state.step == AccessStep.signIn ||
                              state.step == AccessStep.signUp ||
                              state.step == AccessStep.signedIn) {
                            Navigator.of(context).pop();
                          } else {
                            cubit.back();
                          }
                        },
                  icon: const Icon(Icons.arrow_back),
                ),
          title: const AccessBrand(compact: true, inverse: true),
          centerTitle: false,
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) => Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.all(constraints.maxWidth < 500 ? 16 : 28),
                  child: Form(
                    key: _formKey,
                    child: AbsorbPointer(
                      absorbing: state.busy,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildStep(state),
                          if (isSignedOutEntry)
                            TextButton(
                              key: const ValueKey(
                                'signed-out-continue-as-guest',
                              ),
                              onPressed: () => Navigator.of(
                                context,
                              ).pushNamedAndRemoveUntil('/home', (_) => false),
                              child: Text(
                                copy.text(
                                  'Continue as guest',
                                  'المتابعة كزائر',
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStep(AccessState state) {
    final content = switch (state.step) {
      AccessStep.signIn => _credentials(isSignUp: false),
      AccessStep.signUp => _credentials(isSignUp: true),
      AccessStep.forgotPassword => _forgotPassword(),
      AccessStep.verification => _verification(),
      AccessStep.accountType => _accountType(state),
      AccessStep.profileSetup => _profileSetup(),
      AccessStep.resetPassword => _resetPassword(),
      AccessStep.signedIn => _signedIn(),
    };
    if (state.notice == AccessNotice.none &&
        state.feedback == null &&
        !state.busy) {
      return content;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.busy) const LinearProgressIndicator(),
        if (state.notice != AccessNotice.none || state.feedback != null)
          Semantics(
            liveRegion: true,
            child: _noticePanel(
              state.feedback == null
                  ? copy.notice(state.notice)
                  : copy.feedback(state.feedback!),
            ),
          ),
        const SizedBox(height: 16),
        content,
      ],
    );
  }

  Widget _heading(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      WorkspaceHeader(
        title: title,
        description: subtitle,
        icon: switch (widget.state.step) {
          AccessStep.signIn => Icons.login,
          AccessStep.signUp => Icons.person_add_alt_1_outlined,
          AccessStep.forgotPassword ||
          AccessStep.resetPassword => Icons.lock_reset,
          AccessStep.verification => Icons.mark_email_read_outlined,
          _ => Icons.manage_accounts_outlined,
        },
      ),
      const SizedBox(height: 16),
    ],
  );

  Widget _credentials({required bool isSignUp}) {
    final title = isSignUp ? copy.signUp : copy.signIn;
    final needsStaffCode =
        !isSignUp &&
        [
          'STAFF_MFA_REQUIRED',
          'STAFF_MFA_INVALID',
        ].contains(widget.state.feedback);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(
          title,
          cubit.connected
              ? copy.text('Index Logistics account', 'حساب إندكس لوجيستكس')
              : copy.localOnly,
        ),
        if (isSignUp) ...[
          _field(_name, copy.fullName, validator: _required),
          const SizedBox(height: 14),
        ],
        _field(
          _email,
          copy.email,
          keyboard: TextInputType.emailAddress,
          validator: _emailValidator,
        ),
        const SizedBox(height: 14),
        _passwordField(
          copy.password,
          validator: cubit.connected && !isSignUp
              ? _required
              : _passwordValidator,
        ),
        if (needsStaffCode) ...[
          const SizedBox(height: 14),
          _field(
            _staffCode,
            copy.text('Authenticator code', 'رمز تطبيق المصادقة'),
            keyboard: TextInputType.number,
            validator: (value) =>
                RegExp(r'^\d{6}$').hasMatch(value?.trim() ?? '')
                ? null
                : copy.text('Enter six digits', 'أدخل ستة أرقام'),
          ),
        ],
        if (!isSignUp)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => cubit.goTo(AccessStep.forgotPassword),
              child: Text(copy.forgot),
            ),
          ),
        const SizedBox(height: 12),
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: () async {
              if (!(_formKey.currentState?.validate() ?? false)) return;
              if (cubit.connected) {
                if (isSignUp) {
                  await cubit.register(_name.text, _email.text, _password.text);
                } else {
                  await cubit.signIn(
                    _email.text,
                    _password.text,
                    code: needsStaffCode ? _staffCode.text.trim() : null,
                  );
                }
                if (mounted && cubit.profile != null) {
                  _password.clear();
                  _staffCode.clear();
                  _name.text = cubit.profile!.name;
                }
                return;
              }
              if (isSignUp) {
                cubit.goTo(AccessStep.verification);
              } else {
                cubit.showNotice(AccessNotice.signInUnavailable);
                _showNotice(AccessNotice.signInUnavailable);
              }
            },
            child: Text(
              isSignUp && !cubit.connected ? copy.continueLabel : title,
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (!cubit.connected) _previewFootnote(),
        if (!isSignUp &&
            cubit.connected &&
            widget.state.feedback == 'EMAIL_UNVERIFIED')
          TextButton(
            onPressed: () => cubit.goTo(AccessStep.verification),
            child: Text(copy.verification),
          ),
        if (!isSignUp)
          TextButton(
            onPressed: () => cubit.goTo(AccessStep.signUp),
            child: Text(copy.signUp),
          ),
      ],
    );
  }

  Widget _forgotPassword() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(
        copy.forgot,
        cubit.connected
            ? copy.text(
                'Request a password reset code.',
                'اطلب رمزاً لتغيير كلمة المرور.',
              )
            : copy.localOnly,
      ),
      _field(
        _email,
        copy.email,
        keyboard: TextInputType.emailAddress,
        validator: _emailValidator,
      ),
      const SizedBox(height: 18),
      FilledButton(
        onPressed: () {
          if (!(_formKey.currentState?.validate() ?? false)) return;
          if (cubit.connected) {
            _code.clear();
            _password.clear();
            cubit.requestReset(_email.text);
          } else {
            _showNotice(AccessNotice.recoveryUnavailable);
          }
        },
        child: Text(
          cubit.connected
              ? copy.text('Request reset code', 'طلب رمز الاستعادة')
              : copy.continueLabel,
        ),
      ),
      const SizedBox(height: 20),
      if (!cubit.connected) _previewFootnote(),
    ],
  );

  Widget _verification() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(
        copy.verification,
        cubit.connected
            ? copy.text(
                'Enter the code from your email and your password.',
                'أدخل الرمز من بريدك الإلكتروني وكلمة المرور.',
              )
            : copy.verificationBody,
      ),
      if (cubit.connected) ...[
        _codeField(),
        const SizedBox(height: 14),
        _passwordField(copy.password, validator: _required),
      ] else
        _previewFootnote(),
      const SizedBox(height: 18),
      FilledButton(
        onPressed: () async {
          if (!cubit.connected) {
            cubit.goTo(AccessStep.accountType);
            return;
          }
          if (!(_formKey.currentState?.validate() ?? false)) return;
          await cubit.verify(_code.text.trim(), _password.text);
          if (mounted && cubit.state.step == AccessStep.signIn) {
            _code.clear();
            _password.clear();
          }
        },
        child: Text(cubit.connected ? copy.verification : copy.accessPreview),
      ),
    ],
  );

  Widget _accountType(AccessState state) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(
        copy.accountType,
        cubit.connected
            ? copy.text(
                'Choose how you use Index Logistics.',
                'اختر طريقة استخدامك لإندكس لوجيستكس.',
              )
            : copy.localOnly,
      ),
      RadioGroup<AccountType>(
        groupValue: state.accountType,
        onChanged: (value) {
          if (value != null) cubit.selectAccountType(value);
        },
        child: Column(
          children: AccountType.values
              .map(
                (type) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: RadioListTile<AccountType>(
                    value: type,
                    title: Text(copy.accountTypeLabel(type)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                      side: BorderSide(color: AppTokens.of(context).line),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ),
      const SizedBox(height: 10),
      FilledButton(
        onPressed: state.accountType == null
            ? null
            : () => cubit.goTo(AccessStep.profileSetup),
        child: Text(
          cubit.connected
              ? copy.text('Continue', 'متابعة')
              : copy.continueLabel,
        ),
      ),
      const SizedBox(height: 20),
      if (!cubit.connected) _previewFootnote(),
    ],
  );

  Widget _profileSetup() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(
        copy.profileSetup,
        cubit.connected
            ? copy.text(
                'Update your name and account type.',
                'حدّث اسمك ونوع حسابك.',
              )
            : copy.profileBody,
      ),
      _field(_name, copy.fullName, validator: _required),
      const SizedBox(height: 14),
      if (!cubit.connected) _field(_company, copy.company),
      const SizedBox(height: 18),
      FilledButton(
        onPressed: () {
          if (!(_formKey.currentState?.validate() ?? false)) return;
          if (cubit.connected) {
            cubit.saveProfile(_name.text);
          } else {
            _showNotice(AccessNotice.profilePreview);
          }
        },
        child: Text(
          cubit.connected
              ? copy.text('Save profile', 'حفظ الملف')
              : copy.continueLabel,
        ),
      ),
      const SizedBox(height: 20),
      if (!cubit.connected) _previewFootnote(),
    ],
  );

  Widget _codeField() => _field(
    _code,
    copy.text('Email code', 'رمز البريد'),
    obscure: true,
    validator: _required,
  );

  Widget _resetPassword() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(
        copy.text('Reset password', 'تغيير كلمة المرور'),
        copy.text(
          'Use the code from your email.',
          'استخدم الرمز من بريدك الإلكتروني.',
        ),
      ),
      _codeField(),
      const SizedBox(height: 14),
      _passwordField(
        copy.text('New password', 'كلمة المرور الجديدة'),
        validator: _passwordValidator,
      ),
      const SizedBox(height: 18),
      FilledButton(
        onPressed: () async {
          if (!(_formKey.currentState?.validate() ?? false)) return;
          await cubit.reset(_code.text.trim(), _password.text);
          if (mounted && cubit.state.step == AccessStep.signIn) {
            _code.clear();
            _password.clear();
          }
        },
        child: Text(copy.text('Reset password', 'تغيير كلمة المرور')),
      ),
    ],
  );

  Widget _signedIn() {
    final profile = cubit.profile;
    if (profile == null) return _credentials(isSignUp: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(profile.name, profile.email),
        FilledButton(
          onPressed: () {
            final navigator = Navigator.of(context);
            if (widget.fromHome) {
              navigator.pop();
            } else {
              navigator.pushNamedAndRemoveUntil('/home', (_) => false);
            }
          },
          child: Text(copy.text('Open Home', 'فتح الرئيسية')),
        ),
        TextButton(
          onPressed: () {
            BusinessAccountScreen.openFor(
              context,
              AppCopy(widget.language),
              cubit.repository,
            );
          },
          child: Text(copy.text('Edit profile', 'تعديل الملف')),
        ),
        TextButton(
          onPressed: () async {
            final access = cubit;
            await access.signOut();
            if (!mounted ||
                access.profile != null ||
                access.state.step != AccessStep.signIn) {
              return;
            }
            Navigator.of(
              context,
            ).pushNamedAndRemoveUntil('/signed-out', (_) => false);
          },
          child: Text(copy.text('Sign out', 'تسجيل الخروج')),
        ),
      ],
    );
  }

  Widget _passwordField(
    String label, {
    required String? Function(String?) validator,
  }) => _PasswordField(
    key: ValueKey(widget.state.step),
    controller: _password,
    label: label,
    copy: copy,
    validator: validator,
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    String? Function(String?)? validator,
    TextInputType? keyboard,
    bool obscure = false,
    String? hint,
  }) => TextFormField(
    controller: controller,
    keyboardType: keyboard,
    obscureText: obscure,
    validator: validator,
    textInputAction: TextInputAction.next,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(
        obscure
            ? Icons.lock_outline
            : keyboard == TextInputType.emailAddress
            ? Icons.alternate_email
            : null,
      ),
    ),
  );

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? copy.required : null;
  String? _emailValidator(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return copy.required;
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)
        ? null
        : copy.invalidEmail;
  }

  String? _passwordValidator(String? value) {
    if (value == null || value.isEmpty) return copy.required;
    if (!cubit.connected) return value.length >= 8 ? null : copy.shortPassword;
    return value.length >= 12 && value.length <= 128
        ? null
        : copy.text('Use 12–128 characters.', 'استخدم من 12 إلى 128 حرفاً.');
  }

  Widget _previewFootnote() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppTokens.of(context).canvas,
      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, color: AppTokens.of(context).green),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            copy.localOnly,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    ),
  );

  Widget _noticePanel(String text) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppTokens.of(context).greenSoft,
      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
      border: Border.all(color: AppTokens.of(context).green),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, color: AppTokens.of(context).green),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );

  void _showNotice(AccessNotice notice) {
    cubit.showNotice(notice);
  }
}
