import '../data/models.dart';

/// Margem de lucro sobre o preço de venda, em %: (venda - custo) / venda.
double? marginPct(double? salePrice, double? cost) {
  if (salePrice == null || cost == null || salePrice <= 0) return null;
  return (salePrice - cost) / salePrice * 100;
}

/// Lucro em reais por unidade vendida.
double? profitPerUnit(double? salePrice, double? cost) {
  if (salePrice == null || cost == null) return null;
  return salePrice - cost;
}

/// Preço de venda necessário para atingir a margem desejada sobre o custo.
double? suggestedPrice(double cost, double targetMarginPct) {
  if (targetMarginPct >= 100) return null;
  return cost / (1 - targetMarginPct / 100);
}

enum MarginLevel { good, warn, bad }

/// Boa: atingiu a meta. Atenção: até metade da meta. Ruim: abaixo disso (ou prejuízo).
MarginLevel marginLevel(double margin, double target) {
  if (margin >= target) return MarginLevel.good;
  if (margin >= target / 2) return MarginLevel.warn;
  return MarginLevel.bad;
}

/// O que um aumento (ou queda) de custo faz com a margem de um produto.
class MarginImpact {
  final double marginBefore;
  final double marginAfter;

  /// Preço de venda que mantém a margem de antes com o custo novo.
  final double? priceToKeepMargin;

  const MarginImpact({
    required this.marginBefore,
    required this.marginAfter,
    this.priceToKeepMargin,
  });
}

/// Null quando o produto não tem preço de venda (não dá para calcular margem).
MarginImpact? marginImpact({
  required double? salePrice,
  required double oldCost,
  required double newCost,
}) {
  final before = marginPct(salePrice, oldCost);
  final after = marginPct(salePrice, newCost);
  if (before == null || after == null) return null;
  return MarginImpact(
    marginBefore: before,
    marginAfter: after,
    priceToKeepMargin: before < 100 ? newCost / (1 - before / 100) : null,
  );
}

class ProductMargin {
  final Product product;
  final double marginPct;
  const ProductMargin(this.product, this.marginPct);
}

/// Produtos que têm preço de venda e custo, da menor margem para a maior.
List<ProductMargin> productMargins(Iterable<Product> products) {
  final out = <ProductMargin>[];
  for (final p in products) {
    final m = marginPct(p.salePrice, p.lastPrice);
    if (m != null) out.add(ProductMargin(p, m));
  }
  out.sort((a, b) => a.marginPct.compareTo(b.marginPct));
  return out;
}

/// Média simples das margens (null se não houver nenhuma).
double? averageMargin(List<ProductMargin> margins) {
  if (margins.isEmpty) return null;
  final sum = margins.fold<double>(0, (a, b) => a + b.marginPct);
  return sum / margins.length;
}
