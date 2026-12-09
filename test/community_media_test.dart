import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/community/domain/community_repository.dart';
import 'package:index_logistic/features/community/presentation/community_media_screens.dart';

class _ReviewsRepository implements CommunityRepository {
  bool failure = false;
  int attempts = 0;

  @override
  Future<CommunityRecord> posts(Map<String, String> filters) async => {};

  @override
  Future<CommunityRecord> read(String path) async {
    attempts++;
    if (failure) throw StateError('unavailable');
    return {
      'data': [
        {
          'id': 'review',
          'responsiveness': 5,
          'communication': 4,
          'professionalism': 3,
        },
      ],
      'serviceExperience': 'unavailable',
    };
  }

  @override
  Future<CommunityRecord> write(
    String path,
    CommunityRecord body, {
    bool replace = false,
  }) async => throw StateError('guest write');
}

void main() {
  for (final language in AppLanguage.values) {
    testWidgets(
      'guest quote interaction review is separate at 360px, 200 percent, ${language.name}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 760);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final copy = AppCopy(language);
        final repository = _ReviewsRepository()..failure = true;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 760),
                textScaler: TextScaler.linear(2),
              ),
              child: Directionality(
                textDirection: copy.isArabic
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: CompanyReviewsScreen(
                  copy: copy,
                  companyId: 'company',
                  repository: repository,
                  signedIn: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        repository.failure = false;
        await tester.tap(find.byType(TextButton));
        await tester.pumpAndSettle();
        expect(repository.attempts, 2);
        expect(
          find.text(
            copy.isArabic ? 'المهنية: 3 / 5' : 'Professionalism: 3 / 5',
          ),
          findsOneWidget,
        );
        expect(find.byType(FilledButton), findsNothing);
        final service = find.text(
          copy.isArabic ? 'تجربة خدمة موثّقة' : 'Verified Service Experience',
        );
        await tester.scrollUntilVisible(
          service,
          120,
          scrollable: find.byType(Scrollable),
        );
        expect(service, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
