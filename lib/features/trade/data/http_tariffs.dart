import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/decimal.dart';
import '../domain/shipment.dart';
import '../domain/tariff_provider.dart';

class CalculatorApi {
  const CalculatorApi(this.baseUrl, this.client);
  final Uri baseUrl;
  final http.Client client;

  Future<Map<String, Object?>?> lookup(
    String provider,
    Map<String, Object?> payload,
  ) async {
    final response = await client
        .post(
          baseUrl.resolve('calculators/$provider'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) {
      if (response.statusCode == 503) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        if (body is Map && body['errorCode'] == 'CALCULATORS_LOCAL_ONLY') {
          return null;
        }
      }
      throw StateError('CALCULATOR_UNAVAILABLE');
    }
    final result = (jsonDecode(utf8.decode(response.bodyBytes)) as Map)
        .cast<String, Object?>();
    return result['status'] == 'available' || result['status'] == 'partial'
        ? result
        : null;
  }
}

class HttpTariffs implements TariffProvider {
  const HttpTariffs(this.api);
  final CalculatorApi api;

  @override
  Future<TariffAmounts?> lookup(Shipment shipment, DateTime date) async {
    if (shipment.synthetic || shipment.mode != TradeMode.landed) return null;
    final origin = shipment.text(Field.origin).toUpperCase();
    final destination = shipment.text(Field.destination).toUpperCase();
    final hs = shipment.text(Field.hs);
    final valuation = shipment.number(Field.valuation);
    final country = RegExp(r'^[A-Z]{2}$');
    if (!country.hasMatch(origin) ||
        !country.hasMatch(destination) ||
        !RegExp(r'^\d{4}([ .-]?\d{2}){1,3}$').hasMatch(hs) ||
        valuation == null ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(shipment.currency)) {
      return null;
    }
    final result = await api.lookup('customs', {
      'asOf': date.toIso8601String().substring(0, 10),
      'scope': {
        'origin': origin,
        'destination': destination,
        'hs': hs,
        'currency': shipment.currency,
        'basis': 'declaredCustomsValue',
        'arrangement': 'unspecified',
      },
      'customsValue': valuation.format(6),
    });
    if (result == null) return null;
    final source = result['source'] as Map;
    final data = result['data'] as Map;
    Decimal? amount(String key) {
      final value = (data[key] as Map)['amount'];
      return value is String ? Decimal.parseCalculated(value) : null;
    }

    return TariffAmounts(
      currency: data['currency'] as String,
      source: '${source['title']} · ${source['url']}',
      version: source['version'] as String,
      verified: true,
      effectiveFrom: DateTime.parse(source['effectiveFrom'] as String),
      effectiveThrough: DateTime.parse(source['effectiveThrough'] as String)
          .add(
            const Duration(
              hours: 23,
              minutes: 59,
              seconds: 59,
              milliseconds: 999,
            ),
          ),
      duty: amount('duty'),
      taxes: amount('taxes'),
    );
  }
}
