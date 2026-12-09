import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/core/theme/app_theme.dart';
import 'package:index_logistic/features/community/domain/community_repository.dart';
import 'package:index_logistic/features/community/presentation/community_screen.dart';

class _FixtureFeed implements CommunityRepository {
  @override
  Future<CommunityRecord> posts(Map<String, String> filters) async => {
    'data': <CommunityRecord>[],
  };
  @override
  Future<CommunityRecord> read(String path) async => throw StateError(path);
  @override
  Future<CommunityRecord> write(
    String path,
    CommunityRecord body, {
    bool replace = false,
  }) async =>
      throw StateError('An accessibility check must not mutate an account');
}

void main() {
  for (final language in [AppLanguage.english, AppLanguage.arabic]) {
    for (final width in [360.0, 390.0, 768.0, 1280.0, 1440.0]) {
      testWidgets(
        'Community: ${language.name} keyboard and labelled controls at $width with 200 percent text',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 900);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final semantics = tester.ensureSemantics();
          try {
            final copy = AppCopy(language);
            await tester.pumpWidget(
              RepositoryProvider<CommunityRepository>.value(
                value: _FixtureFeed(),
                child: MaterialApp(
                  theme: IndexTheme.light,
                  home: Builder(
                    builder: (context) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(textScaler: const TextScaler.linear(2)),
                      child: Directionality(
                        textDirection: copy.isArabic
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        child: CommunityScreen(copy: copy),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            expect(tester.takeException(), isNull);
            for (
              var tab = 0;
              tab < 18 && !tester.testTextInput.hasAnyClients;
              tab++
            ) {
              await tester.sendKeyEvent(LogicalKeyboardKey.tab);
              await tester.pump();
            }
            expect(
              tester.testTextInput.hasAnyClients,
              isTrue,
              reason: 'Keyboard reaches a feed filter',
            );
          } finally {
            semantics.dispose();
          }
        },
      );
    }
  }
}
