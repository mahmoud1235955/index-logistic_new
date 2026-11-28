import '../../trade/data/http_tariffs.dart';
import '../../trade/domain/decimal.dart';
import '../domain/country_rule_provider.dart';
import '../domain/customs_calculation.dart';
import '../domain/import_eligibility.dart';
import '../domain/legal_reference.dart';
import '../domain/vehicle_profile.dart';
import 'local_vehicle_rules.dart';

class HttpVehicleRules implements CountryRuleProvider {
  const HttpVehicleRules(this.api);
  final CalculatorApi api;

  @override
  Future<VehicleRuleSet> lookup(VehicleRuleQuery query) async {
    if (query.scenario != VehicleScenario.unverified) {
      return const LocalVehicleRules().lookup(query);
    }
    final scope = <String, Object?>{'destination': query.destination};
    for (final field in [
      VehicleField.category,
      VehicleField.fuel,
      VehicleField.condition,
      VehicleField.manufacturer,
      VehicleField.model,
      VehicleField.importer,
      VehicleField.use,
      VehicleField.regime,
      VehicleField.residency,
      VehicleField.preferenceProgram,
      VehicleField.preference,
      VehicleField.documents,
      VehicleField.specification,
    ]) {
      final value = query.profile.text(field);
      if (value.isNotEmpty) scope[field.name] = value;
    }
    for (final field in [VehicleField.origin, VehicleField.exportCountry]) {
      final code = query.profile.text(field).toUpperCase();
      if (!RegExp(r'^[A-Z]{2}$').hasMatch(code)) return const VehicleRuleSet();
      scope[field.name] = code;
    }
    final tariffCode = query.profile.text(VehicleField.tariffCode);
    if (tariffCode.isNotEmpty) scope['tariffCode'] = tariffCode;
    for (final field in [
      VehicleField.manufacturingYear,
      VehicleField.modelYear,
      VehicleField.engineCc,
      VehicleField.seatCount,
      VehicleField.temporaryDays,
    ]) {
      final value = query.profile.number(field);
      if (value != null) scope[field.name] = value.toInt();
    }
    for (final field in [VehicleField.powerKw, VehicleField.payloadKg]) {
      final value = Decimal.parse(query.profile.text(field));
      if (value != null) scope[field.name] = value.format(6);
    }
    final payload = {
      'asOf': query.date.toIso8601String().substring(0, 10),
      'scope': scope,
    };
    final results = await Future.wait([
      api.lookup('vehicle-eligibility', payload),
      api.lookup('vehicle-customs', payload),
    ]);
    return VehicleRuleSet(
      eligibility: _eligibility(results[0]),
      customs: _customs(results[1]),
    );
  }

  LegalReference _reference(Map source) => LegalReference(
    verification: Verification.verified,
    effectiveFrom: DateTime.parse(source['effectiveFrom'] as String),
    effectiveUntil: DateTime.parse(source['effectiveThrough'] as String).add(
      const Duration(hours: 23, minutes: 59, seconds: 59, milliseconds: 999),
    ),
    title: '${source['title']} · ${source['version']}',
    url: Uri.parse(source['url'] as String),
  );

  EligibilityRule? _eligibility(Map<String, Object?>? result) {
    if (result == null) return null;
    final data = result['data'] as Map;
    final reason = data['reason'] as Map;
    return EligibilityRule(
      status: EligibilityStatus.values.byName(data['status'] as String),
      reference: _reference(result['source'] as Map),
      documents: [
        for (final value in data['documents'] as List)
          SupportingDocument.values.byName(value as String),
      ],
      reason: (
        english: reason['english'] as String,
        arabic: reason['arabic'] as String,
      ),
    );
  }

  CustomsRules? _customs(Map<String, Object?>? result) {
    if (result == null) return null;
    final data = result['data'] as Map;
    final reference = _reference(result['source'] as Map);
    return CustomsRules(
      reference: reference,
      valuation: [
        for (final value in data['valuation'] as List)
          CalculationBase.values.byName(value as String),
      ],
      charges: [
        for (final line in data['charges'] as List)
          ChargeRule(
            charge: Charge.values.byName(line['charge'] as String),
            status: ChargeStatus.values.byName(line['status'] as String),
            exactRate: line['rate'] as String?,
            bases: [
              for (final value in (line['bases'] as List? ?? []))
                CalculationBase.values.byName(value as String),
            ],
            dependencies: [
              for (final value in (line['dependencies'] as List? ?? []))
                Charge.values.byName(value as String),
            ],
            reference: reference,
          ),
      ],
    );
  }
}
