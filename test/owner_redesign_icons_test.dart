import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/core/theme/app_icons.dart';
import 'package:index_logistic/features/catalog/data/local_category_repository.dart';

void main() {
  test('every approved service and sector has a dedicated icon', () {
    final services = const LocalCategoryRepository().categories;
    expect(services, hasLength(35));
    expect(
      AppIcons.services.keys,
      unorderedEquals(services.map((service) => service.id)),
    );
    expect(AppIcons.services.values.toSet(), hasLength(35));
    expect(
      AppIcons.sectors.keys,
      unorderedEquals([for (var index = 1; index <= 8; index++) 'SEC-0$index']),
    );
    expect(AppIcons.sectors.values.toSet(), hasLength(8));
  });
}
