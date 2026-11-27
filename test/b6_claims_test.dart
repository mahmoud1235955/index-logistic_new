import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/access/domain/auth_repository.dart';
import 'package:index_logistic/features/claims/domain/claim_repository.dart';
import 'package:index_logistic/features/claims/presentation/claims_screen.dart';

class _Repository implements ClaimRepository {
  @override
  Future<List<ClaimEntry>> list({required bool review}) async => [
    (
      id: 'claim',
      state: 'approved',
      nameAr: 'اختبار',
      nameEn: 'Test company',
      history: ['approve'],
    ),
  ];

  @override
  Future<DateTime> verifiedUntil(String id) async =>
      throw const AuthFailure('REPRESENTATION_INACTIVE');

  @override
  Future<void> submit(String companyId) async {}
  @override
  Future<void> dispute(String companyId) async {}
  @override
  Future<void> action(String id, String action) async {}
  @override
  Future<void> decide(String id, String action, String reason) async {}
}

void main() {
  testWidgets(
    'an approval record cannot display current authorization after revocation',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        RepositoryProvider<ClaimRepository>.value(
          value: _Repository(),
          child: const MaterialApp(
            home: ClaimsScreen(copy: AppCopy(AppLanguage.english)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Approved decision'), findsWidgets);
      expect(find.textContaining('Verified at last check'), findsNothing);
      await tester.tap(find.text('Check current authorization'));
      await tester.pumpAndSettle();
      expect(find.text('Representation is inactive.'), findsOneWidget);
      expect(find.textContaining('Verified at last check'), findsNothing);
    },
  );
}
