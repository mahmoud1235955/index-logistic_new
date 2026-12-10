import '../../../core/localization/app_copy.dart';
import '../../../core/functional_testing.dart';
import '../domain/service_category.dart';

class CatalogCopy {
  const CatalogCopy(this.app);

  final AppCopy app;

  String _text(String ar, String en) => app.isArabic ? ar : en;

  String get title => _text('فهرس الخدمات', 'Service catalog');
  String get search => _text('البحث في فهرس الخدمات', 'Search service catalog');
  String get searchHint => _text('ابحث باسم خدمة', 'Search by service name');
  String get browse => _text('تصفح فهرس الخدمات', 'Browse service catalog');
  String get preview => functionalTesting
      ? _text('توافر الخدمات', 'Service availability')
      : _text('معاينة محلية', 'Local preview');
  String get notice => functionalTesting
      ? _text(
          'يعرض هذا الفهرس خدمات بيئة الاختبار. قد يتطلب بعض الخدمات تسجيل الدخول أو مصدر بيانات متصلًا.',
          'This catalog shows services in the test environment. Some services require sign-in or a connected data source.',
        )
      : _text(
          'أوصاف مرجعية للعرض فقط. الخدمات والبيانات التشغيلية غير متاحة في هذه المعاينة.',
          'Reference descriptions for demonstration only. Operational services and data are unavailable in this preview.',
        );
  String count(int results, int total) =>
      _text('$results من $total قسمًا', '$results of $total categories');
  String get noResults => _text(
    'لا توجد أقسام مطابقة. جرّب اسمًا آخر.',
    'No categories match. Try another service name.',
  );
  String get scope => _text('عن الخدمة', 'About this service');
  String get future => _text('غير متاح حاليًا', 'Currently unavailable');
  String get related => _text('أقسام مرتبطة', 'Related categories');
  String get back => _text('العودة إلى الفهرس', 'Back to catalog');

  String name(ServiceCategory category) =>
      _text(category.nameAr, category.nameEn);

  String description(ServiceCategory category) =>
      _text(category.descriptionAr, category.descriptionEn)
          .replaceAll('CAT-11', 'International Road Transport')
          .replaceAll('بالقسم 11', 'بقسم النقل البري الدولي');

  String capability(CategoryCapability item) => _text(item.nameAr, item.nameEn);

  String type(CategoryType type) => switch (type) {
    CategoryType.directory => _text('دليل', 'Directory'),
    CategoryType.journey => _text('مسار', 'Journey'),
    CategoryType.reference => _text('مرجع', 'Reference'),
    CategoryType.tool => _text('أداة', 'Tool'),
  };
}
