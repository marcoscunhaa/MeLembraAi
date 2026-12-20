import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../logic/discounts.dart';
import '../logic/margin.dart';

/// Resumo ao vivo de uma compra: preço de tabela, desconto, custo real, total e margem,
/// com dicas de como pagar menos (faixa de quantidade e forma de pagamento).
class PurchaseBreakdown extends StatelessWidget {
  /// Preço de tabela por unidade (null enquanto não digitado).
  final double? listPrice;
  final double? quantity;

  /// Desconto efetivo em % (automático ou ajustado à mão).
  final double discountPct;
  final String? paymentMethod;

  /// Regras do fornecedor, para as dicas. Vazio = sem dicas.
  final List<DiscountRule> rules;
  final double? salePrice;
  final double targetMargin;

  /// Explica de onde vem o desconto automático ("5% no Pix + 10% por quantidade").
  final String? origin;

  const PurchaseBreakdown({
    super.key,
    required this.listPrice,
    required this.quantity,
    required this.discountPct,
    required this.paymentMethod,
    required this.rules,
    required this.salePrice,
    required this.targetMargin,
    this.origin,
  });

  @override
  Widget build(BuildContext context) {
    final price = listPrice;
    final qty = quantity;
    if (price == null || price <= 0) return const SizedBox.shrink();

    final cost = netPrice(price, discountPct);
    final q = (qty == null || qty <= 0) ? 1.0 : qty;
    final gross = price * q;
    final total = cost * q;
    final saved = gross - total;
    final margin = marginPct(salePrice, cost);

    final tips = <Widget>[];
    if (qty != null && qty > 0 && rules.isNotEmpty) {
      final current = applyRules(rules, quantity: qty, paymentMethod: paymentMethod);
      final next = nextVolumeTier(
        rules,
        qty,
        currentVolumePercent: current.volume?.percent ?? 0,
      );
      if (next != null) {
        final missing = (next.minQuantity ?? 0) - qty;
        final withNext = applyRules(rules, quantity: next.minQuantity ?? qty, paymentMethod: paymentMethod);
        final nextTotal = netPrice(price, withNext.percent) * (next.minQuantity ?? qty);
        tips.add(_tip(
          Icons.layers_outlined,
          'Faltam ${formatQuantity(missing)} un. para ${formatPlainPercent(next.percent)} de desconto '
          '(${formatQuantity(next.minQuantity ?? 0)} un. por ${money.format(nextTotal)}).',
        ));
      }
    }
    if (rules.isNotEmpty) {
      final better = betterPaymentOption(rules, paymentMethod);
      if (better != null) {
        final alt = applyRules(rules, quantity: q, paymentMethod: better.paymentMethod);
        final altSaving = total - netPrice(price, alt.percent) * q;
        if (altSaving > 0.004) {
          tips.add(_tip(
            Icons.payments_outlined,
            'Pagando no ${paymentLabel(better.paymentMethod)} você economiza mais ${money.format(altSaving)}.',
          ));
        }
      }
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [navy, Color(0xFF1B2C5E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'CUSTO REAL',
            style: TextStyle(
                color: Color(0xFF8E9BC4), fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.2),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(money.format(cost), style: numberStyle(30, color: Colors.white)),
              const SizedBox(width: 6),
              const Padding(
                padding: EdgeInsets.only(bottom: 5),
                child: Text('por unidade', style: TextStyle(color: Color(0xFFB8C2E0), fontSize: 13)),
              ),
            ],
          ),
          if (discountPct > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Tabela ${money.format(price)}  ·  −${formatPlainPercent(double.parse(discountPct.toStringAsFixed(2)))}'
              '${origin == null ? '' : '  ·  $origin'}',
              style: const TextStyle(color: gold, fontWeight: FontWeight.w700, fontSize: 13, height: 1.35),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _cell(
                  'Total da compra',
                  money.format(total),
                  sub: saved > 0.004 ? 'Você economiza ${money.format(saved)}' : null,
                ),
              ),
              if (margin != null)
                Expanded(
                  child: _cell(
                    'Margem na venda',
                    formatPlainPercent(margin),
                    sub: 'Vende por ${money.format(salePrice)}',
                    color: switch (marginLevel(margin, targetMargin)) {
                      MarginLevel.good => const Color(0xFF5BE3A8),
                      MarginLevel.warn => gold,
                      MarginLevel.bad => const Color(0xFFFF8A80),
                    },
                  ),
                ),
            ],
          ),
          if (tips.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final t in tips) t,
          ],
        ],
      ),
    );
  }

  Widget _cell(String label, String value, {String? sub, Color? color}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Color(0xFFB8C2E0), fontSize: 12.5)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: numberStyle(19, color: color ?? Colors.white)),
        ),
        if (sub != null)
          Text(sub, style: const TextStyle(color: Color(0xFF8E9BC4), fontSize: 11.5, height: 1.3)),
      ],
    );
  }

  Widget _tip(IconData icon, String text) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: gold),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.35)),
          ),
        ],
      ),
    );
  }
}

/// "5% no Pix + 10% por quantidade": de onde veio o desconto automático.
String? discountOrigin(DiscountResult r) {
  final parts = <String>[
    if (r.payment != null) '${formatPlainPercent(r.payment!.percent)} no ${paymentLabel(r.payment!.paymentMethod)}',
    if (r.volume != null)
      '${formatPlainPercent(r.volume!.percent)} a partir de ${formatQuantity(r.volume!.minQuantity ?? 0)} un.',
  ];
  return parts.isEmpty ? null : parts.join(' + ');
}
