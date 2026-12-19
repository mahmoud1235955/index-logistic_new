import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/app.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';
import 'package:index_logistic/features/access/domain/access_flow.dart';
import 'package:index_logistic/features/access/domain/auth_repository.dart';
import 'package:index_logistic/features/home/presentation/home_screen.dart';

void main() {
  final baseUrl = Uri.parse('http://127.0.0.1:3000/api/v1/');

  testWidgets(
    'sign-in waits for backend evidence and logout clears the session',
    (tester) async {
      var reject = true;
      final calls = <String>[];
      final client = MockClient((request) async {
        calls.add(request.url.path);
        return switch (request.url.path) {
          '/api/v1/auth/login' when reject => http.Response(
            '{"errorCode":"INVALID_CREDENTIALS"}',
            401,
          ),
          '/api/v1/auth/login' => http.Response(
            '{"accessToken":"access","refreshToken":"refresh"}',
            200,
          ),
          '/api/v1/me' => http.Response(
            '{"name":"Backend user","email":"user@example.test","accountType":"importer"}',
            200,
          ),
          '/api/v1/auth/logout' => http.Response('', 204),
          _ => http.Response('{"errorCode":"NOT_FOUND"}', 404),
        };
      });
      final repository = HttpAuthRepository(baseUrl, client);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        IndexLogisticsApp(showSplash: true, authRepository: repository),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sign in'));
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'user@example.test',
      );
      await tester.enterText(
        find.byType(TextFormField).last,
        'local-example-only',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Email or password is incorrect.'), findsOneWidget);
      expect(repository.profile, isNull);

      reject = false;
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Backend user'), findsOneWidget);
      expect(repository.profile?.accountType, AccountType.importer);
      await tester.tap(find.text('Open Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('My Account'));
      await tester.pumpAndSettle();
      final accountAccess = find.text('Sign-in and account access');
      await tester.ensureVisible(accountAccess);
      await tester.tap(accountAccess);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(repository.profile, isNull);
      expect(calls.last, '/api/v1/auth/logout');
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
      expect(tester.widget<AppBar>(find.byType(AppBar)).leading, isNull);
      expect(find.text('Backend user'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      expect(navigator.canPop(), isFalse);
      await tester.tap(
        find.byKey(const ValueKey('signed-out-continue-as-guest')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      navigator.pushNamed('/community/blocked-accounts');
      await tester.pumpAndSettle();
      expect(find.text('Blocked Accounts'), findsNothing);
      expect(repository.profile, isNull);
    },
  );

  test('late account responses cannot restore a logged-out profile', () async {
    final lateProfile = Completer<http.Response>();
    final started = Completer<void>();
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/login')) {
        return http.Response(
          '{"accessToken":"access","refreshToken":"refresh"}',
          200,
        );
      }
      if (request.url.path.endsWith('/logout')) {
        expect(jsonDecode(request.body), {'refreshToken': 'refresh'});
        return http.Response('', 204);
      }
      if (request.method == 'PATCH') {
        started.complete();
        return lateProfile.future;
      }
      return http.Response(
        '{"name":"First user","email":"first@example.test"}',
        200,
      );
    });
    addTearDown(client.close);
    final auth = HttpAuthRepository(baseUrl, client);
    await auth.signIn('first@example.test', 'example-password');
    final rejected = expectLater(
      auth.saveProfile('Late user', AccountType.exporter),
      throwsA(
        isA<AuthFailure>().having(
          (error) => error.code,
          'code',
          'AUTH_REQUIRED',
        ),
      ),
    );
    await started.future;
    await auth.signOut();
    lateProfile.complete(
      http.Response('{"name":"Late user","email":"first@example.test"}', 200),
    );
    await rejected;
    expect(auth.profile, isNull);
  });

  test(
    'expired access rotates through the repository and retries the profile write',
    () async {
      final client = MockClient((request) async {
        final path = request.url.path;
        final authorization = request.headers['Authorization'];
        if (path.endsWith('/login')) {
          return http.Response(
            '{"accessToken":"old","refreshToken":"rotate"}',
            200,
          );
        }
        if (path.endsWith('/refresh')) {
          expect(jsonDecode(request.body), {'refreshToken': 'rotate'});
          return http.Response(
            '{"accessToken":"new","refreshToken":"next"}',
            200,
          );
        }
        if (request.method == 'PATCH' && authorization == 'Bearer old') {
          return http.Response('{"errorCode":"INVALID_SESSION"}', 401);
        }
        if (request.method == 'PATCH') {
          expect(authorization, 'Bearer new');
          expect(jsonDecode(request.body), {
            'name': 'Updated',
            'accountType': 'exporter',
          });
        }
        return http.Response(
          '{"name":"Updated","email":"user@example.test","accountType":"exporter"}',
          200,
        );
      });
      final repository = HttpAuthRepository(baseUrl, client);
      await repository.signIn('user@example.test', 'local-example-only');
      final saved = await repository.saveProfile(
        'Updated',
        AccountType.exporter,
      );
      expect(saved.name, 'Updated');
    },
  );
}
