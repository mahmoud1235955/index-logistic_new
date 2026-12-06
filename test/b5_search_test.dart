import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/app.dart';
import 'package:index_logistic/app/cubit/app_cubit.dart';
import 'package:index_logistic/core/widgets/index_search_field.dart';
import 'package:index_logistic/features/directory/data/http_directory_repository.dart';
import 'package:index_logistic/features/home/presentation/home_screen.dart';
import 'package:index_logistic/features/search/domain/search_repository.dart';
import 'package:index_logistic/features/search/presentation/search_cubit.dart';

final _base = Uri.parse('http://127.0.0.1:3000/api/v1/');

http.Response _response(List<Map<String, String>> rows, [String? cursor]) =>
    http.Response(
      jsonEncode({'data': rows, 'nextCursor': cursor}),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  testWidgets(
    'global search fits the approved widths at 200% text in LTR and RTL',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final client = MockClient(
        (request) async => request.url.path.endsWith('/countries')
            ? _response([])
            : _response([
                {
                  'id': 'fixture',
                  'type': 'product',
                  'nameEn': 'Fixture product',
                  'nameAr': 'منتج اختبار',
                },
              ]),
      );
      addTearDown(client.close);
      final api = HttpDirectoryRepository(_base, client);
      for (final width in [360.0, 390.0, 768.0, 1024.0, 1440.0]) {
        for (final arabic in [false, true]) {
          tester.view.physicalSize = Size(width, 900);
          await tester.pumpWidget(
            IndexLogisticsApp(
              key: ValueKey((width, arabic)),
              searchRepository: api,
            ),
          );
          await tester.pumpAndSettle();
          if (arabic) {
            tester
                .element(find.byType(HomeScreen))
                .read<AppCubit>()
                .toggleLanguage();
            await tester.pumpAndSettle();
          }
          await tester.tap(find.byKey(const ValueKey('global-search')));
          await tester.pumpAndSettle();
          final field = find.descendant(
            of: find.byType(IndexSearchField),
            matching: find.byType(TextField),
          );
          await tester.enterText(field, 'fixture');
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pump(const Duration(milliseconds: 280));
          await tester.pumpAndSettle();
          expect(
            find.text(arabic ? 'منتج اختبار' : 'Fixture product'),
            findsOneWidget,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'Width $width, Arabic $arabic',
          );
        }
      }
    },
  );

  testWidgets(
    'global search groups results and accepts a searchable country filter',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final queries = <Map<String, String>>[];
      final api = HttpDirectoryRepository(
        _base,
        MockClient((request) async {
          if (request.url.path.endsWith('/countries')) {
            return _response([
              {'code': 'EG', 'nameEn': 'Egypt', 'nameAr': 'مصر'},
            ]);
          }
          queries.add(request.url.queryParameters);
          return _response([
            {
              'id': 'hs',
              'type': 'hsCode',
              'nameEn': 'Fixture tariff',
              'nameAr': 'تعريفة اختبار',
              'code': '100590',
            },
            {
              'id': 'product',
              'type': 'product',
              'nameEn': 'Fixture corn',
              'nameAr': 'ذرة اختبار',
            },
          ]);
        }),
      );
      await tester.pumpWidget(IndexLogisticsApp(searchRepository: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('global-search')));
      await tester.pumpAndSettle();
      final input = find.descendant(
        of: find.byType(IndexSearchField),
        matching: find.byType(TextField),
      );
      expect(input, findsOneWidget);
      await tester.enterText(input, '١٠٠٥٩٠');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump(const Duration(milliseconds: 280));
      await tester.pumpAndSettle();
      expect(queries.last['q'], '١٠٠٥٩٠');
      expect(find.text('Fixture tariff'), findsOneWidget);
      expect(find.text('Fixture corn'), findsOneWidget);
      expect(find.text('HS Codes'), findsNWidgets(2));
      final filters = find.byKey(const ValueKey('discover-advanced-filters'));
      await tester.tap(filters);
      await tester.pumpAndSettle();
      final country = find.byKey(const ValueKey('search-country-filter'));
      await tester.tap(
        find.descendant(of: country, matching: find.text('All')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Find an option'),
        'EG',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Egypt'));
      await tester.pumpAndSettle();
      expect(queries.last['country'], 'EG');
      final sector = find.byKey(const ValueKey('search-sector-filter'));
      await tester.ensureVisible(sector);
      await tester.tap(find.descendant(of: sector, matching: find.text('All')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Find an option'),
        'SEC-01',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food & agricultural produce'));
      await tester.pumpAndSettle();
      expect(queries.last['sector'], 'SEC-01');
    },
  );

  testWidgets(
    'Home search opens Discover with the exact category code and a filter sheet',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = HttpDirectoryRepository(
        _base,
        MockClient((request) async {
          if (request.url.path.endsWith('/countries')) return _response([]);
          expect(request.url.path, '/api/v1/search');
          expect(request.url.queryParameters['q'], 'CAT-03');
          expect(request.url.queryParameters['type'], 'category');
          return _response([
            {
              'id': 'CAT-03',
              'type': 'category',
              'nameAr': 'قسم اختبار',
              'nameEn': 'Server category',
            },
            {
              'id': 'CAT-04',
              'type': 'category',
              'nameAr': 'قسم قريب',
              'nameEn': 'Fuzzy category',
            },
          ]);
        }),
      );
      await tester.pumpWidget(IndexLogisticsApp(searchRepository: api));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-page-scroll')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('global-search')));
      await tester.pumpAndSettle();
      final field = find
          .descendant(
            of: find.byType(IndexSearchField),
            matching: find.byType(TextField),
          )
          .first;
      await tester.enterText(field, 'CAT-03');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('discover-page-scroll')),
        findsOneWidget,
      );
      expect(find.text('CAT-03'), findsOneWidget);
      expect(find.text('Server category'), findsOneWidget);
      expect(find.text('Fuzzy category'), findsNothing);
      expect(find.text('Service category · CAT-03'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('discover-catalog-shortcut')),
        findsOneWidget,
      );
      expect(find.text('Browse the catalog'), findsOneWidget);
      expect(find.byKey(const ValueKey('search-activity')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('discover-advanced-filters')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('search-activity')), findsOneWidget);
      expect(find.byType(BottomSheet), findsOneWidget);
    },
  );

  test(
    'the search Cubit sends typed filters and preserves page order',
    () async {
      final seen = <Map<String, String>>[];
      var pageAttempts = 0;
      final api = HttpDirectoryRepository(
        _base,
        MockClient((request) async {
          final query = request.url.queryParameters;
          seen.add(query);
          final second = query['after'] != null;
          if (second && ++pageAttempts == 1) {
            return http.Response('{"errorCode":"SEARCH_BUSY"}', 429);
          }
          return _response([
            if (second)
              {
                'id': 'a',
                'type': 'company',
                'nameEn': 'Fixture',
                'nameAr': 'اختبار',
                'verification': 'verified',
              },
            {
              'id': second ? 'b' : 'a',
              'type': 'company',
              'nameEn': 'Fixture',
              'nameAr': 'اختبار',
              'verification': 'verified',
            },
          ], second ? null : 'next-page');
        }),
      );
      final cubit = SearchCubit(api);
      addTearDown(cubit.close);
      const filters = SearchFilters(
        query: 'shipments',
        entity: SearchEntity.company,
        country: 'EG',
        sector: 'SEC-01',
        activity: 'storage',
        verification: SearchVerification.verified,
      );
      var done = cubit.stream.firstWhere((state) => !state.loading);
      cubit.change(filters);
      await done;
      done = cubit.stream.firstWhere((state) => !state.loading);
      cubit.more();
      await done;
      expect(cubit.state.failed, isTrue);
      expect(cubit.state.next, 'next-page');
      expect(cubit.state.results.map((row) => row.id), ['a']);
      done = cubit.stream.firstWhere((state) => !state.loading);
      cubit.retry();
      await done;
      expect(seen.first, {
        'q': 'shipments',
        'type': 'company',
        'country': 'EG',
        'sector': 'SEC-01',
        'activity': 'storage',
        'verification': 'verified',
      });
      expect(seen.last['after'], 'next-page');
      expect(cubit.state.results.map((row) => row.id), ['a', 'b']);
      expect(cubit.state.next, isNull);
    },
  );

  test(
    'rapid edits coalesce and an older response cannot replace an empty result',
    () async {
      final old = Completer<http.Response>();
      final oldStarted = Completer<void>();
      final requests = <String>[];
      final api = HttpDirectoryRepository(
        _base,
        MockClient((request) async {
          final query = request.url.queryParameters['q']!;
          requests.add(query);
          if (query == 'older search') {
            oldStarted.complete();
            return old.future;
          }
          return _response([]);
        }),
      );
      final cubit = SearchCubit(api);
      addTearDown(cubit.close);
      cubit.change(const SearchFilters(query: 'older search'));
      await oldStarted.future;
      final current = cubit.stream.firstWhere((state) => !state.loading);
      cubit.query('new');
      cubit.query('newer');
      cubit.query('newest');
      await current;
      old.complete(
        _response([
          {
            'id': 'prior',
            'type': 'product',
            'nameAr': 'قديم',
            'nameEn': 'Old result',
          },
        ]),
      );
      await Future<void>.delayed(Duration.zero);
      expect(requests, ['older search', 'newest']);
      expect(cubit.state.filters.query, 'newest');
      expect(cubit.state.results, isEmpty);
      expect(cubit.state.next, isNull);
      expect(cubit.state.failed, isFalse);
    },
  );
}
