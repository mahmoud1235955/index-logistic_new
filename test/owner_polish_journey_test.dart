import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/app.dart';
import 'package:index_logistic/features/journeys/presentation/directory_workspace.dart';

void main() {
  for (final (point, country, results, category) in [
    ('exporter', 'Target market', 'View market results', 'CAT-01'),
    ('importer', 'Supply country', 'View supplier results', 'CAT-02'),
  ]) {
    testWidgets(
      '$point keeps the guided controls and correct partner category',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(const IndexLogisticsApp());
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('entry-$point')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('commercial-discovery-entry')),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<DirectoryWorkspace>(find.byType(DirectoryWorkspace))
              .companyCategory,
          category,
        );
        expect(find.text('Industry sector'), findsOneWidget);
        expect(find.text('Product or HS code'), findsOneWidget);
        expect(find.text(country), findsOneWidget);
        expect(find.text(results), findsOneWidget);
        expect(find.text('4 · Results'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
