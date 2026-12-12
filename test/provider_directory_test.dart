import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/catalog/data/local_category_repository.dart';
import 'package:index_logistic/features/directory/data/http_directory_repository.dart';
import 'package:index_logistic/features/directory/domain/directory_repository.dart';
import 'package:index_logistic/features/journeys/domain/commercial_models.dart';
import 'package:index_logistic/features/journeys/domain/local_workspace.dart';
import 'package:index_logistic/features/journeys/presentation/category_workspace.dart';
import 'package:index_logistic/features/journeys/presentation/quote_workspace.dart';

void main() {
  const specialists = {
    'CAT-04': FreightService.insurance,
    'CAT-05': FreightService.inspection,
    'CAT-07': FreightService.storage,
    'CAT-18': FreightService.packaging,
  };
  for (final id in [
    'CAT-08',
    'CAT-11',
    'CAT-12',
    'CAT-17',
    ...specialists.keys,
  ]) {
    testWidgets(
      '$id scopes provider queries and opens an authorized draft path',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 1150));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final requests = <Map<String, String>>[];
        final directory = HttpDirectoryRepository(
          Uri.parse('http://example.test/api/v1/'),
          MockClient((request) async {
            if (request.url.path.endsWith('countries')) {
              return _json({
                'data': [
                  {'code': 'EG', 'nameEn': 'Egypt', 'nameAr': 'مصر'},
                ],
              });
            }
            expect(request.url.path, '/api/v1/directory/companies');
            requests.add(request.url.queryParameters);
            final page = request.url.queryParameters['after'];
            final query = request.url.queryParameters['q'];
            final result = {
              'data': [
                if (query != 'missing')
                  _company(
                    page == null ? 'Eligible provider' : 'Provider page 2',
                    id,
                  ),
                _company('Unrelated company', 'CAT-02'),
              ],
              'nextCursor': page == null && query == null
                  ? 'next-provider'
                  : null,
            };
            return _json(result);
          }),
        );
        final workspace = LocalWorkspace();
        addTearDown(workspace.close);
        final category = const LocalCategoryRepository().categories.firstWhere(
          (item) => item.id == id,
        );
        await tester.pumpWidget(
          RepositoryProvider<DirectoryRepository>.value(
            value: directory,
            child: MaterialApp(
              home: Scaffold(
                body: CategoryWorkspaceEntry(
                  copy: const AppCopy(AppLanguage.english),
                  category: category,
                  workspace: (session: workspace, sectors: [], companies: []),
                ),
              ),
            ),
          ),
        );
        expect(
          find.byKey(const ValueKey('category-workspace-entry')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('category-provider-directory')),
        );
        await tester.pumpAndSettle();
        expect(requests.single, {'category': id});
        expect(find.text('Eligible provider'), findsOneWidget);
        expect(find.text('Unrelated company'), findsNothing);
        expect(find.widgetWithText(ChoiceChip, 'Products'), findsNothing);

        await tester.tap(find.text('Advanced filters'));
        await tester.pumpAndSettle();
        final country = find.widgetWithText(OutlinedButton, 'All').last;
        await tester.ensureVisible(country);
        await tester.tap(country);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('Egypt'),
          ),
        );
        await tester.pumpAndSettle();
        expect(requests.last, {'category': id, 'country': 'EG'});

        final more = find.text('Load more');
        await tester.ensureVisible(more);
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(requests.last, {
          'category': id,
          'country': 'EG',
          'after': 'next-provider',
        });
        expect(find.text('Provider page 2'), findsOneWidget);

        final search = find.byKey(const ValueKey('workspace-directory-search'));
        await tester.ensureVisible(search);
        await tester.enterText(search, 'missing');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(requests.last, {
          'category': id,
          'country': 'EG',
          'q': 'missing',
        });
        expect(
          find.text('No published providers match these filters.'),
          findsOneWidget,
        );
        await tester.enterText(search, 'Eligible');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        final profile = find.text('Open company profile');
        await tester.ensureVisible(profile);
        await tester.tap(profile);
        await tester.pumpAndSettle();
        expect(
          find.text('No license verification recorded here'),
          findsOneWidget,
        );
        final draft = find.text('Prepare freight quotation draft');
        await tester.ensureVisible(draft);
        await tester.tap(draft);
        await tester.pumpAndSettle();
        final quote = tester.widget<QuoteWorkspace>(
          find.byType(QuoteWorkspace),
        );
        expect(quote.recipient?.name, 'Eligible provider');
        if (id == 'CAT-08' || id == 'CAT-11') {
          expect(quote.savedDraft?.mode, FreightMode.road);
        }
        if (specialists[id] case final service?) {
          expect(quote.savedDraft?.services, {service});
        }
      },
    );
  }
}

http.Response _json(Map<String, Object?> body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object?> _company(String name, String category) => {
  'id': name,
  'nameEn': name,
  'nameAr': 'مقدم خدمة',
  'activityEn': 'Provider',
  'activityAr': 'خدمة',
  'country': {'code': 'EG', 'nameEn': 'Egypt', 'nameAr': 'مصر'},
  'categories': [
    {'id': category},
  ],
  'sectors': [],
  'products': [],
  'branches': [],
};
