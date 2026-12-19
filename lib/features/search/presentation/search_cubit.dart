import 'dart:async';
import '../../../core/state/client_state_repository.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../directory/domain/directory_repository.dart';
import '../domain/search_repository.dart';

class SearchState {
  const SearchState(
    this.filters, {
    this.results = const [],
    this.next,
    this.loading = false,
    this.failed = false,
    this.countries = const [],
    this.countriesFailed = false,
  });

  final SearchFilters filters;
  final List<SearchHit> results;
  final String? next;
  final bool loading, failed, countriesFailed;
  final List<DirectoryCountry> countries;
}

class SearchCubit extends Cubit<SearchState> {
  static final _categoryCode = RegExp(r'^CAT-[0-9]{2}$', caseSensitive: false);

  SearchCubit(this.repository, {this.persistence})
    : super(SearchState(persistence?.search ?? const SearchFilters()));

  final SearchRepository repository;
  final WorkspacePreferences? persistence;
  Timer? _debounce;
  int _generation = 0;

  Future<void> loadCountries() async {
    try {
      final values = await repository.getCountries();
      if (!isClosed) _updateCountries(values);
    } catch (_) {
      if (!isClosed) _updateCountries(state.countries, failed: true);
    }
  }

  void _updateCountries(List<DirectoryCountry> values, {bool failed = false}) {
    emit(
      SearchState(
        state.filters,
        countries: values,
        countriesFailed: failed,
        results: state.results,
        next: state.next,
        loading: state.loading,
        failed: state.failed,
      ),
    );
  }

  void query(String value) =>
      change(state.filters.withQuery(value), debounce: true);

  void change(SearchFilters filters, {bool debounce = false}) {
    final previous = state.filters;
    if (previous.entity != filters.entity ||
        previous.country != filters.country ||
        previous.sector != filters.sector ||
        previous.verification != filters.verification) {
      persistence?.saveSearch(filters);
    }
    _debounce?.cancel();
    final generation = ++_generation;
    _emit(filters, loading: filters.active);
    if (!filters.active) return;
    if (debounce) {
      _debounce = Timer(
        const Duration(milliseconds: 275),
        () => unawaited(_fetch(generation, filters)),
      );
    } else {
      unawaited(_fetch(generation, filters));
    }
  }

  void retry() {
    if (state.next != null) {
      more();
    } else {
      change(state.filters);
    }
  }

  void more() {
    final next = state.next;
    if (next == null || state.loading) return;
    final results = state.results;
    _emit(state.filters, results: results, next: next, loading: true);
    unawaited(
      _fetch(++_generation, state.filters, previous: results, after: next),
    );
  }

  Future<void> _fetch(
    int generation,
    SearchFilters filters, {
    List<SearchHit> previous = const [],
    String? after,
  }) async {
    try {
      final query = filters.query.trim();
      final exactCategory =
          (filters.entity == SearchEntity.category ||
              (filters.entity == null &&
                  filters.country == null &&
                  filters.sector == null &&
                  filters.activity.trim().isEmpty &&
                  filters.verification == null)) &&
          _categoryCode.hasMatch(query);
      final page = await repository.find(
        exactCategory
            ? SearchFilters(query: query, entity: SearchEntity.category)
            : filters,
        after: after,
      );
      if (!isClosed && generation == _generation) {
        final unique = <(SearchEntity, String), SearchHit>{};
        for (final hit in [...previous, ...page.items]) {
          if (!exactCategory ||
              (hit.entity == SearchEntity.category &&
                  hit.id == query.toUpperCase())) {
            unique.putIfAbsent((hit.entity, hit.id), () => hit);
          }
        }
        _emit(
          filters,
          results: unique.values.toList(growable: false),
          next: exactCategory || page.next == after ? null : page.next,
        );
      }
    } catch (_) {
      if (!isClosed && generation == _generation) {
        _emit(filters, results: previous, next: after, failed: true);
      }
    }
  }

  void _emit(
    SearchFilters filters, {
    List<SearchHit> results = const [],
    String? next,
    bool loading = false,
    bool failed = false,
  }) => emit(
    SearchState(
      filters,
      results: results,
      next: next,
      loading: loading,
      failed: failed,
      countries: state.countries,
      countriesFailed: state.countriesFailed,
    ),
  );

  @override
  Future<void> close() {
    _debounce?.cancel();
    return super.close();
  }
}
