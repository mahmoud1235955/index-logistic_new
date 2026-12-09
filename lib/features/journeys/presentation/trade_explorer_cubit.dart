import 'package:flutter_bloc/flutter_bloc.dart';

import '../../directory/domain/trade_explorer_repository.dart';
import '../../home/domain/home_repository.dart';

typedef TradeExplorerState = ({
  TradeTab tab,
  Map<String, String> filters,
  List<TradeRecord> rows,
  String? next,
  bool loading,
  HomeRepositoryFailureKind? failure,
});

class TradeExplorerCubit extends Cubit<TradeExplorerState> {
  TradeExplorerCubit(
    this.repository,
    this.flow, {
    this.country,
    this.fixed = const {},
    TradeTab initialTab = TradeTab.products,
    Map<String, String> initialFilters = const {},
  }) : super((
         tab: initialTab,
         filters: Map.unmodifiable(initialFilters),
         rows: [],
         next: null,
         loading: false,
         failure: null,
       ));

  final TradeExplorerRepository repository;
  final TradeFlow flow;
  final String? country;
  final Map<String, String> fixed;
  int _request = 0;

  Future<void> load() => _read(state.tab, state.filters);

  Future<void> change(Map<String, String> filters, {TradeTab? tab}) =>
      _read(tab ?? state.tab, Map.unmodifiable(filters));

  Future<void> more() async {
    if (state.loading || state.next == null) return;
    await _read(state.tab, state.filters, append: true);
  }

  Future<void> _read(
    TradeTab tab,
    Map<String, String> filters, {
    bool append = false,
  }) async {
    if (isClosed) return;
    final id = ++_request;
    final old = state;
    final rows = append ? old.rows : const <TradeRecord>[];
    emit((
      tab: tab,
      filters: filters,
      rows: rows,
      next: append ? old.next : null,
      loading: true,
      failure: null,
    ));
    try {
      final query = {
        ...filters,
        ...fixed,
        if (append && old.next != null) 'after': old.next!,
      };
      final result = country == null
          ? await repository.tradeCountries(query)
          : await repository.tradeDashboard(country!, flow, tab, query);
      if (isClosed || id != _request) return;
      emit((
        tab: tab,
        filters: filters,
        rows: [...rows, ...result.rows],
        next: append && old.next == result.next ? null : result.next,
        loading: false,
        failure: null,
      ));
    } catch (error) {
      if (isClosed || id != _request) return;
      emit((
        tab: tab,
        filters: filters,
        rows: rows,
        next: append ? old.next : null,
        loading: false,
        failure: error is HomeRepositoryException
            ? error.kind
            : HomeRepositoryFailureKind.error,
      ));
    }
  }
}
