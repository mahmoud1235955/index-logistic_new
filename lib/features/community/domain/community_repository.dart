typedef CommunityRecord = Map<String, Object?>;

abstract interface class CommunityRepository {
  Future<CommunityRecord> posts(Map<String, String> filters);
  Future<CommunityRecord> read(String path);
  Future<CommunityRecord> write(
    String path,
    CommunityRecord body, {
    bool replace = false,
  });
}
