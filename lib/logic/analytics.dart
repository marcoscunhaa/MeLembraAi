import '../data/models.dart';

int _byDateThenId(Purchase a, Purchase b) {
  final c = a.purchasedAt.compareTo(b.purchasedAt);
  return c != 0 ? c : a.id.compareTo(b.id);
}

double pctChange(double from, double to) => from == 0 ? 0 : (to - from) / from * 100;

/// Agrupa por produto, cada grupo em ordem cronológica (mais antiga primeiro).
Map<int, List<Purchase>> groupByProduct(Iterable<Purchase> all) {
  final map = <int, List<Purchase>>{};
  for (final p in all) {
    (map[p.productId] ??= <Purchase>[]).add(p);
  }
  for (final list in map.values) {
    list.sort(_byDateThenId);
  }
  return map;
}

// -----------------------------------------------------------------------------
// Histórico de um produto
// -----------------------------------------------------------------------------

class PurchaseDelta {
  final Purchase purchase;

  /// Variação do preço unitário em relação à compra anterior do mesmo produto.
  final double? pctVsPrevious;
  final bool supplierChanged;
  final String? previousSupplierName;

  const PurchaseDelta({
    required this.purchase,
    this.pctVsPrevious,
    this.supplierChanged = false,
    this.previousSupplierName,
  });
}

/// Variação de cada compra frente à compra anterior do mesmo produto.
Map<int, PurchaseDelta> deltasById(Iterable<Purchase> all) {
  final out = <int, PurchaseDelta>{};
  for (final list in groupByProduct(all).values) {
    for (var i = 0; i < list.length; i++) {
      final cur = list[i];
      final prev = i > 0 ? list[i - 1] : null;
      out[cur.id] = PurchaseDelta(
        purchase: cur,
        pctVsPrevious: prev == null ? null : pctChange(prev.netUnitPrice, cur.netUnitPrice),
        supplierChanged: prev != null && prev.supplierId != cur.supplierId,
        previousSupplierName: prev?.supplierName,
      );
    }
  }
  return out;
}

/// [historyDesc] vem do banco: mais recente primeiro.
List<PurchaseDelta> purchaseDeltas(List<Purchase> historyDesc) {
  final map = deltasById(historyDesc);
  return historyDesc.map((p) => map[p.id]!).toList();
}

class SupplierPrice {
  final int supplierId;
  final String name;
  final double avgPrice;
  final int count;
  const SupplierPrice(this.supplierId, this.name, this.avgPrice, this.count);
}

/// Custo real médio (já com desconto) por fornecedor, do mais barato para o mais caro.
List<SupplierPrice> supplierPrices(List<Purchase> history) {
  final sums = <int, double>{};
  final counts = <int, int>{};
  final names = <int, String>{};
  for (final p in history) {
    sums[p.supplierId] = (sums[p.supplierId] ?? 0.0) + p.netUnitPrice;
    counts[p.supplierId] = (counts[p.supplierId] ?? 0) + 1;
    names[p.supplierId] = p.supplierName ?? 'Fornecedor ${p.supplierId}';
  }
  final out = [
    for (final id in sums.keys) SupplierPrice(id, names[id]!, sums[id]! / counts[id]!, counts[id]!),
  ];
  out.sort((a, b) => a.avgPrice.compareTo(b.avgPrice));
  return out;
}

class ProductSummary {
  final int purchaseCount;
  final Purchase? last;
  final Purchase? previous;
  final Purchase? first;
  final Purchase? cheapest;
  final Purchase? priciest;
  final double? average;
  final int supplierCount;
  final double? pctVsPrevious;
  final double? pctVsFirst;
  final bool supplierChanged;
  final int? daysSinceLast;
  final SupplierPrice? bestSupplier;

  const ProductSummary({
    required this.purchaseCount,
    this.last,
    this.previous,
    this.first,
    this.cheapest,
    this.priciest,
    this.average,
    this.supplierCount = 0,
    this.pctVsPrevious,
    this.pctVsFirst,
    this.supplierChanged = false,
    this.daysSinceLast,
    this.bestSupplier,
  });
}

