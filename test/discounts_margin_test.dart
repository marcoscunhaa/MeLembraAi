import 'package:flutter_test/flutter_test.dart';
import 'package:precocerto/data/models.dart';
import 'package:precocerto/data/settings.dart';
import 'package:precocerto/logic/analytics.dart';
import 'package:precocerto/logic/discounts.dart';
import 'package:precocerto/logic/margin.dart';

Purchase buy(
  int id, {
  required double price,
  double qty = 1,
  double discount = 0,
  required DateTime date,
}) =>
    Purchase(
      id: id,
      productId: 1,
      supplierId: 1,
      unitPrice: price,
      quantity: qty,
      purchasedAt: date,
      discountPct: discount,
    );

void main() {
  final rules = [
    DiscountRule.volume(minQuantity: 10, percent: 5),
    DiscountRule.volume(minQuantity: 50, percent: 8),
    DiscountRule.payment(method: 'pix', percent: 10),
  ];

  group('applyRules', () {
    test('sem regra atingida, sem desconto', () {
      final r = applyRules(rules, quantity: 3, paymentMethod: 'credito');
      expect(r.percent, 0);
      expect(r.hasAny, isFalse);
    });

    test('usa a melhor faixa de quantidade atingida', () {
      final r = applyRules(rules, quantity: 60);
      expect(r.percent, closeTo(8, 1e-9));
      expect(r.volume!.minQuantity, 50);
    });

    test('quantidade e pagamento combinam em cascata', () {
      final r = applyRules(rules, quantity: 10, paymentMethod: 'pix');
      expect(r.percent, closeTo(14.5, 1e-9));
    });

    test('nextVolumeTier aponta a próxima faixa', () {
      final next = nextVolumeTier(rules, 12, currentVolumePercent: 5);
      expect(next!.minQuantity, 50);
      expect(nextVolumeTier(rules, 60, currentVolumePercent: 8), isNull);
    });

    test('betterPaymentOption sugere o pix quando paga de outro jeito', () {
      expect(betterPaymentOption(rules, 'credito')!.paymentMethod, 'pix');
      expect(betterPaymentOption(rules, 'pix'), isNull);
    });
  });

  group('Purchase', () {
    test('custo real, total e economia', () {
      final p = buy(1, price: 100, qty: 4, discount: 10, date: DateTime(2026, 1, 1));
      expect(p.netUnitPrice, closeTo(90, 1e-9));
      expect(p.total, closeTo(360, 1e-9));
      expect(p.grossTotal, closeTo(400, 1e-9));
      expect(p.savings, closeTo(40, 1e-9));
    });
  });

  group('margem', () {
    test('margem e lucro', () {
      expect(marginPct(100, 60), closeTo(40, 1e-9));
      expect(profitPerUnit(100, 60), closeTo(40, 1e-9));
      expect(marginPct(null, 60), isNull);
    });

    test('preço sugerido para a meta', () {
      expect(suggestedPrice(60, 40), closeTo(100, 1e-9));
    });

    test('níveis', () {
      expect(marginLevel(45, 40), MarginLevel.good);
      expect(marginLevel(25, 40), MarginLevel.warn);
      expect(marginLevel(10, 40), MarginLevel.bad);
    });

    test('impacto de um aumento de custo', () {
      final i = marginImpact(salePrice: 100, oldCost: 60, newCost: 70)!;
      expect(i.marginBefore, closeTo(40, 1e-9));
      expect(i.marginAfter, closeTo(30, 1e-9));
      expect(i.priceToKeepMargin, closeTo(70 / 0.6, 1e-9));
    });
  });

  group('analytics com custo real', () {
    test('detectPriceChange usa o custo com desconto', () {
      final newer = buy(2, price: 100, discount: 10, date: DateTime(2026, 2, 1));
      final older = buy(1, price: 100, date: DateTime(2026, 1, 1));
      final change = detectPriceChange([newer, older], 2)!;
      expect(change.pct, closeTo(-10, 1e-9));
    });

    test('compra antiga lançada depois não gera alerta', () {
      final newer = buy(2, price: 120, date: DateTime(2026, 2, 1));
      final older = buy(1, price: 100, date: DateTime(2026, 1, 1));
      expect(detectPriceChange([newer, older], 1), isNull);
    });

    test('totalSavings soma a economia dos últimos meses', () {
      final now = DateTime(2026, 6, 15);
      final all = [
        buy(1, price: 100, qty: 2, discount: 10, date: DateTime(2026, 6, 1)),
        buy(2, price: 100, qty: 1, discount: 50, date: DateTime(2024, 1, 1)),
      ];
      expect(totalSavings(all, now: now), closeTo(20, 1e-9));
    });
  });

  group('AppSettings', () {
    test('vai e volta pelo mapa', () {
      const s = AppSettings(notifyOnDrop: true, minChangePct: 2.5, targetMarginPct: 35);
      final back = AppSettings.fromMap(s.toMap());
      expect(back.notifyOnDrop, isTrue);
      expect(back.minChangePct, 2.5);
      expect(back.targetMarginPct, 35);
      expect(back.notifyOnIncrease, isTrue);
    });
  });
}
