import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/community/domain/community_repository.dart';
import 'package:index_logistic/features/community/presentation/community_screen.dart';
import 'package:index_logistic/features/directory/data/http_directory_repository.dart';
import 'package:index_logistic/features/directory/presentation/company_details_screen.dart';
import 'package:index_logistic/features/journeys/presentation/workspace_widgets.dart';

class _ImporterConversation implements CommunityRepository {
  _ImporterConversation(this.entitled);

  final bool entitled;

  @override
  Future<CommunityRecord> read(String path) async => {
    'data': [],
    'paywall': {
      'entitled': entitled,
      'locked': false,
      'importerProfile': {'website': 'https://importer.example.test'},
    },
  };

  @override
  Future<CommunityRecord> posts(Map<String, String> filters) =>
      throw UnimplementedError();

  @override
  Future<CommunityRecord> write(
    String path,
    CommunityRecord body, {
    bool replace = false,
  }) => throw UnimplementedError();
}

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
  testWidgets('importer link requires the existing conversation entitlement', (
    tester,
  ) async {
    for (final entitled in [false, true]) {
      await tester.pumpWidget(
        RepositoryProvider<CommunityRepository>.value(
          key: ValueKey(entitled),
          value: _ImporterConversation(entitled),
          child: const MaterialApp(
            home: CommunityScreen(
              copy: AppCopy(AppLanguage.english),
              screen: 'contacts/contact/messages',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Visit Website'),
        entitled ? findsOneWidget : findsNothing,
      );
    }
  });
  const website = 'https://public.example.test/company';
  test('public profile classification survives a rejected website', () async {
    for (final invalid in [
      'javascript:alert(1)',
      'https://user@public.example.test',
      'https://public.example.test/?token=fixture',
      'https://',
      'https://public.example.test:99999',
      'https://public.example.test\\@another.example.test',
      '//public.example.test',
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
    'public profile launches externally and reports failure in RTL and LTR',
    (tester) async {
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final launches = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        launches.add(call);
        return launches.length.isOdd;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final width in [320.0, 1280.0]) {
        await tester.binding.setSurfaceSize(Size(width, 900));
        for (final language in [AppLanguage.arabic, AppLanguage.english]) {
          final copy = AppCopy(language);
          final url = copy.isArabic
              ? website.replaceFirst('https:', 'http:')
              : website;
          final company = await _repository(
            url,
          ).searchCompany('public-profile');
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
          final button = find.widgetWithText(
            OutlinedButton,
            copy.local('Visit Website', 'زيارة الموقع الإلكتروني'),
          );
          expect(button, findsOneWidget);
          expect(find.text(url), findsNothing);
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pump();
          expect(launches.last.method, 'launch');
          expect(launches.last.arguments['url'], url);
          expect(launches.last.arguments['useWebView'], isFalse);
          expect(launches.last.arguments['useSafariVC'], isFalse);
          await tester.tap(button);
          await tester.pump();
          expect(
            find.text(
              copy.local(
                'Could not open the website.',
                'تعذّر فتح الموقع الإلكتروني.',
              ),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets('profile with an unsafe website has no launch button', (
    tester,
  ) async {
    final company = await _repository(
      'javascript:alert(1)',
    ).searchCompany('public-profile');
    await tester.pumpWidget(
      MaterialApp(
        home: CompanyDetailsScreen(
          company: company,
          copy: const AppCopy(AppLanguage.english),
        ),
      ),
    );
    expect(find.text('Visit Website'), findsNothing);
  });
}
