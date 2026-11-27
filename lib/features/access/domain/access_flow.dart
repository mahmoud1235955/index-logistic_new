import 'package:equatable/equatable.dart';

enum AccessStep {
  signIn,
  signUp,
  forgotPassword,
  verification,
  accountType,
  profileSetup,
  resetPassword,
  signedIn,
}

enum AccessNotice {
  none,
  signInUnavailable,
  recoveryUnavailable,
  verificationPreview,
  profilePreview,
}

enum AccountType { importer, exporter, serviceProvider }

class AccessState extends Equatable {
  const AccessState({
    this.step = AccessStep.signIn,
    this.notice = AccessNotice.none,
    this.accountType,
    this.busy = false,
    this.feedback,
  });

  final AccessStep step;
  final AccessNotice notice;
  final AccountType? accountType;
  final bool busy;
  final String? feedback;

  AccessState copyWith({
    AccessStep? step,
    AccessNotice? notice,
    AccountType? accountType,
    bool? busy,
    String? feedback,
  }) => AccessState(
    step: step ?? this.step,
    notice: notice ?? this.notice,
    accountType: accountType ?? this.accountType,
    busy: busy ?? this.busy,
    feedback: feedback,
  );

  @override
  List<Object?> get props => [step, notice, accountType, busy, feedback];
}
