import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/app.dart';
import 'package:index_logistic/app/cubit/app_cubit.dart';
import 'package:index_logistic/features/directory/data/http_directory_repository.dart';
import 'package:index_logistic/features/home/presentation/home_screen.dart';

void main() {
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
        if (width > 600) {
          expect(tester.getTopLeft(imports).dy, tester.getTopLeft(exports).dy);
        } else {
          expect(
            tester.getTopLeft(imports).dy,
            lessThan(tester.getTopLeft(exports).dy),
          );
        }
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
      'vehicles': 'Vehicles',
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
              'The community area is an initial UI. No sample posts are available.',
            ),
            findsWidgets,
          );
        case 3:
          expect(find.textContaining('Initial messages UI.'), findsWidgets);
        case 4:
          expect(
            find.textContaining('You are browsing as a visitor.'),
            findsWidgets,
          );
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
        'The community area is an initial UI. No sample posts are available.',
      ),
      findsWidgets,
    );
    await tester.tap(find.text('Messages'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Initial messages UI.'), findsWidgets);
    await tester.tap(find.text('My Account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('You are browsing as a visitor.'), findsWidgets);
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