/// [historyDesc]: compras do produto, mais recente primeiro.
ProductSummary summarize(List<Purchase> historyDesc, {DateTime? now}) {
  if (historyDesc.isEmpty) return const ProductSummary(purchaseCount: 0);

  final last = historyDesc.first;
  final previous = historyDesc.length > 1 ? historyDesc[1] : null;
  final first = historyDesc.last;

  var cheapest = historyDesc.first;
  var priciest = historyDesc.first;
  var sum = 0.0;
  for (final p in historyDesc) {
    if (p.netUnitPrice < cheapest.netUnitPrice) cheapest = p;
    if (p.netUnitPrice > priciest.netUnitPrice) priciest = p;
    sum += p.netUnitPrice;
  }

  final suppliers = supplierPrices(historyDesc);
  final today = now ?? DateTime.now();
  final days = today.difference(last.purchasedAt).inDays;

  return ProductSummary(
    purchaseCount: historyDesc.length,
    last: last,
    previous: previous,
    first: historyDesc.length > 1 ? first : null,
    cheapest: cheapest,
    priciest: priciest,
    average: sum / historyDesc.length,
    supplierCount: suppliers.length,
    pctVsPrevious: previous == null ? null : pctChange(previous.netUnitPrice, last.netUnitPrice),
    pctVsFirst: historyDesc.length > 1 ? pctChange(first.netUnitPrice, last.netUnitPrice) : null,
    supplierChanged: previous != null && previous.supplierId != last.supplierId,
    daysSinceLast: days < 0 ? 0 : days,
    bestSupplier: suppliers.length > 1 ? suppliers.first : null,
  );
}

// -----------------------------------------------------------------------------
// Visão geral (todos os produtos)
// -----------------------------------------------------------------------------

class PriceAlert {
  final int productId;
  final String productName;
  final String? supplierName;
  final double previousPrice;
  final double lastPrice;
  final double pct;
  final DateTime date;
  final bool supplierChanged;

  const PriceAlert({
    required this.productId,
    required this.productName,
    required this.supplierName,
    required this.previousPrice,
    required this.lastPrice,
    required this.pct,
    required this.date,
    required this.supplierChanged,
  });
}

/// Produtos cuja última compra mudou de preço, das maiores variações para as menores.
List<PriceAlert> latestChanges(Iterable<Purchase> all, {int limit = 5}) {
  final alerts = <PriceAlert>[];
  for (final list in groupByProduct(all).values) {
    if (list.length < 2) continue;
    final last = list[list.length - 1];
    final prev = list[list.length - 2];
    final pct = pctChange(prev.netUnitPrice, last.netUnitPrice);
    if (pct.abs() < 0.05 && prev.supplierId == last.supplierId) continue;
    alerts.add(PriceAlert(
      productId: last.productId,
      productName: last.productName ?? 'Produto ${last.productId}',
      supplierName: last.supplierName,
      previousPrice: prev.netUnitPrice,
      lastPrice: last.netUnitPrice,
      pct: pct,
      date: last.purchasedAt,
      supplierChanged: prev.supplierId != last.supplierId,
    ));
  }
  alerts.sort((a, b) => b.pct.abs().compareTo(a.pct.abs()));
  return alerts.take(limit).toList();
}

/// Cada compra vira uma razão "preço / preço médio do próprio produto". Assim produtos de
/// valores muito diferentes (sofá e almofada) podem ser comparados entre si.
/// Só entram produtos com pelo menos 2 compras.
Iterable<MapEntry<Purchase, double>> _normalized(Iterable<Purchase> all) sync* {
  for (final list in groupByProduct(all).values) {
    if (list.length < 2) continue;
    final avg = list.fold<double>(0, (s, p) => s + p.netUnitPrice) / list.length;
    if (avg <= 0) continue;
    for (final p in list) {
      yield MapEntry(p, p.netUnitPrice / avg);
    }
  }
}

class MonthStat {
  /// 1 = janeiro ... 12 = dezembro.
  final int month;

  /// Quanto, em média, o preço pago nesse mês ficou acima (+) ou abaixo (-) da média do produto.
  final double? deviationPct;
  final int samples;
  const MonthStat(this.month, this.deviationPct, this.samples);
}

/// Sazonalidade: desvio médio de preço por mês do calendário (sempre 12 itens).
List<MonthStat> seasonality(Iterable<Purchase> all) {
  final sums = List<double>.filled(12, 0);
  final counts = List<int>.filled(12, 0);
  for (final e in _normalized(all)) {
    final m = e.key.purchasedAt.month - 1;
    sums[m] += e.value;
    counts[m]++;
  }
  return List<MonthStat>.generate(
    12,
    (i) => MonthStat(i + 1, counts[i] == 0 ? null : (sums[i] / counts[i] - 1) * 100, counts[i]),
  );
}

