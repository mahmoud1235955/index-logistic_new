import 'access_flow.dart';

class AuthProfile {
  const AuthProfile({
    required this.name,
    required this.email,
    this.id,
    this.accountType,
    this.accountKind,
    this.countryCode,
    this.jobTitle,
    this.businessActivity,
    this.sectorIds = const [],
  });

  final String name;
  final String email;
  final String? id;
  final AccountType? accountType;
  final String? accountKind, countryCode, jobTitle, businessActivity;
  final List<String> sectorIds;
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
}

typedef AccountOption = ({String id, String nameEn, String nameAr});
typedef AccountOrganization = ({String id, String name, String role});
typedef AccountMember = ({
  String id,
  String name,
  String role,
  bool manageable,
});

abstract interface class BusinessAccountRepository {
  Future<({List<AccountOption> countries, List<AccountOption> sectors})>
  profileOptions();
  Future<AuthProfile> saveBusinessProfile(AuthProfile profile);
  Future<List<AccountOrganization>> organizations();
  Future<List<AccountMember>> organizationMembers(String id);
  Future<void> createOrganization(String name);
  Future<void> renameOrganization(String id, String name);
  Future<void> addOrganizationMember(String id, String email, String role);
  Future<void> removeOrganizationMember(String id, String memberId);
}
