import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/features/community/presentation/community_screen.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/journeys/domain/commercial_models.dart';
import 'package:index_logistic/features/journeys/domain/local_workspace.dart';
import 'package:index_logistic/features/journeys/presentation/account_workspace.dart';
import 'package:index_logistic/features/journeys/presentation/leopard_workspace.dart';

const copy = AppCopy(AppLanguage.english);

void main() {
  testWidgets('a staff review route cannot open from the public community', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CommunityScreen(copy: copy, screen: 'review/reports'),
      ),
    );
    expect(find.text(copy.unavailable), findsOneWidget);
  });
  testWidgets(
    'message composition retains an unsent draft and gates delivery',
    (tester) async {
      final workspace = LocalWorkspace();
      addTearDown(workspace.close);
      await tester.pumpWidget(
        MaterialApp(
          home: MessagesWorkspace(copy: copy, workspace: workspace),
        ),
      );
      await tester.tap(find.text('Sample freight planning conversation'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('local-message-draft')),
        'Review only',
      );
      await tester.pump();
      expect(workspace.state.drafts['thread-freight'], 'Review only');
      await tester.tap(find.text('Review delivery requirement'));
      await tester.pumpAndSettle();
      expect(find.textContaining('requires an account'), findsOneWidget);
    },
  );

  testWidgets('public account has customer actions and no staff navigation', (
    tester,
  ) async {
    final workspace = LocalWorkspace();
    addTearDown(workspace.close);
    workspace.report((
      id: 'sample',
      subject: 'Sample report subject',
      reason: ReportReason.inaccurate,
    ));
    await tester.pumpWidget(
      MaterialApp(
        home: AccountWorkspace(
          copy: copy,
          workspace: workspace,
          onToggleLanguage: () {},
        ),
      ),
    );
    expect(find.text('Administration preview'), findsNothing);
    expect(find.text('Leopard request inbox'), findsNothing);
    expect(find.text('Resume freight quotation draft'), findsOneWidget);
  });

  testWidgets('Leopard copies only the feed product name after consent', (
    tester,
  ) async {
    final workspace = LocalWorkspace();
    addTearDown(workspace.close);
    await tester.pumpWidget(
      MaterialApp(
        home: LeopardWorkspace(copy: copy, workspace: workspace),
      ),
    );
    await tester.ensureVisible(find.text('Forage Platform'));
    await tester.tap(find.text('Forage Platform'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alfalfa'));
    await tester.pumpAndSettle();
    final action = find.text('Use product name in freight draft');
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(workspace.state.quote, isNull);
    await tester.tap(find.text('Copy name'));
    await tester.pumpAndSettle();
    expect(workspace.state.quote!.fields, {QuoteField.cargo: 'Alfalfa'});
  });
}
