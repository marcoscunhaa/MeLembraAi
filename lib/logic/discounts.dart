import 'dart:math' as math;

import '../core/format.dart';
import '../data/models.dart';

/// Formas de pagamento reconhecidas pelo app (chave gravada no banco -> nome na tela).
const Map<String, String> kPaymentLabels = {
  'pix': 'Pix',
  'dinheiro': 'Dinheiro',
  'debito': 'Débito',
  'credito': 'Crédito',
  'boleto': 'Boleto',
  'prazo': 'A prazo',
};

String paymentLabel(String? key) {
  if (key == null) return 'Não informado';
  return kPaymentLabels[key] ?? key;
}

/// "Pix · −5%" ou "A partir de 12 un. · −8%".
String ruleLabel(DiscountRule r) {
  final pct = '−${formatPlainPercent(r.percent)}';
  if (r.isVolume) return 'A partir de ${formatQuantity(r.minQuantity ?? 0)} un. · $pct';
  return '${paymentLabel(r.paymentMethod)} · $pct';
}

/// Preço depois de aplicar o desconto em %.
double netPrice(double listPrice, double discountPct) => listPrice * (1 - discountPct / 100);

/// Resultado da aplicação das regras de um fornecedor numa compra.
class DiscountResult {
  /// Desconto total em %, já combinando as regras (descontos em cascata).
  final double percent;

  /// Regra por quantidade que valeu (a de maior desconto entre as atingidas).
  final DiscountRule? volume;

  /// Regra por forma de pagamento que valeu.
  final DiscountRule? payment;

  const DiscountResult({this.percent = 0, this.volume, this.payment});

  bool get hasAny => percent > 0;
}

/// Aplica as regras do fornecedor: uma por quantidade (a melhor atingida) e uma por
/// pagamento. Quando valem as duas, os descontos são em cascata:
/// 5% e 10% resultam em 14,5% (e não 15%), como na vida real.
DiscountResult applyRules(
  Iterable<DiscountRule> rules, {
  required double quantity,
  String? paymentMethod,
}) {
  DiscountRule? volume;
  DiscountRule? payment;
  for (final r in rules) {
    if (r.isVolume) {
      final reached = quantity >= (r.minQuantity ?? 0);
      if (reached && (volume == null || r.percent > volume.percent)) volume = r;
    } else if (paymentMethod != null && r.paymentMethod == paymentMethod) {
      if (payment == null || r.percent > payment.percent) payment = r;
    }
  }
  final v = volume?.percent ?? 0;
  final p = payment?.percent ?? 0;
  final combined = (1 - (1 - v / 100) * (1 - p / 100)) * 100;
  return DiscountResult(percent: combined, volume: volume, payment: payment);
}

/// Próxima faixa por quantidade ainda não atingida e que dá mais desconto que o atual.
/// Serve para avisar "faltam 4 unidades para ganhar 8%".
DiscountRule? nextVolumeTier(
  Iterable<DiscountRule> rules,
  double quantity, {
  double currentVolumePercent = 0,
}) {
  DiscountRule? next;
  for (final r in rules) {
    if (!r.isVolume) continue;
    final min = r.minQuantity ?? 0;
    if (min <= quantity || r.percent <= currentVolumePercent) continue;
    if (next == null || min < (next.minQuantity ?? 0)) next = r;
  }
  return next;
}

/// Forma de pagamento que daria mais desconto do que a escolhida agora
/// ("pagando no pix você economiza..."). Null se a atual já é a melhor.
DiscountRule? betterPaymentOption(Iterable<DiscountRule> rules, String? current) {
  var currentPct = 0.0;
  for (final r in rules) {
    if (r.isVolume || current == null || r.paymentMethod != current) continue;
    currentPct = math.max(currentPct, r.percent);
  }
  DiscountRule? best;
  for (final r in rules) {
    if (r.isVolume || r.paymentMethod == current) continue;
    if (r.percent > currentPct && (best == null || r.percent > best.percent)) best = r;
  }
  return best;
}
