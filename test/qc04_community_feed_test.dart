import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/community/domain/community_repository.dart';
import 'package:index_logistic/features/community/presentation/community_screen.dart';

class _Feed implements CommunityRepository {
  @override
  Future<CommunityRecord> posts(Map<String, String> filters) async => {
    'data': [
      {
        'id': 'a',
        'kind': 'offer',
        'title': 'Public offer',
        'sectorId': 'SEC-01',
      },
      {
        'id': 'b',
        'kind': 'purchase',
        'title': 'Private importer identity',
        'description': 'Private importer contact',
        'quantity': '991',
        'unit': 'crates',
        'product': 'Protected product',
        'protectedImporter': true,
      },
    ],
  };

  @override
  Future<CommunityRecord> read(String path) async {
    if (path == 'posts/a/comments') {
      return {
        'data': [
          {'id': 'comment', 'body': 'Public discussion fixture'},
        ],
      };
    }
    throw StateError(path);
  }

  @override
  Future<CommunityRecord> write(
    String path,
    CommunityRecord body, {
    bool replace = false,
  }) async => throw StateError('Feed preferences never write to the server');
}

void main() {
  testWidgets('session feed controls preserve protected importer redaction', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1500);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepositoryProvider<CommunityRepository>.value(
        value: _Feed(),
        child: const MaterialApp(
          home: CommunityScreen(copy: AppCopy(AppLanguage.english)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Protected importer'), findsOneWidget);
    for (final text in [
      'Private importer identity',
      'Private importer contact',
      '991 crates',
      'Protected product',
    ]) {
      expect(find.text(text), findsNothing);
    }
    expect(find.text('Discussion'), findsOneWidget);
    await tester.tap(find.text('Discussion'));
    await tester.pumpAndSettle();
    expect(find.text('Public discussion fixture'), findsOneWidget);
    expect(find.text('Publish comment'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save post').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saved this session'));
    await tester.pumpAndSettle();
    expect(find.text('Public offer'), findsOneWidget);
    expect(find.text('Protected importer'), findsNothing);
    await tester.tap(find.text('Follow sector'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Followed sectors'));
    await tester.pumpAndSettle();
    expect(find.text('Public offer'), findsOneWidget);
    await tester.tap(find.text('Hide this post'));
    await tester.pumpAndSettle();
    expect(find.text('Public offer'), findsNothing);
    await tester.tap(find.text('Restore hidden posts'));
    await tester.pumpAndSettle();
    expect(find.text('Public offer'), findsOneWidget);
  });
}
