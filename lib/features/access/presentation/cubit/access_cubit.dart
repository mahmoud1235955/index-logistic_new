import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/access_flow.dart';
import '../../domain/auth_repository.dart';

class AccessCubit extends Cubit<AccessState> {
  AccessCubit({AccessStep initialStep = AccessStep.signIn, this.repository})
    : super(
        AccessState(
          step: repository?.profile == null ? initialStep : AccessStep.signedIn,
          accountType: repository?.profile?.accountType,
        ),
      );

  final AuthRepository? repository;
  bool get connected => repository != null;
  AuthProfile? get profile => repository?.profile;

  void goTo(AccessStep step) {
    if (!state.busy) {
      emit(state.copyWith(step: step, notice: AccessNotice.none));
    }
  }

  void back() {
    final previous = switch (state.step) {
      AccessStep.signIn || AccessStep.signUp => null,
      AccessStep.forgotPassword => AccessStep.signIn,
      AccessStep.verification => AccessStep.signUp,
      AccessStep.accountType =>
        connected ? AccessStep.signedIn : AccessStep.verification,
      AccessStep.profileSetup => AccessStep.accountType,
      AccessStep.resetPassword => AccessStep.forgotPassword,
      AccessStep.signedIn => null,
    };
    if (previous != null) goTo(previous);
  }

  void selectAccountType(AccountType type) =>
      emit(state.copyWith(accountType: type, notice: AccessNotice.none));

  void showNotice(AccessNotice notice) => emit(state.copyWith(notice: notice));

  Future<void> register(String name, String email, String password) =>
      _perform(() async {
        await repository!.register(name, email, password);
        return AccessStep.verification;
      }, feedback: 'REQUEST_ACCEPTED');

  Future<void> verify(String code, String password) => _perform(() async {
    await repository!.verify(code, password);
    return AccessStep.signIn;
  }, feedback: 'EMAIL_VERIFIED');

  Future<void> signIn(String email, String password, {String? code}) =>
      _perform(() async {
        final auth = repository!;
        final profile = code != null && auth is StaffMfaRepository
            ? await (auth as StaffMfaRepository).signInWithCode(
                email,
                password,
                code,
              )
            : await auth.signIn(email, password);
        return auth is! BusinessAccountRepository && profile.accountType == null
            ? AccessStep.accountType
            : AccessStep.signedIn;
      });

  Future<void> requestReset(String email) => _perform(() async {
    await repository!.requestReset(email);
    return AccessStep.resetPassword;
  }, feedback: 'REQUEST_ACCEPTED');

  Future<void> reset(String code, String password) => _perform(() async {
    await repository!.reset(code, password);
    return AccessStep.signIn;
  }, feedback: 'PASSWORD_RESET');

  Future<void> saveProfile(String name) => _perform(() async {
    await repository!.saveProfile(name, state.accountType!);
    return AccessStep.signedIn;
  });

  Future<void> signOut() => _perform(() async {
    await repository!.signOut();
    return AccessStep.signIn;
  });

  Future<void> _perform(
    Future<AccessStep> Function() work, {
    String? feedback,
  }) async {
    if (!connected || state.busy) return;
    emit(state.copyWith(busy: true, notice: AccessNotice.none));
    try {
      final step = await work();
      if (!isClosed) {
        emit(
          AccessState(
            step: step,
            accountType: profile?.accountType,
            feedback: feedback,
          ),
        );
      }
    } on AuthFailure catch (error) {
      if (!isClosed) {
        emit(
          state.copyWith(
            busy: false,
            step: error.code == 'INVALID_SESSION' && profile == null
                ? AccessStep.signIn
                : null,
            feedback: error.code,
          ),
        );
      }
    }
  }
}
