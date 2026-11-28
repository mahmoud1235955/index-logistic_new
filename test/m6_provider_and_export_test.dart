import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/core/localization/app_copy.dart';
import 'package:index_logistic/features/claims/presentation/private_pdf_save.dart';
import 'package:index_logistic/features/trade/data/http_tariffs.dart';
import 'package:index_logistic/features/trade/presentation/verified_provider_screen.dart';

void main() {
  for (final (provider, route, inputs, scope, extra) in [
    (
      VerifiedProvider.freight,
      'freight-cost',
      {
        'origin': 'CAI',
        'destination': 'AMM',
        'transport': 'air',
        'currency': 'USD',
        'service': 'reference',
        'grossKg': '12.000001',
        'equipmentCount': '2',
      },
      {
        'origin': 'CAI',
        'destination': 'AMM',
        'transport': 'air',
        'currency': 'USD',
        'service': 'reference',
      },
      {'grossKg': '12.000001', 'equipmentCount': 2},
    ),
    (
      VerifiedProvider.dangerousGoods,
      'dangerous-goods',
      {
        'framework': 'imdg',
        'jurisdiction': 'eg',
        'operator': 'operator',
        'classificationRef': 'scope',
      },
      {
        'framework': 'imdg',
        'jurisdiction': 'EG',
        'operator': 'operator',
        'classificationRef': 'scope',
        'mode': 'sea',
      },
      <String, Object>{},
    ),
    (
      VerifiedProvider.coldChain,
      'cold-chain',
      {
        'jurisdiction': 'EG',
        'commodity': 'scope',
        'form': 'whole',
        'packaging': 'scope',
        'protocol': 'scope',
        'targetMinC': '-3.01',
        'targetMaxC': '8',
      },
      {
        'jurisdiction': 'EG',
        'commodity': 'scope',
        'form': 'whole',
        'packaging': 'scope',
        'protocol': 'scope',
      },
      {'targetMinC': '-3.01', 'targetMaxC': '8'},
    ),
    (
      VerifiedProvider.cbam,
      'cbam',
      {
        'origin': 'EG',
        'cnCode': '00123456',
        'method': 'scope',
        'boundary': 'scope',
        'tonnes': '12.000001',
      },
      {
        'origin': 'EG',
        'cnCode': '00123456',
        'method': 'scope',
        'boundary': 'scope',
      },
      {'tonnes': '12.000001'},
    ),
  ]) {
    testWidgets('$route sends exact inputs and shows unavailable coverage', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(request.url.path, '/api/v1/calculators/$route');
        expect(jsonDecode(request.body), {
          'asOf': '2026-11-28',
          'scope': scope,
          ...extra,
        });
        return http.Response('{"status":"unavailable"}', 200);
      });
      await tester.pumpWidget(
        RepositoryProvider.value(
          value: CalculatorApi(Uri.parse('http://localhost/api/v1/'), client),
          child: MaterialApp(
            home: Scaffold(
              body: VerifiedProviderLink(
                copy: const AppCopy(AppLanguage.english),
                provider: provider,
                initial: {'asOf': '2026-11-28', ...inputs},
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text(provider.english));
      await tester.pumpAndSettle();
      final submit = find.text('Check verified coverage');
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(
        find.text('Verified result unavailable for these inputs.'),
        findsOneWidget,
      );
    });
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      '$platform passes private bytes to the native saver and clears memory',
      (tester) async {
        const channel = MethodChannel('index_logistics/private_pdf');
        final messenger = tester.binding.defaultBinaryMessenger;
        final bytes = Uint8List.fromList(
          utf8.encode('%PDF-1.7\nfixture\n%%EOF'),
        );
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'save');
          expect(call.arguments, bytes);
          return false;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        await savePrivatePdf(() async => bytes);
        expect(bytes, everyElement(0));
      },
      variant: TargetPlatformVariant({platform}),
    );
  }
}
