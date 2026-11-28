import 'package:flutter_test/flutter_test.dart';
import 'package:index_logistic/features/access/domain/auth_repository.dart';
import 'package:index_logistic/features/journeys/domain/commercial_models.dart';
import 'package:index_logistic/features/journeys/domain/freight_repository.dart';
import 'package:index_logistic/features/journeys/domain/package_group.dart';
import 'package:index_logistic/features/journeys/presentation/freight_cubit.dart';

class _Repository implements FreightRepository {
  bool allowed = true;

  @override
  Future<FreightRecord> read(String path) async {
    if (!allowed) throw const AuthFailure('ORGANIZATION_NOT_FOUND');
    return {'id': 'request', 'status': 'draft'};
  }

  @override
  Future<FreightRecord> write(
    String path,
    FreightRecord body, {
    bool replace = false,
  }) async => read(path);
}

void main() {
  test(
    'a server draft retains incomplete groups, units and decimal strings',
    () {
      final encoded = encodeFreightDraft(
        QuoteDraft(
          mode: FreightMode.sea,
          fields: {QuoteField.origin: 'Alexandria'},
          packages: [
            PackageInput(
              measure: MeasureUnit.inch,
              mass: MassUnit.pound,
              values: {PackageField.length: '12.0001'},
            ),
          ],
        ),
      );
      final draft = decodeFreightDraft(encoded);
      expect(draft.mode, FreightMode.sea);
      expect(draft.text(QuoteField.origin), 'Alexandria');
      expect(draft.packages.single.measure, MeasureUnit.inch);
      expect(draft.packages.single.mass, MassUnit.pound);
      expect(draft.packages.single.values[PackageField.length], '12.0001');
      expect(draft.packages.single.group, isNull);
    },
  );

  test('loss of organization access clears private request state', () async {
    final repo = _Repository();
    final cubit = FreightCubit(repo);
    addTearDown(cubit.close);
    await cubit.load('organizations/test/freight/request');
    expect(cubit.state.data['id'], 'request');
    repo.allowed = false;
    await cubit.load('organizations/test/freight/request');
    expect(cubit.state.error, 'ORGANIZATION_NOT_FOUND');
    expect(cubit.state.data, isEmpty);
  });
}
