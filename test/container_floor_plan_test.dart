import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/journeys/domain/logistics_tools.dart';
import 'package:index_logistic/features/journeys/domain/package_group.dart';
import 'package:index_logistic/features/journeys/presentation/closure_widgets.dart';
import 'package:index_logistic/features/journeys/presentation/container_planner.dart';
import 'package:index_logistic/features/trade/domain/decimal.dart';

Decimal d(String value) => Decimal.parse(value)!;

ContainerSpec container({
  String length = '3',
  String width = '2',
  String height = '2',
  String doorWidth = '2',
  String payload = '500',
}) => (
  length: d(length),
  width: d(width),
  height: d(height),
  doorWidth: d(doorWidth),
  doorHeight: d(height),
  payloadKg: d(payload),
);

PackageInput package({
  String count = '1',
  String length = '1',
  String width = '1',
  String height = '1',
}) => PackageInput(
  measure: MeasureUnit.metre,
  values: {
    PackageField.count: count,
    PackageField.length: length,
    PackageField.width: width,
    PackageField.height: height,
    PackageField.gross: '1',
  },
);

void main() {
  testWidgets('flow renders the combined result in English and Arabic', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final language in [AppLanguage.english, AppLanguage.arabic]) {
      final copy = AppCopy(language);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: copy.isArabic
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: ContainerPlanner(copy: copy),
          ),
        ),
      );
      final cubit = tester
          .element(find.byType(ListView).first)
          .read<ClosureCubit>();
      for (final field in [
        'length',
        'width',
        'height',
        'doorWidth',
        'doorHeight',
      ]) {
        cubit.edit(field, '2');
      }
      cubit.edit('payload', '100');
      cubit.packages([package(count: '2')]);
      await tester.pumpAndSettle();
      final result = find.text(
        copy.isArabic ? 'تخطيط أرضية الحاوية' : 'Combined floor layout',
      );
      await tester.ensureVisible(result);
      await tester.pumpAndSettle();
      expect(result.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('combines multiple package groups within the floor and door limits', () {
    final box = container(doorWidth: '1.2');
    final fit = containerFit(box, [
      package(count: '3'),
      package(length: '2', width: '0.6', height: '0.8'),
    ]);
    expect(fit.status, FitStatus.individualFitOnly);
    final plan = fit.floorPlan!;
    expect(plan.status, FloorPlanStatus.found);
    final placed = plan.rows.expand((row) => row).toList();
    expect(placed.map((item) => item.group), unorderedEquals([1, 1, 1, 2]));
    var usedLength = Decimal.zero;
    for (final row in plan.rows) {
      var rowLength = Decimal.zero;
      var rowWidth = Decimal.zero;
      for (final item in row) {
        expect(item.width.compareTo(box.doorWidth), lessThanOrEqualTo(0));
        expect(item.height.compareTo(box.doorHeight), lessThanOrEqualTo(0));
        rowLength = item.length.atLeast(rowLength);
        rowWidth += item.width;
      }
      expect(rowWidth.compareTo(box.width), lessThanOrEqualTo(0));
      usedLength += rowLength;
    }
    expect(usedLength.compareTo(box.length), lessThanOrEqualTo(0));
  });

  test('a failed single-layer search keeps individual fit separate', () {
    final fit = containerFit(
      container(length: '1', width: '1', doorWidth: '1'),
      [package(count: '2')],
    );
    expect(fit.status, FitStatus.individualFitOnly);
    expect(fit.floorPlan!.status, FloorPlanStatus.noLayoutFound);
    expect(fit.floorPlan!.rows, isEmpty);
  });

  test('large counts remain bounded without changing individual fit', () {
    final fit = containerFit(container(length: '100'), [
      package(count: '${floorPlanPackageLimit + 1}'),
    ]);
    expect(fit.status, FitStatus.individualFitOnly);
    expect(fit.floorPlan!.status, FloorPlanStatus.packageLimitExceeded);
  });

  test(
    'overweight or blocked individual groups suppress candidate layouts',
    () {
      final overweight = containerFit(container(payload: '1'), [
        package(count: '2'),
      ]);
      expect(overweight.payloadExceeded, isTrue);
      expect(overweight.floorPlan, isNull);
      final blocked = containerFit(container(doorWidth: '0.9'), [package()]);
      expect(blocked.failingGroups, [1]);
      expect(blocked.floorPlan, isNull);
    },
  );
}
