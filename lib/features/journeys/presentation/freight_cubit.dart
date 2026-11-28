import 'package:flutter_bloc/flutter_bloc.dart';

import '../../access/domain/auth_repository.dart';
import '../domain/commercial_models.dart';
import '../domain/freight_repository.dart';
import '../domain/package_group.dart';

typedef FreightState = ({bool busy, FreightRecord data, String? error});

class FreightCubit extends Cubit<FreightState> {
  FreightCubit(this.repo) : super((busy: false, data: {}, error: null));
  final FreightRepository repo;

  Future<void> load(String path) => _run(() => repo.read(path));

  Future<void> write(
    String path,
    FreightRecord body, {
    bool replace = false,
    String? reload,
  }) => _run(() async {
    final result = await repo.write(path, body, replace: replace);
    return reload == null ? result : repo.read(reload);
  });

  Future<void> _run(Future<FreightRecord> Function() operation) async {
    if (isClosed || state.busy) return;
    emit((busy: true, data: state.data, error: null));
    try {
      final data = await operation();
      if (!isClosed) emit((busy: false, data: data, error: null));
    } catch (error) {
      if (!isClosed) {
        emit((
          busy: false,
          data: {},
          error: error is AuthFailure ? error.code : 'UNAVAILABLE',
        ));
      }
    }
  }
}

FreightRecord encodeFreightDraft(QuoteDraft draft) => {
  if (draft.mode case final mode?) 'mode': mode.name,
  'fields': {
    for (final entry in draft.fields.entries) entry.key.name: entry.value,
  },
  'services': draft.services.map((service) => service.name).toList(),
  'packages': [
    for (final group in draft.packages)
      {
        'type': group.type.name,
        'measure': group.measure.name,
        'mass': group.mass.name,
        for (final field in PackageField.values)
          field.name: group.values[field]?.trim() ?? '',
      },
  ],
};

QuoteDraft decodeFreightDraft(FreightRecord data) => QuoteDraft(
  mode: data['mode'] is String
      ? FreightMode.values.byName(data['mode'] as String)
      : null,
  fields: {
    for (final field in QuoteField.values)
      field: ((data['fields'] as Map)[field.name] as String?) ?? '',
  },
  services: {
    for (final service in data['services'] as List)
      FreightService.values.byName(service as String),
  },
  packages: [
    for (final group in data['packages'] as List)
      PackageInput(
        type: PackageType.values.byName(group['type'] as String),
        measure: MeasureUnit.values.byName(group['measure'] as String),
        mass: MassUnit.values.byName(group['mass'] as String),
        values: {
          for (final field in PackageField.values)
            field: group[field.name] as String,
        },
      ),
  ],
);
