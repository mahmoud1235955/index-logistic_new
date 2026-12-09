import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/community/domain/community_repository.dart';
import 'package:index_logistic/features/directory/domain/company.dart';
import 'package:index_logistic/features/directory/presentation/company_directory_facts.dart';
import 'package:index_logistic/features/directory/presentation/directory_contact_screen.dart';

const _copy = AppCopy(AppLanguage.english);
const _product = (
  id: 'p1',
  nameEn: 'Corn',
  nameAr: 'الذرة',
  source: 'Published catalog',
  reviewedAt: null,
);

Company company(String id) => Company(
  id: id,
  name: 'Supplier $id',
  category: 'Export',
  country: 'Egypt',
  location: 'Egypt',
  initials: 'S',
  accent: 0,
  products: const [_product],
  primaryDataSource: 'Published registry',
  trustStatus: CompanyTrustStatus.reviewed,
  lastReviewedAt: DateTime.utc(2024, 1, 1),
);

class _Community implements CommunityRepository {
  int requests = 0;
  @override
  Future<CommunityRecord> posts(Map<String, String> filters) async =>
      throw UnimplementedError();
  @override
  Future<CommunityRecord> read(String path) async {
    expect(path, 'importer-organizations');
    return {
      'data': <CommunityRecord>[
        {'id': 'importer-org', 'name': 'Importer'},
      ],
    };
  }

  @override
  Future<CommunityRecord> write(
    String path,
    CommunityRecord body, {
    bool replace = false,
  }) async {
    expect(path, 'directory/companies/one/contact');
    expect(body, {'importerOrganizationId': 'importer-org'});
    return {'id': 'contact', 'state': ++requests == 1 ? 'pending' : 'accepted'};
  }
}

void main() {
  testWidgets('Arabic field provenance expands and wraps at 200 percent', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: SingleChildScrollView(
                child: CompanyDirectoryFacts(
                  company: company('one'),
                  copy: const AppCopy(AppLanguage.arabic),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('الذرة'), findsOneWidget);
    final provenance = find.text('مصادر الحقول والمراجعة');
    await tester.ensureVisible(provenance);
    await tester.tap(provenance);
    await tester.pumpAndSettle();
    expect(find.text('Published catalog'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compares published facts after two explicit selections', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DirectorySupplierComparison(
          companies: [company('one'), company('two')],
          copy: _copy,
          openCompany: (_, _) {},
        ),
      ),
    );
    await tester.tap(find.text('Supplier one'));
    await tester.pumpAndSettle();
    expect(find.text('Published registry'), findsNothing);
    await tester.tap(find.text('Supplier two'));
    await tester.pumpAndSettle();
    expect(find.text('Published registry'), findsNWidgets(2));
    expect(find.text('Corn'), findsNWidgets(2));
    expect(find.text('Reviewed'), findsNWidgets(2));
  });

  testWidgets(
    'company-specific request offers purchase only after acceptance',
    (tester) async {
      final repo = _Community();
      await tester.pumpWidget(
        MaterialApp(
          home: DirectoryContactScreen(
            company: company('one'),
            copy: _copy,
            repository: repo,
          ),
        ),
      );
      final action = find.text('Request or check contact');
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text('Contact request pending.'), findsOneWidget);
      expect(find.text('Send purchase request'), findsNothing);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text('Contact accepted.'), findsOneWidget);
      expect(find.text('Send purchase request'), findsOneWidget);
      await tester.tap(find.text('Send purchase request'));
      await tester.pumpAndSettle();
      expect(find.text('Specifications'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Send to this supplier'),
            )
            .onPressed,
        isNull,
      );
    },
  );
}
