import 'dart:typed_data';

typedef FreightRecord = Map<String, Object?>;

abstract interface class FreightRepository {
  Future<FreightRecord> read(String path);
  Future<FreightRecord> write(
    String path,
    FreightRecord body, {
    bool replace = false,
  });
}

abstract interface class FreightDocuments {
  Future<Uint8List> downloadDocument(String path);
}
