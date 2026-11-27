import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';
import 'package:index_logistic/features/data_import/data/http_import_repository.dart';
import 'package:index_logistic/features/data_import/domain/import_repository.dart';
import 'package:index_logistic/features/data_import/presentation/import_workspace.dart';

void main() {
  testWidgets('the import workspace requires an authenticated session', (
    tester,
  ) async {
    final auth = HttpAuthRepository(
      Uri.parse('http://127.0.0.1:3000/api/v1/'),
      MockClient(
        (_) async => throw StateError('Guest must not send an upload'),
      ),
    );
    await tester.pumpWidget(
      RepositoryProvider<ImportRepository>.value(
        value: HttpImportRepository(auth),
        child: const MaterialApp(
          home: ImportWorkspace(copy: AppCopy(AppLanguage.english)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sign in to use data imports.'), findsOneWidget);
    expect(find.text('Upload for mapping'), findsNothing);
    expect(find.text('Approve and publish'), findsNothing);
  });
}
