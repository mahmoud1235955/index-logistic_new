import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';
import 'package:index_logistic/features/access/domain/auth_repository.dart';
import 'package:index_logistic/features/data_import/data/http_import_repository.dart';

void main() {
  test('the data import client requires an authenticated session', () async {
    final auth = HttpAuthRepository(
      Uri.parse('http://127.0.0.1:3000/api/v1/'),
      MockClient(
        (_) async => throw StateError('Guest must not contact the API'),
      ),
    );
    await expectLater(
      HttpImportRepository(auth).access(),
      throwsA(isA<AuthFailure>()),
    );
  });
}
