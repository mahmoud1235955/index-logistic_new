import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/app.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';
import 'package:index_logistic/features/access/presentation/splash_screen.dart';
import 'package:index_logistic/features/access/presentation/welcome_screen.dart';
import 'package:index_logistic/features/home/presentation/home_screen.dart';

void main() {
  testWidgets('startup waits for profile validation before opening Home', (
    tester,
  ) async {
    final me = Completer<http.Response>();
    final auth = HttpAuthRepository(
      Uri.parse('https://example.test/api/v1/'),
      MockClient((request) async {
        if (request.url.path.endsWith('/me')) return me.future;
        return http.Response('{"accessToken":"fixture"}', 200);
      }),
      browserSession: true,
    );
    await tester.pumpWidget(
      IndexLogisticsApp(
        startup: auth.restoreBrowserSession(),
        authRepository: auth,
        showSplash: true,
      ),
    );
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    me.complete(
      http.Response('{"name":"Fixture","email":"x@example.test"}', 200),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(WelcomeScreen), findsNothing);
  });

  testWidgets(
    'startup mounts its destination as soon as restoration finishes',
    (tester) async {
      final startup = Completer<void>();
      await tester.pumpWidget(
        IndexLogisticsApp(startup: startup.future, showSplash: true),
      );

      expect(find.text('Connecting Global Trade'), findsOneWidget);
      final brand = tester.element(find.text('LOGISTICS'));
      expect(
        DefaultTextStyle.of(brand).style.decoration ?? TextDecoration.none,
        TextDecoration.none,
      );
      expect(find.byType(Navigator), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      startup.complete();
      await tester.pump();
      expect(find.byType(WelcomeScreen), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(SplashScreen), findsNothing);
      expect(find.byType(WelcomeScreen), findsOneWidget);
    },
  );

  testWidgets('reduced motion keeps a static splash and skips the exit fade', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final startup = Completer<void>();
    await tester.pumpWidget(
      IndexLogisticsApp(startup: startup.future, showSplash: true),
    );
    await tester.pump();
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
    startup.complete();
    await startup.future;
    await tester.pump();
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.byType(SplashScreen), findsNothing);
  });

  testWidgets('splash fits a short Arabic viewport with large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 240);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: SplashScreen(language: AppLanguage.arabic),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Connecting Global Trade'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
