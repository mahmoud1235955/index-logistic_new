import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../domain/commercial_repository.dart';

class DeviceNotifications {
  DeviceNotifications(this.repository);
  final CommercialRepository repository;
  StreamSubscription<String>? _subscription;
  String? _device;
  String? _token;
  Future<void>? _rotation;

  static const configured = bool.fromEnvironment('INDEX_TEST_PUSH');

  Future<void> enable() async {
    if (!configured) throw StateError('Test push is disabled');
    final platform = kIsWeb
        ? 'web'
        : switch (defaultTargetPlatform) {
            TargetPlatform.android => 'android',
            TargetPlatform.iOS => 'ios',
            _ => throw UnsupportedError('Push is unavailable on this platform'),
          };
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: String.fromEnvironment('INDEX_FCM_API_KEY'),
          appId: String.fromEnvironment('INDEX_FCM_APP_ID'),
          messagingSenderId: String.fromEnvironment('INDEX_FCM_SENDER_ID'),
          projectId: String.fromEnvironment('INDEX_FCM_PROJECT'),
          iosBundleId: String.fromEnvironment('INDEX_FCM_IOS_BUNDLE_ID'),
        ),
      );
    }
    final messaging = FirebaseMessaging.instance;
    final permission = await messaging.requestPermission();
    if (permission.authorizationStatus != AuthorizationStatus.authorized &&
        permission.authorizationStatus != AuthorizationStatus.provisional) {
      throw StateError('Push permission was not granted');
    }
    if (platform == 'ios' && await messaging.getAPNSToken() == null) {
      throw StateError('APNs registration is pending');
    }
    final token = await messaging.getToken(
      vapidKey: kIsWeb
          ? const String.fromEnvironment('INDEX_FCM_VAPID_KEY')
          : null,
    );
    if (token == null) throw StateError('Device token unavailable');
    final result = await repository.write('POST', 'notifications/devices', {
      'platform': platform,
      'token': token,
    });
    _device = result['id'] as String;
    _token = token;
    await _subscription?.cancel();
    _subscription = messaging.onTokenRefresh.listen((value) {
      _rotation = (_rotation ?? Future<void>.value())
          .then((_) => _rotate(value))
          .catchError((Object _) {});
    });
  }

  Future<void> _rotate(String value) async {
    final device = _device;
    final previous = _token;
    if (device == null || previous == null || previous == value) return;
    await repository.write('PUT', 'notifications/devices/$device/token', {
      'previousToken': previous,
      'token': value,
    });
    _token = value;
  }

  Future<void> disable() async {
    final subscription = _subscription;
    _subscription = null;
    final device = _device;
    try {
      await subscription?.cancel();
      await _rotation;
    } finally {
      _device = null;
      _token = null;
    }
    if (device != null) {
      await repository.write(
        'POST',
        'notifications/devices/$device/revoke',
        {},
      );
      await FirebaseMessaging.instance.deleteToken();
    }
  }
}
