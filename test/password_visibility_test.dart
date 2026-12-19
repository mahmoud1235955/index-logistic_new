import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/app.dart';
import 'package:index_logistic/app/cubit/app_cubit.dart';
import 'package:index_logistic/features/access/data/http_auth_repository.dart';
import 'package:index_logistic/features/access/domain/access_flow.dart';
import 'package:index_logistic/features/access/presentation/auth_preview_screen.dart';
import 'package:index_logistic/features/home/presentation/home_screen.dart';

void main() {
  for (final (step, arabic) in [
    (AccessStep.signIn, false),
    (AccessStep.signUp, true),
    (AccessStep.verification, false),
    (AccessStep.resetPassword, true),
  ]) {
    testWidgets('${step.name} password stays focused and keeps its selection', (
      tester,
    ) async {
      final client = MockClient((_) async => http.Response('{}', 404));
      addTearDown(client.close);
      await tester.pumpWidget(
        IndexLogisticsApp(
          authRepository: HttpAuthRepository(
            Uri.parse('https://example.test/'),
            client,
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (arabic) {
        tester
            .element(find.byType(HomeScreen))
            .read<AppCubit>()
            .toggleLanguage();
        await tester.pumpAndSettle();
      }
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => AuthPreviewScreen(initialStep: step),
        ),
      );
      await tester.pumpAndSettle();
      final password = find.byWidgetPredicate(
        (widget) =>
            widget is EditableText &&
            widget.keyboardType == TextInputType.visiblePassword,
      );
      final show = find.byTooltip(
        arabic ? 'إظهار كلمة المرور' : 'Show password',
      );
      final hide = find.byTooltip(
        arabic ? 'إخفاء كلمة المرور' : 'Hide password',
      );
      final field = tester.widget<EditableText>(password);
      expect(field.obscureText, isTrue);
      expect(
        Directionality.of(tester.element(password)),
        arabic ? TextDirection.rtl : TextDirection.ltr,
      );
      await tester.ensureVisible(password);
      await tester.enterText(password, 'Example-password');
      const selection = TextSelection(baseOffset: 3, extentOffset: 7);
      field.controller.selection = selection;
      await tester.pump();
      for (final (button, hidden) in [(show, false), (hide, true)]) {
        await tester.tap(button);
        await tester.pump();
        final current = tester.widget<EditableText>(password);
        expect(current.obscureText, hidden);
        expect(current.controller.text, 'Example-password');
        expect(current.controller.selection, selection);
        expect(current.focusNode, same(field.focusNode));
        expect(current.focusNode.hasFocus, isTrue);
      }
      if (step == AccessStep.resetPassword || step == AccessStep.verification) {
        final code = find.byWidgetPredicate(
          (widget) =>
              widget is EditableText &&
              widget.keyboardType != TextInputType.visiblePassword,
        );
        expect(tester.widget<EditableText>(code).obscureText, isTrue);
      }
    });
  }
}
