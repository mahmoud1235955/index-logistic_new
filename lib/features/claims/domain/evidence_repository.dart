import 'dart:typed_data';

typedef EvidenceRecord = Map<String, Object?>;

abstract interface class EvidenceRepository {
  Future<List<EvidenceRecord>> documents(String? claimId);
  Future<void> upload(String claimId, Uint8List bytes);
  Future<void> action(String id, String action, [EvidenceRecord? data]);
  Future<Uint8List> download(String id);
}
