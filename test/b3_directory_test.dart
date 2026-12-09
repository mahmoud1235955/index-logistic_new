import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/catalog/domain/service_category.dart';
import 'package:index_logistic/features/catalog/presentation/catalog_screen.dart';
import 'package:index_logistic/features/directory/data/http_directory_repository.dart';
import 'package:index_logistic/features/directory/domain/directory_repository.dart';
import 'package:index_logistic/features/journeys/domain/local_workspace.dart';
import 'package:index_logistic/features/journeys/presentation/directory_workspace.dart';

final _url = Uri.parse('http://127.0.0.1:3000/api/v1/');

http.Response _json(Map<String, Object?> payload, [int status = 200]) =>
    http.Response(
      jsonEncode(payload),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  testWidgets('catalog uses server metadata and retries a failed load', (
    tester,
  ) async {
    var reads = 0;
    final api = HttpDirectoryRepository(
      _url,
      MockClient((request) async {
        expect(request.url.path, '/api/v1/catalog/categories');
        expect(request.url.queryParameters, {
          'limit': '35',
          'include': 'metadata',
        });
        if (++reads == 1) return _json({}, 503);
        return _json({
          'data': [
            {
              'id': 'CAT-01',
              'slug': 'importers',
              'nameAr': 'المستوردون',
              'nameEn': 'API Importers',
              'descriptionAr': 'بيانات المرجع',
              'descriptionEn': 'Reference metadata from the API.',
              'type': 'directory',
            },
          ],
          'nextCursor': null,
        });
      }),
    );
    await tester.pumpWidget(
      RepositoryProvider<CategoryRepository>.value(
        value: api,
        child: const MaterialApp(
          home: CatalogScreen(copy: AppCopy(AppLanguage.english)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final retry = find.text('Try again');
    expect(retry, findsOneWidget);
    expect(find.text('Importers'), findsNothing);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('catalog-search')),
      'المستوردون',
    );
    await tester.pumpAndSettle();
    expect(find.text('API Importers'), findsOneWidget);
    expect(reads, 2);
  });

  testWidgets('live directory uses public pagination and hides mock products', (
    tester,
  ) async {
    final searches = <Map<String, String>>[];
    final api = HttpDirectoryRepository(
      _url,
      MockClient((request) async {
        if (request.url.path == '/api/v1/directory/countries' ||
            request.url.path == '/api/v1/directory/companies') {
          return _json({'data': [], 'nextCursor': null});
        }
        expect(request.url.path, '/api/v1/directory/products');
        searches.add(request.url.queryParameters);
        if (request.url.queryParameters['q'] == 'missing') {
          return _json({'data': [], 'nextCursor': null});
        }
        final after = request.url.queryParameters['after'];
        return _json({
          'data': [
            {
              'id': after == null ? 'item-a' : 'item-b',
              'nameEn': after == null
                  ? 'Published product A'
                  : 'Published product B',
              'nameAr': 'منتج منشور',
              'hsClassifications': [],
            },
          ],
          'nextCursor': after == null ? 'cursor' : null,
        });
      }),
    );
    final workspace = LocalWorkspace();
    addTearDown(workspace.close);
    await tester.pumpWidget(
      RepositoryProvider<DirectoryRepository>.value(
        value: api,
        child: MaterialApp(
          home: DirectoryWorkspace(
            copy: const AppCopy(AppLanguage.english),
            workspace: workspace,
            sectors: const [],
            companies: const [],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Products'));
    await tester.pumpAndSettle();
    expect(find.text('Published product A'), findsOneWidget);
    expect(find.text('Sample strawberry product'), findsNothing);
    final more = find.text('Load more');
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Published product A'), findsOneWidget);
    expect(find.text('Published product B'), findsOneWidget);
    expect(searches[1], {'after': 'cursor'});
    await tester.enterText(
      find.byKey(const ValueKey('workspace-directory-search')),
      'missing',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(searches.last, {'q': 'missing'});
    expect(find.text('Published product A'), findsNothing);
    expect(find.text('Sample strawberry product'), findsNothing);
  });
}
