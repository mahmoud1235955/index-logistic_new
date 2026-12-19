import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/app.dart';
import 'package:index_logistic/app/cubit/app_cubit.dart';
import 'package:index_logistic/features/directory/data/http_directory_repository.dart';
import 'package:index_logistic/features/home/presentation/home_screen.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';
import 'package:index_logistic/features/journeys/presentation/business_account_screen.dart';
import 'package:index_logistic/features/journeys/presentation/account_workspace.dart';
import 'package:index_logistic/features/community/data/http_community_repository.dart';
import 'package:index_logistic/features/monetization/data/http_commercial_repository.dart';

void main() {
  testWidgets('My Account and Edit profile open authenticated onboarding', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final calls = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      calls.add(path);
      if (path != '/api/v1/auth/login') {
        expect(request.headers['Authorization'], 'Bearer access');
      }
      return http.Response(switch (path) {
        '/api/v1/auth/login' =>
          '{"accessToken":"access","refreshToken":"refresh"}',
        '/api/v1/me' => '{"name":"Test user","email":"fixture@example.test"}',
        '/api/v1/me/profile-options' => '{"countries":[],"sectors":[]}',
        '/api/v1/organizations' => '[]',
        _ => throw StateError('Unexpected request: $path'),
      }, 200);
    });
    addTearDown(client.close);
    final auth = HttpAuthRepository(
      Uri.parse('http://localhost/api/v1/'),
      client,
    );
    await tester.pumpWidget(IndexLogisticsApp(authRepository: auth));
    await tester.pumpAndSettle();
    await tester.tap(find.text('My Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Business profile and organizations'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'fixture@example.test',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'local-example-only',
    );
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.byType(BusinessAccountScreen), findsOneWidget);
    expect(find.text('Job title'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Business profile and organizations'));
    await tester.pumpAndSettle();
    expect(find.byType(BusinessAccountScreen), findsOneWidget);
    expect(
      calls.where((path) => path == '/api/v1/me/profile-options'),
      hasLength(2),
    );
    expect(
      calls.where((path) => path == '/api/v1/organizations'),
      hasLength(2),
    );
  });

  testWidgets('header uses the session-backed notifications screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var notificationRequests = 0;
    final authenticatedDestinations = <String>[];
    final client = MockClient((request) async {
      return switch (request.url.path) {
        '/api/v1/auth/login' => http.Response(
          '{"accessToken":"access","refreshToken":"refresh"}',
          200,
        ),
        '/api/v1/me' => http.Response(
          '{"name":"Test user","email":"fixture@example.test","accountType":"importer"}',
          200,
        ),
        '/api/v1/notifications' => () {
          expect(request.headers['Authorization'], 'Bearer access');
          notificationRequests++;
          return http.Response('{"data":[],"unread":7}', 200);
        }(),
        '/api/v1/community/posts' => () {
          authenticatedDestinations.add(request.url.path);
          return http.Response('{"data":[]}', 200);
        }(),
        '/api/v1/community/contacts' => () {
          expect(request.headers['Authorization'], 'Bearer access');
          authenticatedDestinations.add(request.url.path);
          return http.Response('{"data":[]}', 200);
        }(),
        _ => http.Response('{}', 404),
      };
    });
    addTearDown(client.close);
    final auth = HttpAuthRepository(
      Uri.parse('http://localhost/api/v1/'),
      client,
    );
    await tester.pumpWidget(
      IndexLogisticsApp(
        authRepository: auth,
        communityRepository: HttpCommunityRepository(auth),
        commercialRepository: HttpCommercialRepository(auth),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('global-notifications')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Sign in to view your notifications'),
      findsOneWidget,
    );
    expect(notificationRequests, 0);
    await tester.pageBack();
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(360, 900);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.pumpAndSettle();
    await auth.signIn('fixture@example.test', 'local-example-only');
    await tester.tap(find.byKey(const ValueKey('global-notifications')));
    await tester.pumpAndSettle();
    expect(notificationRequests, greaterThanOrEqualTo(1));
    expect(find.text('7'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
    nav.onDestinationSelected!(2);
    await tester.pumpAndSettle();
    expect(authenticatedDestinations, contains('/api/v1/community/posts'));
    nav.onDestinationSelected!(3);
    await tester.pumpAndSettle();
    expect(authenticatedDestinations, contains('/api/v1/community/contacts'));
    nav.onDestinationSelected!(4);
    await tester.pumpAndSettle();
    expect(find.byType(AccountWorkspace), findsOneWidget);
    expect(find.text('Business profile and organizations'), findsOneWidget);
    expect(find.text('Sign-in and account access'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-page-scroll')), findsOneWidget);
  });

  Future<void> tapExplorerEntry(WidgetTester tester, Finder entry) async {
    await Scrollable.ensureVisible(tester.element(entry), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
  }

  for (final (width, arabic) in [(390.0, false), (1280.0, true)]) {
    testWidgets(
      'Home and Discover open directional Explorer routes at $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final paths = <String>[];
        final client = MockClient((request) async {
          paths.add(request.url.path);
          return switch (request.url.path) {
            '/api/v1/trade-explorer/countries' => http.Response(
              '{"data":[{"code":"EG","nameEn":"Egypt","nameAr":"مصر"}]}',
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            ),
            '/api/v1/trade-explorer/countries/EG/export/products' =>
              http.Response('{"errorCode":"TRADE_EXPLORER_UNAVAILABLE"}', 503),
            _ => http.Response('{"data":[]}', 200),
          };
        });
        addTearDown(client.close);
        await tester.pumpWidget(
          IndexLogisticsApp(
            directoryRepository: HttpDirectoryRepository(
              Uri.parse('http://localhost/api/v1/'),
              client,
            ),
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
        final heading = find.text(
          arabic ? 'مستكشف التجارة العالمية' : 'Global Trade Explorer',
        );
        expect(heading, findsOneWidget);
        final imports = find.byKey(const ValueKey('trade-explorer-import'));
        final exports = find.byKey(const ValueKey('trade-explorer-export'));
        expect(tester.getSize(imports), tester.getSize(exports));
        expect(tester.getTopLeft(imports).dy, tester.getTopLeft(exports).dy);
        expect(
          tester.getTopLeft(imports).dx,
          isNot(tester.getTopLeft(exports).dx),
        );
        expect(
          find.descendant(
            of: imports,
            matching: find.text(
              arabic ? 'الاستيراد حسب الدول' : 'Import by Country',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: exports,
            matching: find.text(
              arabic ? 'التصدير حسب الدول' : 'Export by Country',
            ),
          ),
          findsOneWidget,
        );
        expect(exports, findsOneWidget);
        await tapExplorerEntry(tester, imports);
        await tester.tap(find.text(arabic ? 'مصر' : 'Egypt'));
        await tester.pumpAndSettle();
        expect(
          paths,
          contains('/api/v1/trade-explorer/countries/EG/import/products'),
        );
        final navigator = tester.state<NavigatorState>(
          find.byType(Navigator).first,
        );
        navigator.pop();
        await tester.pumpAndSettle();
        navigator.pop();
        await tester.pumpAndSettle();
        final discover = find.text(arabic ? 'اكتشف' : 'Discover');
        if (find.byType(NavigationBar).evaluate().isNotEmpty) {
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .onDestinationSelected!(1);
        } else {
          await tester.tap(discover.first);
        }
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('discover-page-scroll')),
          findsOneWidget,
        );
        expect(heading, findsOneWidget);
        expect(imports, findsOneWidget);
        expect(tester.getSize(imports), tester.getSize(exports));
        await tapExplorerEntry(tester, exports);
        await tester.tap(find.text(arabic ? 'مصر' : 'Egypt'));
        await tester.pumpAndSettle();
        expect(
          paths,
          contains('/api/v1/trade-explorer/countries/EG/export/products'),
        );
        expect(
          find.text(
            arabic
                ? 'مستكشف التجارة غير متاح.'
                : 'Trade Explorer is unavailable.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Explorer stays visible when its repository is gated', (
    tester,
  ) async {
    await tester.pumpWidget(const IndexLogisticsApp());
    await tester.pumpAndSettle();
    final entry = find.byKey(const ValueKey('trade-explorer-import'));
    await tapExplorerEntry(tester, entry);
    expect(
      find.text('Global Trade Explorer is unavailable in this environment.'),
      findsOneWidget,
    );
    expect(find.byType(TextFormField), findsNothing);
  });

  Future<void> pumpAt(WidgetTester tester, double width) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    await tester.pumpWidget(const IndexLogisticsApp());
    await tester.pumpAndSettle();
  }

  testWidgets('shows six required Home entry points in Arabic and English', (
    tester,
  ) async {
    await pumpAt(tester, 390);
    const englishEntries = {
      'exporter': "I'm an Exporter",
      'importer': "I'm an Importer",
      'vehicles': 'Cars',
      'jobs': 'Jobs',
      'community': 'Community',
      'leopard': 'Leopard',
    };
    for (final entry in englishEntries.entries) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('entry-${entry.key}')),
          matching: find.text(entry.value),
        ),
        findsOneWidget,
      );
    }

    tester.element(find.byType(HomeScreen)).read<AppCubit>().toggleLanguage();
    await tester.pumpAndSettle();
    const arabicEntries = {
      'exporter': 'أنا مصدر',
      'importer': 'أنا مستورد',
      'vehicles': 'السيارات',
      'jobs': 'الوظائف',
      'community': 'المجتمع',
      'leopard': 'Leopard',
    };
    for (final entry in arabicEntries.entries) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('entry-${entry.key}')),
          matching: find.text(entry.value),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('mobile navigation has five destinations in V4 order', (
    tester,
  ) async {
    await pumpAt(tester, 390);
    final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      nav.destinations
          .cast<NavigationDestination>()
          .map((destination) => destination.label)
          .toList(),
      ['Home', 'Discover', 'Community', 'Messages', 'My Account'],
    );

    for (var index = 0; index < nav.destinations.length; index++) {
      nav.onDestinationSelected!(index);
      await tester.pumpAndSettle();
      final current = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(current.selectedIndex, index);
      expect(find.byType(NavigationBar), findsOneWidget);
      switch (index) {
        case 0:
          expect(
            find.byKey(const ValueKey('home-page-scroll')),
            findsOneWidget,
          );
        case 1:
          expect(
            find.byKey(const ValueKey('discover-page-scroll')),
            findsOneWidget,
          );
        case 2:
          expect(
            find.text(
              'Fictional commercial examples. Member identity and activity are unavailable.',
            ),
            findsWidgets,
          );
        case 3:
          expect(
            find.textContaining('Sample threads and unsent drafts'),
            findsWidgets,
          );
        case 4:
          expect(find.byType(AccountWorkspace), findsOneWidget);
          expect(find.text('Profile and access'), findsOneWidget);
          expect(find.text('Business profile and organizations'), findsNothing);
      }
    }
  });

  testWidgets('entry point cards open a real initial destination', (
    tester,
  ) async {
    await pumpAt(tester, 390);
    await tester.tap(find.text("I'm an Exporter"));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'An initial exporter workspace for exploring sectors, products and markets.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('No live services or transactions.'),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-page-scroll')), findsOneWidget);
  });

  testWidgets('desktop navigation links open matching destinations', (
    tester,
  ) async {
    await pumpAt(tester, 1280);
    await tester.tap(find.text('Community').first);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Fictional commercial examples. Member identity and activity are unavailable.',
      ),
      findsWidgets,
    );
    await tester.tap(find.text('Messages'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Sample threads and unsent drafts'),
      findsWidgets,
    );
    await tester.tap(find.text('My Account'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountWorkspace), findsOneWidget);
    expect(find.text('Profile and access'), findsOneWidget);
    expect(find.text('Business profile and organizations'), findsNothing);
  });

  testWidgets('Arabic navigation labels and direction are applied', (
    tester,
  ) async {
    await pumpAt(tester, 390);
    tester.element(find.byType(HomeScreen)).read<AppCubit>().toggleLanguage();
    await tester.pumpAndSettle();
    final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      nav.destinations
          .cast<NavigationDestination>()
          .map((destination) => destination.label)
          .toList(),
      ['الرئيسية', 'اكتشف', 'المجتمع', 'الرسائل', 'حسابي'],
    );
    expect(
      Directionality.of(tester.element(find.text('الرئيسية'))),
      TextDirection.rtl,
    );
  });

  testWidgets('Home fits supported responsive widths in English and Arabic', (
    tester,
  ) async {
    const widths = [360.0, 390.0, 768.0, 1280.0, 1440.0];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final width in widths) {
      for (final arabic in [false, true]) {
        await pumpAt(tester, width);
        if (arabic) {
          tester
              .element(find.byType(HomeScreen))
              .read<AppCubit>()
              .toggleLanguage();
          await tester.pumpAndSettle();
        }
        final errors = <Object>[];
        Object? error;
        while ((error = tester.takeException()) != null) {
          errors.add(error!);
        }
        final horizontalScrollables = tester
            .widgetList<Scrollable>(find.byType(Scrollable))
            .where(
              (scrollable) =>
                  scrollable.restorationId != 'editable' &&
                      scrollable.axisDirection == AxisDirection.left ||
                  scrollable.restorationId != 'editable' &&
                      scrollable.axisDirection == AxisDirection.right,
            );
        expect(
          errors,
          isEmpty,
          reason: 'Home layout at ${width.toInt()}px, RTL=$arabic',
        );
        expect(
          horizontalScrollables,
          isEmpty,
          reason: 'No horizontal scrolling at ${width.toInt()}px, RTL=$arabic',
        );
      }
    }
  });
}
