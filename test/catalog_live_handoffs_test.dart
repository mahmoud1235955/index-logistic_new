import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/catalog/data/local_category_repository.dart';
import 'package:index_logistic/features/community/domain/community_repository.dart';
import 'package:index_logistic/features/directory/data/http_directory_repository.dart';
import 'package:index_logistic/features/directory/domain/directory_repository.dart';
import 'package:index_logistic/features/journeys/domain/freight_repository.dart';
import 'package:index_logistic/features/journeys/domain/commercial_models.dart';
import 'package:index_logistic/features/journeys/domain/local_workspace.dart';
import 'package:index_logistic/features/journeys/domain/reference_lookup.dart';
import 'package:index_logistic/features/journeys/presentation/category_workspace.dart';
import 'package:index_logistic/features/journeys/presentation/quote_workspace.dart';

void main() {
  for (final id in ['CAT-06', 'CAT-14', 'CAT-15', 'CAT-35']) {
    testWidgets('$id discovers providers in its published directory category', (
      tester,
    ) async {
      final requested = <String?>[];
      final repository = HttpDirectoryRepository(
        Uri.parse('https://example.test/api/v1/'),
        MockClient((request) async {
          if (request.url.path.endsWith('/companies')) {
            requested.add(request.url.queryParameters['category']);
          }
          return http.Response('{"data":[]}', 200);
        }),
      );
      await tester.pumpWidget(
        RepositoryProvider<DirectoryRepository>.value(
          value: repository,
          child: _entry(id),
        ),
      );
      if (id == 'CAT-35') {
        await tester.tap(
          find.byKey(const ValueKey('category-workspace-entry')),
        );
        await tester.pumpAndSettle();
        final consulting = find.text('Find consulting providers');
        await tester.ensureVisible(consulting);
        await tester.tap(consulting);
      } else {
        await tester.tap(
          find.byKey(const ValueKey('category-provider-directory')),
        );
      }
      await tester.pumpAndSettle();
      expect(requested, [id]);
    });
  }

  testWidgets('CAT-20 requires complete scope and explains no reviewed match', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final provider = _References();
    await tester.pumpWidget(
      RepositoryProvider<ReferenceProvider>.value(
        value: provider,
        child: _entry('CAT-20'),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('category-workspace-entry')));
    await tester.pumpAndSettle();
    final check = find.byKey(const ValueKey('category-lookup-check'));
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(provider.queries, isEmpty);
    for (final entry in {
      ReferenceField.country: 'EG',
      ReferenceField.product: 'Wheat',
      ReferenceField.service: 'Export',
    }.entries) {
      await tester.enterText(find.byKey(ValueKey(entry.key)), entry.value);
    }
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(provider.queries.single.fields[ReferenceField.country], 'EG');
    expect(find.text('Scope unsupported'), findsOneWidget);
  });

  testWidgets('CAT-22 carries cargo into the quotation draft', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1150));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_entry('CAT-22'));
    await tester.tap(find.text('Prepare a special shipment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oversized cargo'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('cargo')),
      'Crated machinery',
    );
    await tester.pumpAndSettle();
    final quote = find.text('Prepare freight quotation draft');
    await tester.ensureVisible(quote);
    await tester.tap(quote);
    await tester.pumpAndSettle();
    final draft = tester
        .widget<QuoteWorkspace>(find.byType(QuoteWorkspace))
        .savedDraft;
    expect(draft?.text(QuoteField.cargo), 'Crated machinery');
  });

  testWidgets('CAT-24 filters live jobs by work mode', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1150));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _Community();
    await tester.pumpWidget(
      RepositoryProvider<CommunityRepository>.value(
        value: repository,
        child: _entry('CAT-24'),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('category-workspace-entry')));
    await tester.pumpAndSettle();
    final mode = find.text('Work mode');
    await tester.ensureVisible(mode);
    await tester.tap(find.widgetWithText(OutlinedButton, 'All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remote'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find matches'));
    await tester.pumpAndSettle();
    expect(repository.filters.last, {'kind': 'job', 'workMode': 'remote'});
  });

  testWidgets('CAT-32 purchase requests use the public purchase feed', (
    tester,
  ) async {
    final repository = _Community();
    await tester.pumpWidget(
      RepositoryProvider<CommunityRepository>.value(
        value: repository,
        child: _entry('CAT-32'),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('category-purchase-requests')));
    await tester.pumpAndSettle();
    expect(repository.filters.single['kind'], 'purchase');
  });

  testWidgets('CAT-29 opens the authenticated organization tracker', (
    tester,
  ) async {
    final repository = _Freight();
    await tester.pumpWidget(
      RepositoryProvider<FreightRepository>.value(
        value: repository,
        child: _entry('CAT-29'),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('category-track-freight')));
    await tester.pumpAndSettle();
    expect(repository.requests, ['freight-organizations']);
    expect(find.text('Freight requests'), findsWidgets);
  });
}

class _References implements ReferenceProvider {
  final queries = <ReferenceQuery>[];

  @override
  Future<ReferencePage?> lookup(ReferenceQuery query, {String? after}) async {
    queries.add(query);
    return (records: <ReferenceRecord>[], nextCursor: null);
  }
}

Widget _entry(String id) {
  final workspace = LocalWorkspace();
  addTearDown(workspace.close);
  return MaterialApp(
    home: Scaffold(
      body: CategoryWorkspaceEntry(
        copy: const AppCopy(AppLanguage.english),
        category: const LocalCategoryRepository().categories.firstWhere(
          (item) => item.id == id,
        ),
        workspace: (session: workspace, sectors: [], companies: []),
      ),
    ),
  );
}

class _Community implements CommunityRepository {
  final filters = <Map<String, String>>[];

  @override
  Future<CommunityRecord> posts(Map<String, String> query) async {
    filters.add(query);
    return {'data': []};
  }

  @override
  Future<CommunityRecord> read(String path) async => {'data': []};

  @override
  Future<CommunityRecord> write(
    String path,
    CommunityRecord body, {
    bool replace = false,
  }) => throw StateError('Unexpected write');
}

class _Freight implements FreightRepository {
  final requests = <String>[];

  @override
  Future<FreightRecord> read(String path) async {
    requests.add(path);
    return {'data': []};
  }

  @override
  Future<FreightRecord> write(
    String path,
    FreightRecord body, {
    bool replace = false,
  }) => throw StateError('Unexpected write');
}
