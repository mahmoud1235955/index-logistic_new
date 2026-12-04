import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/community/domain/community_repository.dart';
import 'package:index_logistic/features/community/presentation/community_screen.dart';
import 'package:index_logistic/features/monetization/domain/commercial_repository.dart';
import 'package:index_logistic/features/monetization/presentation/notification_screen.dart';

class _Chat implements CommunityRepository {
  bool locked = false;

  @override
  Future<CommunityRecord> posts(Map<String, String> filters) async => {};

  @override
  Future<CommunityRecord> read(String path) async => {
    'data': locked
        ? []
        : [
            {'id': 'reply', 'text': 'First safe reply', 'mine': false},
          ],
    'paywall': {
      'locked': locked,
      'entitled': false,
      'freeRepliesRemaining': locked ? 0 : 1,
      if (locked) 'plan': {'currency': 'USD', 'monthlyMinor': 1000},
    },
  };

  @override
  Future<CommunityRecord> write(
    String path,
    CommunityRecord body, {
    bool replace = false,
  }) async => {};
}

class _Commercial implements CommercialRepository {
  bool readNotification = false;

  @override
  Future<CommercialRecord> read(String path) async => {
    'data': [
      {
        'id': 'notice',
        'kind': 'conversationLocked',
        'createdAt': '2026-12-03T12:00:00Z',
        'readAt': readNotification ? '2026-12-03T12:01:00Z' : null,
      },
    ],
    'unread': readNotification ? 0 : 1,
  };

  @override
  Future<CommercialRecord> write(
    String method,
    String path,
    CommercialRecord data,
  ) async {
    if (path == 'notifications/read-all') readNotification = true;
    return {};
  }
}

void main() {
  testWidgets(
    'narrow English chat replaces the readable reply with the paywall',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 820);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final chat = _Chat();
      await tester.pumpWidget(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<CommunityRepository>.value(value: chat),
            RepositoryProvider<CommercialRepository>.value(
              value: _Commercial(),
            ),
          ],
          child: const MaterialApp(
            home: CommunityScreen(
              copy: AppCopy(AppLanguage.english),
              screen: 'contacts/test/messages',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('First safe reply'), findsOneWidget);
      chat.locked = true;
      await tester.tap(find.text('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text('First safe reply'), findsNothing);
      expect(find.textContaining('USD 10.00 per month'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'wide Arabic notification view keeps generic content and marks it read',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Commercial();
      await tester.pumpWidget(
        RepositoryProvider<CommercialRepository>.value(
          value: repo,
          child: const MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: NotificationScreen(copy: AppCopy(AppLanguage.arabic)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('تم قفل محادثة'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      await tester.tap(find.text('تحديد الكل كمقروء'));
      await tester.pumpAndSettle();
      expect(find.text('0'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
