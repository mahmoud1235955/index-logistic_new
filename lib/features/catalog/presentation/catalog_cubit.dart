import 'package:flutter_bloc/flutter_bloc.dart';

import '../domain/service_category.dart';

class CatalogState {
  const CatalogState(
    this.query,
    this.results, {
    this.loading = false,
    this.failed = false,
  });

  final String query;
  final List<ServiceCategory> results;
  final bool loading, failed;
}

class CatalogCubit extends Cubit<CatalogState> {
  CatalogCubit(this.repository)
    : super(CatalogState('', repository.categories));

  final CategoryRepository repository;

  Future<void> load() async {
    if (state.loading || repository.categories.isNotEmpty) return;
    emit(CatalogState(state.query, state.results, loading: true));
    try {
      await repository.loadCategories();
      if (!isClosed) _search(state.query);
    } catch (_) {
      if (!isClosed) {
        emit(CatalogState(state.query, state.results, failed: true));
      }
    }
  }

  void search(String value) {
    _search(value, loading: state.loading, failed: state.failed);
  }

  void _search(String value, {bool loading = false, bool failed = false}) {
    final terms = _normalize(value).split(' ').where((term) => term.isNotEmpty);
    final results = repository.categories.where((category) {
      final searchable = _normalize(
        '${category.id} ${category.nameAr} ${category.nameEn}',
      );
      return terms.every(searchable.contains);
    });
    emit(
      CatalogState(
        value,
        List.unmodifiable(results),
        loading: loading,
        failed: failed,
      ),
    );
  }

  static String _normalize(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[\u0640\u064B-\u065F\u0670]'), '')
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAllMapped(RegExp('[٠-٩۰-۹]'), (match) {
        final digit = match[0]!.codeUnitAt(0);
        return (digit >= 0x06F0 ? digit - 0x06F0 : digit - 0x0660).toString();
      })
      .replaceAll(RegExp(r'[-\u2010-\u2015]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
