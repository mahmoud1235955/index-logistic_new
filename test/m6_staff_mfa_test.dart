import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';
import 'package:index_logistic/features/access/presentation/cubit/access_cubit.dart';

void main() {
  test(
    'staff sign-in waits for the authenticator and never persists the code',
    () async {
      final bodies = <Map>[];
      final repository = HttpAuthRepository(
        Uri.parse('http://127.0.0.1/api/v1/'),
        MockClient((request) async {
          if (request.url.path.endsWith('/auth/login')) {
            final body = jsonDecode(request.body) as Map;
            bodies.add(body);
            if (body['staffCode'] != '012345') {
              return http.Response('{"errorCode":"STAFF_MFA_REQUIRED"}', 401);
            }
            return http.Response(
              '{"accessToken":"local-access","refreshToken":"local-refresh"}',
              200,
            );
          }
          if (request.url.path.endsWith('/me')) {
            expect(request.headers['authorization'], 'Bearer local-access');
            return http.Response(
              '{"name":"Test staff","email":"staff@example.test"}',
              200,
            );
          }
          return http.Response('{"errorCode":"UNAVAILABLE"}', 503);
        }),
      );
      final cubit = AccessCubit(repository: repository);
      addTearDown(cubit.close);
      await cubit.signIn('staff@example.test', 'fixture-password');
      expect(cubit.state.feedback, 'STAFF_MFA_REQUIRED');
      expect(repository.profile, isNull);
      await cubit.signIn(
        'staff@example.test',
        'fixture-password',
        code: '012345',
      );
      expect(repository.profile?.name, 'Test staff');
      expect(bodies.first.containsKey('staffCode'), isFalse);
      expect(bodies.last['staffCode'], '012345');
    },
  );
}
