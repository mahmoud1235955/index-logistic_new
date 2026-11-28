typedef FreightRecord = Map<String, Object?>;

abstract interface class FreightRepository {
  Future<FreightRecord> read(String path);
  Future<FreightRecord> write(
    String path,
    FreightRecord body, {
    bool replace = false,
  });
}
