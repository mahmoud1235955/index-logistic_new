import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';
import 'package:index_logistic/features/access/domain/auth_repository.dart';
import 'package:index_logistic/features/community/data/http_community_repository.dart';
import 'package:index_logistic/features/trade/data/http_tariffs.dart';

void main() {
  final url = Uri.parse('http://localhost/api/v1/');

  test(
    'community preserves the explicit release gate from guest reads',
    () async {
      final auth = HttpAuthRepository(
        url,
        MockClient(
          (_) async =>
              http.Response('{"errorCode":"COMMUNITY_LOCAL_ONLY"}', 503),
        ),
      );
      await expectLater(
        HttpCommunityRepository(auth).posts({}),
        throwsA(
          isA<AuthFailure>().having(
            (error) => error.code,
            'code',
            'COMMUNITY_LOCAL_ONLY',
          ),
        ),
      );
    },
  );

  test('calculator keeps missing production coverage unavailable', () async {
    final client = MockClient(
      (_) async => http.Response('{"errorCode":"CALCULATORS_LOCAL_ONLY"}', 503),
    );
    expect(await CalculatorApi(url, client).lookup('customs', {}), isNull);
  });
}
