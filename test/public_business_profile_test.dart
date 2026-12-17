import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/directory/data/http_directory_repository.dart';
import 'package:index_logistic/features/directory/presentation/company_details_screen.dart';
import 'package:index_logistic/features/journeys/presentation/workspace_widgets.dart';

HttpDirectoryRepository _repository(String website) => HttpDirectoryRepository(
  Uri.parse('https://api.example.test/api/v1/'),
  MockClient(
    (_) async => http.Response(
      jsonEncode({
        'id': 'public-profile',
        'nameEn': 'Sample Public Exporter',
        'nameAr': 'شركة تصدير تجريبية',
        'activityEn': 'Exports agricultural products',
        'activityAr': 'تُصدّر المنتجات الزراعية',
        'country': {'nameEn': 'Egypt', 'nameAr': 'مصر'},
        'reviewStatus': 'reviewed',
        'website': website,
        'branches': [],
        'products': [],
        'sectors': [],
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    ),
  ),
);

void main() {
  const website = 'https://public.example.test/company';
  test('public profile classification survives a rejected website', () async {
    for (final invalid in [
      'javascript:alert(1)',
      'https://user@public.example.test',
      'https://public.example.test/?token=fixture',
      'http://public.example.test',
    ]) {
      final company = await _repository(
        invalid,
      ).searchCompany('public-profile');
      expect(company.isPublicProfile, isTrue);
      expect(company.officialWebsite, isNull);
      expect(company.isVerified, isFalse);
    }
  });

  testWidgets(
    'public directory profile renders its official website in RTL and LTR',
    (tester) async {
      final company = await _repository(
        website,
      ).searchCompany('public-profile');
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final width in [320.0, 1280.0]) {
        await tester.binding.setSurfaceSize(Size(width, 900));
        for (final language in [AppLanguage.arabic, AppLanguage.english]) {
          final copy = AppCopy(language);
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey((width, language)),
              home: Directionality(
                textDirection: copy.isArabic
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: CompanyDetailsScreen(company: company, copy: copy),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(company.localizedName(copy.isArabic)),
            findsOneWidget,
          );
          expect(
            find.text(copy.local('Public business profile', 'ملف أعمال عام')),
            findsOneWidget,
          );
          expect(
            find.text(copy.local('Official website', 'الموقع الرسمي')),
            findsOneWidget,
          );
          final value = tester.widget<SelectableText>(
            find.byType(SelectableText),
          );
          expect(value.data, website);
          expect(value.textDirection, TextDirection.ltr);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