class MonthIndex {
  final int year;
  final int month;

  /// 100 = preço médio de cada produto.
  final double index;
  final int samples;
  const MonthIndex(this.year, this.month, this.index, this.samples);
}

/// Índice de preços mês a mês, em ordem cronológica.
List<MonthIndex> priceIndexByMonth(Iterable<Purchase> all) {
  final sums = <int, double>{};
  final counts = <int, int>{};
  for (final e in _normalized(all)) {
    final key = e.key.purchasedAt.year * 100 + e.key.purchasedAt.month;
    sums[key] = (sums[key] ?? 0.0) + e.value;
    counts[key] = (counts[key] ?? 0) + 1;
  }
  final keys = sums.keys.toList()..sort();
  return [
    for (final k in keys) MonthIndex(k ~/ 100, k % 100, sums[k]! / counts[k]! * 100, counts[k]!),
  ];
}

class SupplierScore {
  final int supplierId;
  final String name;

  /// 100 = na média; abaixo de 100 = costuma vender mais barato que a média dos produtos.
  final double index;
  final int purchases;
  const SupplierScore(this.supplierId, this.name, this.index, this.purchases);
}

/// Ranking de fornecedores, do mais barato para o mais caro.
List<SupplierScore> supplierScores(Iterable<Purchase> all) {
  final sums = <int, double>{};
  final counts = <int, int>{};
  final names = <int, String>{};
  for (final e in _normalized(all)) {
    final id = e.key.supplierId;
    sums[id] = (sums[id] ?? 0.0) + e.value;
    counts[id] = (counts[id] ?? 0) + 1;
    names[id] = e.key.supplierName ?? 'Fornecedor $id';
  }
  final out = [
    for (final id in sums.keys) SupplierScore(id, names[id]!, sums[id]! / counts[id]! * 100, counts[id]!),
  ];
  out.sort((a, b) => a.index.compareTo(b.index));
  return out;
}

class MonthSpend {
  final int year;
  final int month;
  final double total;
  const MonthSpend(this.year, this.month, this.total);
}

/// Última compra de um produto comparada com a anterior (custo real, já com desconto).
class PriceChange {
  final Purchase previous;
  final Purchase current;

  /// Variação do custo unitário real em %: positivo = ficou mais caro.
  final double pct;
  const PriceChange({required this.previous, required this.current, required this.pct});
}

/// Variação de custo causada pela compra [purchaseId]. Só existe quando ela é a mais
/// recente do produto (lançar uma compra antiga não deve gerar alerta) e há uma anterior.
/// [historyDesc]: compras do produto, mais recente primeiro.
PriceChange? detectPriceChange(List<Purchase> historyDesc, int purchaseId) {
  if (historyDesc.length < 2 || historyDesc.first.id != purchaseId) return null;
  final current = historyDesc[0];
  final previous = historyDesc[1];
  return PriceChange(
    previous: previous,
    current: current,
    pct: pctChange(previous.netUnitPrice, current.netUnitPrice),
  );
}

/// Quanto os descontos economizaram nos últimos [months] meses (mesma janela de [spendByMonth]).
double totalSavings(Iterable<Purchase> all, {DateTime? now, int months = 12}) {
  final today = now ?? DateTime.now();
  final start = DateTime(today.year, today.month - (months - 1), 1);
  var sum = 0.0;
  for (final p in all) {
    if (!p.purchasedAt.isBefore(start)) sum += p.savings;
  }
  return sum;
}

/// Gasto total (preço x quantidade) nos últimos [months] meses, incluindo meses sem compra.
List<MonthSpend> spendByMonth(Iterable<Purchase> all, {DateTime? now, int months = 12}) {
  final today = now ?? DateTime.now();
  final totals = <int, double>{};
  for (final p in all) {
    final key = p.purchasedAt.year * 100 + p.purchasedAt.month;
    totals[key] = (totals[key] ?? 0.0) + p.total;
  }
  final out = <MonthSpend>[];
  for (var i = months - 1; i >= 0; i--) {
    final d = DateTime(today.year, today.month - i, 1);
    out.add(MonthSpend(d.year, d.month, totals[d.year * 100 + d.month] ?? 0.0));
  }
  return out;
}
