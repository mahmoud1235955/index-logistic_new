import 'dart:typed_data';

typedef CommercialRecord = Map<String, Object?>;

abstract interface class CommercialRepository {
  Future<CommercialRecord> read(String path);
  Future<CommercialRecord> write(
    String method,
    String path,
    CommercialRecord data,
  );
}

abstract interface class NotificationUpdates {
  Stream<int> unreadUpdates();
}

abstract interface class PaymentReceipts {
  Future<Uint8List> receipt(String organization, String order);
}

abstract interface class DeviceControls {
  bool get devicePushConfigured;
  Future<void> enableDevicePush();
  Future<void> disableDevicePush();
}

abstract interface class TradeBatchUpload {
  Future<CommercialRecord> stageTradeBatch(
    String name,
    Uint8List bytes,
    String license,
    String mapping,
  );
}
