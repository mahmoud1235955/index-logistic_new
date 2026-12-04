typedef TradeRecord = Map<String, Object?>;
typedef TradePage = ({List<TradeRecord> rows, String? next});

enum TradeFlow { import, export }

enum TradeTab { products, partners, companies }

abstract interface class TradeExplorerRepository {
  Future<TradePage> tradeCountries(Map<String, String> filters);
  Future<TradePage> tradeDashboard(
    String country,
    TradeFlow flow,
    TradeTab tab,
    Map<String, String> filters,
  );
}
