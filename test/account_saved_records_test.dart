import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/access/domain/auth_repository.dart';
import 'package:index_logistic/features/journeys/domain/account_saved_repository.dart';
import 'package:index_logistic/features/journeys/domain/local_workspace.dart';
import 'package:index_logistic/features/journeys/presentation/account_saved_records.dart';

class _Auth implements AuthRepository {
  @override
  AuthProfile? profile = const AuthProfile(
    name: 'Test',
    email: 'fixture@example.test',
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repository implements AccountSavedRepository {
  final items = <SavedItem>[];
  @override
  Future<List<SavedItem>> list() async => List.of(items);
  @override
  Future<void> setSaved(SavedItem item, bool saved) async {
    items.removeWhere((row) => row.id == item.id && row.kind == item.kind);
    if (saved) items.add(item);
  }
}

void main() {
  testWidgets('account save is restored on reopening and can be removed', (
    tester,
  ) async {
    final repository = _Repository(), auth = _Auth();
    const copy = AppCopy(AppLanguage.english);
    const item = (
      id: '00000000-0000-4000-8000-000000000001',
      kind: SavedKind.company,
      english: 'Public fixture',
      arabic: 'سجل عام',
    );
    Widget host({required bool detail}) => MultiRepositoryProvider(
      providers: [
        RepositoryProvider<AccountSavedRepository>.value(value: repository),
        RepositoryProvider<AuthRepository>.value(value: auth),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) =>
                AccountSavedRecords.available(
                  context,
                  copy,
                  item: detail ? item : null,
                ) ??
                const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await tester.pumpWidget(host(detail: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save to account'));
    await tester.pumpAndSettle();
    expect(find.text('Remove from account saves'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(host(detail: false));
    await tester.pumpAndSettle();
    expect(find.text('Public fixture'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove from account saves'));
    await tester.pumpAndSettle();
    expect(find.text('Public fixture'), findsNothing);
    expect(repository.items, isEmpty);
    auth.profile = null;
    await tester.pumpWidget(host(detail: false));
    await tester.pumpAndSettle();
    expect(find.text('Saved to your account'), findsNothing);
  });
}
