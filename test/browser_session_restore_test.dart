import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';

final _api = Uri.parse('http://localhost/api/v1/');

void main() {
  test('restores with the browser cookie and logs out without a token body',
      () async {
    final paths = <String>[];
    final repository = HttpAuthRepository(
      _api,
      MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path.endsWith('/me')) {
          expect(request.headers['Authorization'], 'Bearer test-access');
          expect(request.headers['X-Index-Browser-Session'], isNull);
          return http.Response(jsonEncode({'name': 'Fixture', 'email': 'user@example.test'}), 200);
        }
        expect(request.headers['X-Index-Browser-Session'], '1');
        expect(jsonDecode(request.body), isEmpty);
        if (request.url.path.endsWith('/logout')) return http.Response('', 204);
        return http.Response(jsonEncode({'accessToken': 'test-access'}), 200);
      }),
      browserSession: true,
    );
    await repository.restoreBrowserSession();
    expect(repository.profile?.name, 'Fixture');
    await repository.signOut();
    expect(repository.profile, isNull);
    expect(paths, ['/api/v1/auth/refresh', '/api/v1/me', '/api/v1/auth/logout']);
  });

  test('expired or revoked browser sessions stay signed out', () async {
    final repository = HttpAuthRepository(
      _api,
      MockClient((request) async {
        expect(request.url.path, '/api/v1/auth/refresh');
        return http.Response('{"errorCode":"INVALID_SESSION"}', 401);
      }),
      browserSession: true,
    );
    await repository.restoreBrowserSession();
    expect(repository.profile, isNull);
  });
}
