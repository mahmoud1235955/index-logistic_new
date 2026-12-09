import 'dart:typed_data';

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

abstract interface class CommunityMediaRepository {
  Future<void> uploadAttachment(String path, Uint8List bytes, String mime);
  Future<Uint8List> downloadAttachment(String path, String mime);
}
