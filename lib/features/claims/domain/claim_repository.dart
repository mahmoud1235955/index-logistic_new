typedef ClaimEntry = ({
  String id,
  String state,
  String nameAr,
  String nameEn,
  List<String> history,
});

abstract interface class ClaimRepository {
  Future<List<ClaimEntry>> list({required bool review});
  Future<void> submit(String companyId);
  Future<void> dispute(String companyId);
  Future<void> action(String id, String action);
  Future<void> decide(String id, String action, String reason);
  Future<DateTime> verifiedUntil(String id);
}
