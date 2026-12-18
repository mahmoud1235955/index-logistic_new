import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';
import 'package:index_logistic/features/community/data/http_community_repository.dart';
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

class _PostingApi {
  CommunityRecord? submitted;
  CommunityRecord? consent;
  int postAttempts = 0;

  http.Response call(http.Request request) {
    final path = request.url.path;
    if (path == '/api/v1/auth/login') {
      return _json({
        'accessToken': 'test-access',
        'refreshToken': 'test-refresh',
      });
    }
    if (path == '/api/v1/community/posts' && request.method == 'GET') {
      return _json({'data': []});
    }
    expect(request.headers['Authorization'], 'Bearer test-access');
    if (path == '/api/v1/me') {
      return _json({'name': 'Test poster', 'email': 'poster@example.test'});
    }
    if (path == '/api/v1/community/consent') {
      if (request.method == 'GET') {
        return _json(
          consent ??
              {'version': 'm3-local-v1', 'posting': false, 'contact': false},
        );
      }
      expect(request.method, 'PUT');
      consent = jsonDecode(request.body) as CommunityRecord;
      return _json(consent!);
    }
    if (path == '/api/v1/community/organizations') {
      return _json({
        'data': [
          {
            'id': '00000000-0000-4000-a000-000000000001',
            'name': 'Test organization',
          },
        ],
      });
    }
    expect(path, '/api/v1/community/posts');
    expect(request.method, 'POST');
    postAttempts++;
    if (consent?['posting'] != true) {
      return _json({'errorCode': 'COMMUNITY_CONSENT_REQUIRED'}, 403);
    }
    submitted = jsonDecode(request.body) as CommunityRecord;
    return _json({'id': 'post'}, 201);
  }

  http.Response _json(CommunityRecord body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);
}

void main() {
  testWidgets(
    'Community validates a draft and retries only after explicit posting consent',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 1500);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final feed = _PostingApi();
      final client = MockClient((request) async => feed.call(request));
      addTearDown(client.close);
      final auth = HttpAuthRepository(
        Uri.parse('http://localhost/api/v1/'),
        client,
      );
      await auth.signIn('poster@example.test', 'test-password');
      await tester.pumpWidget(
        RepositoryProvider<CommunityRepository>.value(
          value: HttpCommunityRepository(auth),
          child: const MaterialApp(
            home: CommunityScreen(
              copy: AppCopy(AppLanguage.english),
              initialKind: 'question',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final compose = find.widgetWithText(OutlinedButton, 'Create public post');
      await tester.ensureVisible(compose);
      await tester.tap(compose);
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.text('Select'),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test organization'));
      await tester.pumpAndSettle();
      for (final entry in {
        'Title': 'Test question',
        'Public description': 'Test description',
        'Quantity': '1.25',
      }.entries) {
        final field = find.widgetWithText(TextFormField, entry.key);
        await tester.ensureVisible(field);
        await tester.enterText(field, entry.value);
      }
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(find.text('Enter both quantity and unit.'), findsOneWidget);
      expect(feed.submitted, isNull);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Unit'),
        'tonnes',
      );
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(feed.postAttempts, 1);
      expect(feed.submitted, isNull);
      expect(feed.consent, isNull);
      await tester.tap(find.text('Review posting terms and consent'));
      await tester.pumpAndSettle();
      expect(find.text('Community terms'), findsOneWidget);
      final posting = find.widgetWithText(
        CheckboxListTile,
        'I accept the public posting terms and allow my public posts.',
      );
      expect(tester.widget<CheckboxListTile>(posting).value, isFalse);
      await tester.tap(posting);
      await tester.tap(find.text('Save consent'));
      await tester.pumpAndSettle();
      expect(feed.consent, {
        'version': 'm3-local-v1',
        'posting': true,
        'contact': false,
      });
      expect(feed.postAttempts, 1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry publishing'));
      await tester.pumpAndSettle();
      expect(feed.postAttempts, 2);
      expect(feed.submitted, {
        'organizationId': '00000000-0000-4000-a000-000000000001',
        'kind': 'question',
        'title': 'Test question',
        'description': 'Test description',
        'quantity': '1.25',
        'unit': 'tonnes',
      });
    },
  );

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
