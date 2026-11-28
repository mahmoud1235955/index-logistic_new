import 'access_flow.dart';

class AuthProfile {
  const AuthProfile({
    required this.name,
    required this.email,
    this.accountType,
  });

  final String name;
  final String email;
  final AccountType? accountType;
}

class AuthFailure implements Exception {
  const AuthFailure(this.code);
  final String code;
}

abstract interface class AuthRepository {
  AuthProfile? get profile;
  Future<void> register(String name, String email, String password);
  Future<void> verify(String code, String password);
  Future<AuthProfile> signIn(String email, String password);
  Future<void> requestReset(String email);
  Future<void> reset(String code, String password);
  Future<AuthProfile> saveProfile(String name, AccountType type);
  Future<void> signOut();
}

abstract interface class StaffMfaRepository {
  Future<AuthProfile> signInWithCode(
    String email,
    String password,
    String code,
  );
  Future<String> beginStaffEnrollment(String password);
  Future<void> confirmStaffEnrollment(String code);
}
