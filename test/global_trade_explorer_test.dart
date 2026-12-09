import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/directory/domain/trade_explorer_repository.dart';
import 'package:index_logistic/features/journeys/presentation/global_trade_explorer.dart';
import 'package:index_logistic/features/journeys/domain/local_workspace.dart';
import 'package:index_logistic/features/journeys/presentation/leopard_workspace.dart';

const egypt = {
  'code': 'EG',
  'nameEn': 'Egypt',
  'nameAr': 'مصر',
  'region': 'Africa',
};
const partner = {
  'code': 'XZ',
  'nameEn': 'Synthetic partner',
  'nameAr': 'شريك اختباري',
};

class _Explorer implements TradeExplorerRepository {
  final queries = <(String, TradeFlow, TradeTab, Map<String, String>)>[];
  final countryFilters = <Map<String, String>>[];

  @override
  Future<TradePage> tradeCountries(Map<String, String> filters) async {
    countryFilters.add(filters);
    return (rows: [egypt], next: null);
  }

  @override
  Future<TradePage> tradeDashboard(
    String country,
    TradeFlow flow,
    TradeTab tab,
    Map<String, String> filters,
  ) async {
    queries.add((country, flow, tab, filters));
    return (
      rows: switch (tab) {
        TradeTab.products => [
          {
            'origin': flow == TradeFlow.import ? partner : egypt,
            'destination': flow == TradeFlow.export ? partner : egypt,
            'product': {
              'id': 'synthetic-product',
              'nameEn': 'Synthetic product',
              'nameAr': 'منتج اختباري',
              'sectors': [
                {'nameEn': 'Agriculture', 'nameAr': 'الزراعة'},
              ],
            },
            'hsCode': {'code': '120100', 'edition': '2022'},
            'periodStart': '2024-01-01',
            'periodEnd': '2024-12-31',
            'source': 'Synthetic source',
          },
        ],
        TradeTab.partners => [partner],
        TradeTab.companies => [
          {
            'role': 'importer',
            'countryCode': 'EG',
            'protectedImporter': true,
            'product': {
              'nameEn': 'Synthetic product',
              'nameAr': 'منتج اختباري',
            },
          },
        ],
      },
      next: null,
    );
  }
}

void main() {
  testWidgets(
    'Leopard buyer market opens the protected company directory for the selected feed',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final workspace = LocalWorkspace();
      addTearDown(workspace.close);
      final repo = _Explorer();
      await tester.pumpWidget(
        RepositoryProvider<TradeExplorerRepository>.value(
          value: repo,
          child: MaterialApp(
            home: LeopardWorkspace(
              copy: const AppCopy(AppLanguage.english),
              workspace: workspace,
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('Forage Platform'));
      await tester.tap(find.text('Forage Platform'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Corn (maize)'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Buyers'));
      await tester.tap(find.text('Buyers'));
      await tester.pumpAndSettle();
      final browse = find.text('Browse buyer markets');
      await tester.ensureVisible(browse);
      await tester.tap(browse);
      await tester.pumpAndSettle();
      expect(repo.countryFilters.last, {'forage': 'maize', 'flow': 'import'});
      await tester.tap(find.text('Egypt'));
      await tester.pumpAndSettle();
      final (country, direction, tab, filters) = repo.queries.last;
      expect(
        (country, direction, tab),
        ('EG', TradeFlow.import, TradeTab.companies),
      );
      expect(filters, {'forage': 'maize', 'role': 'importer'});
      expect(find.text('Protected company'), findsOneWidget);
    },
  );

  for (final (flow, width, language) in [
    (TradeFlow.import, 390.0, AppLanguage.english),
    (TradeFlow.export, 1100.0, AppLanguage.arabic),
  ]) {
    testWidgets('Forage keeps product and company role at width $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Explorer();
      final arabic = language == AppLanguage.arabic;
      await tester.pumpWidget(
        RepositoryProvider<TradeExplorerRepository>.value(
          value: repo,
          child: MaterialApp(
            home: Directionality(
              textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
              child: GlobalTradeExplorer(
                copy: AppCopy(language),
                flow: flow,
                forage: 'maize',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.countryFilters.last, {'forage': 'maize', 'flow': flow.name});
      await tester.tap(find.text(arabic ? 'مصر' : 'Egypt'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(ChoiceChip, arabic ? 'الشركات' : 'Companies'),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(ChoiceChip, arabic ? 'المستوردون' : 'Importers'),
      );
      await tester.pumpAndSettle();
      expect(repo.queries.last.$4, {'forage': 'maize', 'role': 'importer'});
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'retains ${flow.name} direction and filters while navigating from country to companies',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repo = _Explorer();
        final arabic = language == AppLanguage.arabic;
        await tester.pumpWidget(
          RepositoryProvider<TradeExplorerRepository>.value(
            value: repo,
            child: MaterialApp(
              home: Directionality(
                textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
                child: GlobalTradeExplorer(copy: AppCopy(language), flow: flow),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final search = find.byType(TextFormField);
        await tester.enterText(search, 'EG');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(repo.countryFilters.last, {'q': 'EG'});
        await tester.tap(find.text(arabic ? 'الكل' : 'All'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(arabic ? 'أفريقيا' : 'Africa'));
        await tester.pumpAndSettle();
        expect(repo.countryFilters.last, {'q': 'EG', 'region': 'Africa'});
        await tester.tap(find.text(arabic ? 'مصر' : 'Egypt'));
        await tester.pumpAndSettle();
        final (firstCountry, firstFlow, firstTab, firstFilters) =
            repo.queries.first;
        expect(
          (firstCountry, firstFlow, firstTab),
          ('EG', flow, TradeTab.products),
        );
        expect(firstFilters, isEmpty);
        expect(find.textContaining('120100'), findsOneWidget);
        final companyButton = find.widgetWithText(
          TextButton,
          arabic ? 'الشركات' : 'Companies',
        );
        await tester.ensureVisible(companyButton);
        await tester.tap(companyButton);
        await tester.pumpAndSettle();
        final (nextCountry, nextFlow, nextTab, nextFilters) = repo.queries.last;
        expect(
          (nextCountry, nextFlow, nextTab),
          ('EG', flow, TradeTab.companies),
        );
        expect(nextFilters, {'product': 'synthetic-product', 'partner': 'XZ'});
        expect(
          find.text(arabic ? 'شركة محمية' : 'Protected company'),
          findsOneWidget,
        );
      },
    );
  }
}
