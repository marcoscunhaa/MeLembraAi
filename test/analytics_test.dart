import 'package:flutter_test/flutter_test.dart';
import 'package:precocerto/data/models.dart';
import 'package:precocerto/logic/analytics.dart';

Purchase buy(
  int id, {
  int product = 1,
  int supplier = 1,
  required double price,
  double qty = 1,
  required DateTime date,
}) =>
    Purchase(
      id: id,
      productId: product,
      supplierId: supplier,
      unitPrice: price,
      quantity: qty,
      purchasedAt: date,
      productName: 'Produto $product',
      supplierName: 'Fornecedor $supplier',
    );

void main() {
  // Mais recente primeiro, como o banco devolve.
  final h3 = buy(3, supplier: 2, price: 12, date: DateTime(2026, 3, 10));
  final h2 = buy(2, supplier: 1, price: 10, date: DateTime(2026, 2, 10));
  final h1 = buy(1, supplier: 1, price: 8, date: DateTime(2026, 1, 10));
  final history = [h3, h2, h1];

  group('histórico do produto', () {
    test('variação frente à compra anterior e troca de fornecedor', () {
      final d = purchaseDeltas(history);
      expect(d[0].pctVsPrevious, closeTo(20, 1e-9));
      expect(d[0].supplierChanged, isTrue);
      expect(d[0].previousSupplierName, 'Fornecedor 1');
      expect(d[1].pctVsPrevious, closeTo(25, 1e-9));
      expect(d[1].supplierChanged, isFalse);
      expect(d[2].pctVsPrevious, isNull);
    });

    test('resumo', () {
      final s = summarize(history, now: DateTime(2026, 3, 20));
      expect(s.purchaseCount, 3);
      expect(s.last!.id, 3);
      expect(s.pctVsPrevious, closeTo(20, 1e-9));
      expect(s.pctVsFirst, closeTo(50, 1e-9));
      expect(s.average, closeTo(10, 1e-9));
      expect(s.cheapest!.id, 1);
      expect(s.priciest!.id, 3);
      expect(s.supplierCount, 2);
      expect(s.supplierChanged, isTrue);
      expect(s.daysSinceLast, 10);
      expect(s.bestSupplier!.supplierId, 1);
      expect(s.bestSupplier!.avgPrice, closeTo(9, 1e-9));
    });

    test('histórico vazio', () {
      final s = summarize(const []);
      expect(s.purchaseCount, 0);
      expect(s.last, isNull);
    });
  });

  group('visão geral', () {
    final seasonal = [
      buy(1, price: 10, date: DateTime(2026, 1, 15)),
      buy(2, price: 20, date: DateTime(2026, 7, 15)),
      // Produto com uma única compra não entra na sazonalidade.
      buy(3, product: 2, price: 99, date: DateTime(2026, 4, 1)),
    ];

    test('sazonalidade por mês do ano', () {
      final s = seasonality(seasonal);
      expect(s, hasLength(12));
      expect(s[0].deviationPct, closeTo(-33.333, 0.01));
      expect(s[0].samples, 1);
      expect(s[6].deviationPct, closeTo(33.333, 0.01));
      expect(s[3].deviationPct, isNull);
    });

    test('índice de preços mês a mês', () {
      final idx = priceIndexByMonth(seasonal);
      expect(idx, hasLength(2));
      expect(idx[0].year, 2026);
      expect(idx[0].month, 1);
      expect(idx[0].index, closeTo(66.667, 0.01));
      expect(idx[1].month, 7);
      expect(idx[1].index, closeTo(133.333, 0.01));
    });

    test('ranking de fornecedores', () {
      final scores = supplierScores([
        buy(1, supplier: 1, price: 10, date: DateTime(2026, 1, 15)),
        buy(2, supplier: 2, price: 20, date: DateTime(2026, 2, 15)),
      ]);
      expect(scores.first.supplierId, 1);
      expect(scores.first.index, closeTo(66.667, 0.01));
      expect(scores.last.supplierId, 2);
      expect(scores.last.index, closeTo(133.333, 0.01));
    });

    test('gasto por mês inclui meses sem compra', () {
      final spend = spendByMonth(
        [
          buy(1, price: 10, qty: 2, date: DateTime(2026, 11, 3)),
          buy(2, price: 5, date: DateTime(2026, 12, 1)),
        ],
        now: DateTime(2026, 12, 12),
        months: 3,
      );
      expect(spend.map((e) => e.month).toList(), [10, 11, 12]);
      expect(spend.map((e) => e.total).toList(), [0, 20, 5]);
    });

    test('gasto por mês atravessa a virada do ano', () {
      final spend = spendByMonth(const [], now: DateTime(2026, 1, 5), months: 3);
      expect(spend.map((e) => '${e.year}-${e.month}').toList(), ['2025-11', '2025-12', '2026-1']);
    });

    test('maiores variações de preço', () {
      final alerts = latestChanges([
        buy(1, price: 10, date: DateTime(2026, 1, 1)),
        buy(2, price: 12, date: DateTime(2026, 2, 1)),
        buy(3, product: 2, price: 100, date: DateTime(2026, 1, 1)),
        buy(4, product: 2, price: 90, date: DateTime(2026, 2, 1)),
        buy(5, product: 3, price: 7, date: DateTime(2026, 2, 1)),
      ]);
      expect(alerts, hasLength(2));
      expect(alerts[0].productId, 1);
      expect(alerts[0].pct, closeTo(20, 1e-9));
      expect(alerts[1].productId, 2);
      expect(alerts[1].pct, closeTo(-10, 1e-9));
    });
  });
}
