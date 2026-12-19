import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';

void main() {
  test(
    'native login persists only the rotating refresh token and logout deletes it',
    () async {
      String? stored;
      final NativeSessionStore store = (
        read: () async => stored,
        write: (token) async {
          stored = token;
        },
        delete: () async {
          stored = null;
        },
      );
      final client = MockClient((request) async {
        expect(request.headers['X-Index-Browser-Session'], isNull);
        switch (request.url.path) {
          case '/api/v1/auth/login':
            return http.Response(
              '{"accessToken":"access-1","refreshToken":"refresh-1"}',
              200,
            );
          case '/api/v1/auth/refresh':
            expect(jsonDecode(request.body), {'refreshToken': 'refresh-1'});
            return http.Response(
              '{"accessToken":"access-2","refreshToken":"refresh-2"}',
              200,
            );
          case '/api/v1/me':
            expect(
              request.headers['Authorization'],
              startsWith('Bearer access-'),
            );
            return http.Response(
              '{"name":"Native fixture","email":"fixture@example.test"}',
              200,
            );
          case '/api/v1/auth/logout':
            expect(jsonDecode(request.body), {'refreshToken': 'refresh-2'});
            return http.Response('', 204);
          default:
            throw StateError('Unexpected request');
        }
      });
      addTearDown(client.close);
      HttpAuthRepository open() => HttpAuthRepository(
        Uri.parse('https://example.test/api/v1/'),
        client,
        nativeSessionStore: store,
      );
      await open().signIn('fixture@example.test', 'test-password');
      expect(stored, 'refresh-1');
      final restarted = open();
      await restarted.restoreNativeSession();
      expect(restarted.profile?.name, 'Native fixture');
      expect(stored, 'refresh-2');
      await restarted.signOut();
      expect(stored, isNull);
      await restarted.restoreNativeSession();
      expect(restarted.profile, isNull);
    },
  );

  test(
    'native restore removes a revoked token but keeps it on network failure',
    () async {
      String? stored = 'refresh-1';
      final NativeSessionStore store = (
        read: () async => stored,
        write: (token) async {
          stored = token;
        },
        delete: () async {
          stored = null;
        },
      );
      var available = false;
      final client = MockClient((request) async {
        if (!available) throw http.ClientException('Offline');
        return http.Response('{"errorCode":"INVALID_SESSION"}', 401);
      });
      addTearDown(client.close);
      final repository = HttpAuthRepository(
        Uri.parse('https://example.test/api/v1/'),
        client,
        nativeSessionStore: store,
      );
      await repository.restoreNativeSession();
      expect(repository.profile, isNull);
      expect(stored, 'refresh-1');
      available = true;
      await repository.restoreNativeSession();
      expect(repository.profile, isNull);
      expect(stored, isNull);
    },
  );
}
