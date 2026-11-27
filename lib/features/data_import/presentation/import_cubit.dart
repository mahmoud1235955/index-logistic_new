import 'package:flutter_bloc/flutter_bloc.dart';

import '../../access/domain/auth_repository.dart';
import '../domain/import_repository.dart';

class ImportState {
  const ImportState({
    this.access,
    this.organization,
    this.batches = const [],
    this.selected,
    this.next,
    this.busy = false,
    this.error,
  });

  final ImportAccess? access;
  final String? organization;
  final List<ImportBatch> batches;
  final ImportBatch? selected;
  final String? next;
  final bool busy;
  final String? error;

  bool get canBrowse => organization != null || access?.reviewer == true;
}

class ImportCubit extends Cubit<ImportState> {
  ImportCubit(this.repository) : super(const ImportState());

  final ImportRepository repository;

  Future<void> load() => _run(() async {
    final access = await repository.access();
    final organization = access.organizations.firstOrNull?.id;
    if (organization == null && !access.reviewer) {
      return ImportState(access: access);
    }
    final page = await repository.list(organization);
    return ImportState(
      access: access,
      organization: organization,
      batches: page.batches,
      next: page.next,
    );
  });

  Future<void> choose(String? organization) => _run(() async {
    final page = await repository.list(organization);
    return ImportState(
      access: state.access,
      organization: organization,
      batches: page.batches,
      next: page.next,
    );
  });

  Future<void> more() => _run(() async {
    final page = await repository.list(state.organization, after: state.next);
    return ImportState(
      access: state.access,
      organization: state.organization,
      batches: [...state.batches, ...page.batches],
      selected: state.selected,
      next: page.next,
    );
  });

  Future<void> select(String id) => _run(() async {
    final batch = await repository.detail(state.organization, id);
    return _snapshot(selected: batch);
  });

  Future<void> upload(ImportUpload file) =>
      _mutate(() => repository.upload(state.organization!, file));
  Future<void> preview(Map<String, int> mapping) => _mutate(
    () => repository.preview(state.organization!, state.selected!.id, mapping),
  );
  Future<void> apply() => _mutate(
    () => repository.apply(
      state.organization!,
      state.selected!.id,
      state.selected!.previewToken!,
    ),
  );
  Future<void> approve(String reference, String publicSource) => _mutate(
    () => repository.approve(state.selected!.id, reference, publicSource),
  );
  Future<void> rollback() => _mutate(
    () => repository.rollback(state.organization, state.selected!.id),
  );

  Future<void> _mutate(Future<ImportBatch> Function() action) => _run(() async {
    final updated = await action();
    final remaining = state.batches.where((batch) => batch.id != updated.id);
    return _snapshot(
      selected: updated,
      batches: [
        if (state.organization != null ||
            updated.status != ImportStatus.rolledBack)
          updated,
        ...remaining,
      ],
    );
  });

  Future<void> _run(Future<ImportState> Function() work) async {
    if (state.busy || isClosed) return;
    emit(_snapshot(busy: true));
    try {
      final result = await work();
      if (!isClosed) emit(result);
    } on AuthFailure catch (error) {
      if (!isClosed) emit(_snapshot(error: error.code));
    } catch (_) {
      if (!isClosed) emit(_snapshot(error: 'UNAVAILABLE'));
    }
  }

  ImportState _snapshot({
    ImportBatch? selected,
    List<ImportBatch>? batches,
    bool busy = false,
    String? error,
  }) => ImportState(
    access: state.access,
    organization: state.organization,
    next: state.next,
    batches: batches ?? state.batches,
    selected: selected ?? state.selected,
    busy: busy,
    error: error,
  );
}
