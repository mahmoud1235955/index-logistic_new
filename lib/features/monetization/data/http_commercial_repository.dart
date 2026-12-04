import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../access/data/http_auth_repository.dart';
import '../domain/commercial_repository.dart';
import 'device_notifications.dart';

class HttpCommercialRepository
    implements
        CommercialRepository,
        NotificationUpdates,
        PaymentReceipts,
        DeviceControls,
        TradeBatchUpload {
  HttpCommercialRepository(this.auth) {
    auth.beforeSignOut = disableDevicePush;
  }
  final HttpAuthRepository auth;

  @override
  Future<CommercialRecord> stageTradeBatch(
    String name,
    Uint8List bytes,
    String license,
    String mapping,
  ) => auth.requestWithSession(
    'trade-explorer/admin/batches',
    (url) => http.MultipartRequest('POST', url)
      ..fields.addAll({'licenseReference': license, 'mapping': mapping})
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: name)),
  );
  late final _devices = DeviceNotifications(this);

  @override
  bool get devicePushConfigured => DeviceNotifications.configured;

  @override
  Future<void> enableDevicePush() => _devices.enable();

  @override
  Future<void> disableDevicePush() => _devices.disable();

  @override
  Future<Uint8List> receipt(String organization, String order) =>
      auth.privateBytesWithSession(
        'billing/organizations/$organization/receipts/$order',
        {},
      );

  @override
  Stream<int> unreadUpdates() async* {
    await for (final line in auth.eventLinesWithSession(
      'notifications/stream',
    )) {
      if (!line.startsWith('data:')) continue;
      final data = jsonDecode(line.substring(5).trim());
      if (data case {'unread': final int unread}) yield unread;
    }
  }

  @override
  Future<CommercialRecord> read(String path) =>
      auth.requestWithSession(path, (url) => http.Request('GET', url));

  @override
  Future<CommercialRecord> write(
    String method,
    String path,
    CommercialRecord data,
  ) => auth.requestWithSession(
    path,
    (url) => http.Request(method, url)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(data),
  );
}
