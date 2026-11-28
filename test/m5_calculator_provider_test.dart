import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:index_logistic/features/trade/data/http_tariffs.dart';
import 'package:index_logistic/features/trade/data/local_trade_data.dart';
import 'package:index_logistic/features/trade/domain/shipment.dart';
import 'package:index_logistic/features/vehicle/data/http_vehicle_rules.dart';
import 'package:index_logistic/features/vehicle/domain/country_rule_provider.dart';
import 'package:index_logistic/features/vehicle/domain/import_eligibility.dart';
import 'package:index_logistic/features/vehicle/domain/vehicle_profile.dart';

const _source = {
  'title': 'Test source',
  'url': 'https://example.test/source',
  'version': 'fixture-v1',
  'effectiveFrom': '2026-11-01',
  'effectiveThrough': '2026-11-30',
};
final _base = Uri.parse('http://localhost/api/v1/');
final _date = DateTime(2026, 11, 30, 18);

void main() {
  test(
    'verified tariff amounts remain exact and unknown taxes remain null',
    () async {
      var calls = 0;
      final api = CalculatorApi(
        _base,
        MockClient((request) async {
          calls++;
          expect(request.url.path, '/api/v1/calculators/customs');
          final payload = jsonDecode(request.body) as Map;
          expect(payload['scope']['hs'], '0012.34');
          expect(payload['customsValue'], '0.123456');
          return http.Response(
            jsonEncode({
              'status': 'partial',
              'source': _source,
              'data': {
                'currency': 'USD',
                'duty': {'amount': '0.015241383936'},
                'taxes': {'amount': null},
              },
            }),
            200,
          );
        }),
      );
      final adapter = HttpTariffs(api);
      expect(
        await adapter.lookup(demoShipment(TradeMode.landed), _date),
        isNull,
      );
      final shipment = Shipment(
        mode: TradeMode.landed,
        transport: Transport.sea,
        term: Incoterm.fob,
        seaLoad: SeaLoad.fcl,
        priceGoal: PriceGoal.margin,
        inputs: {
          Field.origin: 'XA',
          Field.destination: 'XB',
          Field.hs: '0012.34',
          Field.valuation: '0.123456',
          Field.currency: 'USD',
        },
        costs: {},
        treatments: {},
      );
      final tariff = await adapter.lookup(shipment, _date);
      expect(tariff!.appliesTo(shipment, _date), isTrue);
      expect(tariff.duty!.format(12), '0.015241383936');
      expect(tariff.taxes, isNull);
      expect(calls, 1);
    },
  );

  test(
    'vehicle rule adapter keeps demos offline and maps unavailable data',
    () async {
      var calls = 0;
      final api = CalculatorApi(
        _base,
        MockClient((request) async {
          calls++;
          final payload = jsonDecode(request.body) as Map;
          expect(payload['scope']['origin'], 'XA');
          expect(payload['scope']['engineCc'], 1500);
          expect(payload['scope'].containsKey('purchase'), isFalse);
          final result = request.url.path.endsWith('vehicle-eligibility')
              ? {
                  'status': 'available',
                  'source': _source,
                  'data': {
                    'status': 'conditional',
                    'documents': ['originEvidence'],
                    'reason': {'english': 'Fixture', 'arabic': 'Fixture'},
                  },
                }
              : {'status': 'unavailable'};
          return http.Response(jsonEncode(result), 200);
        }),
      );
      final adapter = HttpVehicleRules(api);
      final profile = VehicleProfile({
        VehicleField.origin: 'xa',
        VehicleField.exportCountry: 'xb',
        VehicleField.engineCc: '1500',
        VehicleField.purchase: '12345',
      });
      await adapter.lookup(
        VehicleRuleQuery(
          destination: 'EG',
          date: _date,
          profile: profile,
          scenario: VehicleScenario.eligible,
        ),
      );
      expect(calls, 0);
      final result = await adapter.lookup(
        VehicleRuleQuery(
          destination: 'EG',
          date: _date,
          profile: profile,
          scenario: VehicleScenario.unverified,
        ),
      );
      expect(result.eligibility?.status, EligibilityStatus.conditional);
      expect(result.customs, isNull);
      expect(calls, 2);
    },
  );
}
