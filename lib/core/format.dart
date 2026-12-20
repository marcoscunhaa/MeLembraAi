import 'package:intl/intl.dart';

// Estes objetos são criados na primeira vez que são usados, o que acontece
// depois de initializeDateFormatting('pt_BR') no main().
final NumberFormat money =
    NumberFormat.currency(locale: 'pt_BR', symbol: r'R$');
final DateFormat dateFmt = DateFormat('dd/MM/yyyy', 'pt_BR');

const List<String> monthShort = [
  'Jan', 'Fev', 'Mar', 'Abr', 'Mai', 'Jun',
  'Jul', 'Ago', 'Set', 'Out', 'Nov', 'Dez',
];

const List<String> monthLong = [
  'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
  'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
];

String shortMonthYear(int year, int month) =>
    '${monthShort[month - 1]}/${(year % 100).toString().padLeft(2, '0')}';

/// Converte texto digitado pelo usuário em número, aceitando "12,50", "12.50",
/// "1.234,56", "1,234.56" e "R$ 8,9". Devolve null se não houver número.
///
/// Um único ponto seguido de exatamente 3 dígitos ("1.250") é tratado como
/// separador de milhar; com 1 ou 2 dígitos ("12.5", "12.50") é decimal.
double? parseDecimal(String input) {
  var s = input.replaceAll(RegExp(r'[^\d.,]'), '');
  if (s.isEmpty) return null;

  final hasComma = s.contains(',');
  final hasDot = s.contains('.');

  if (hasComma && hasDot) {
    if (s.lastIndexOf(',') > s.lastIndexOf('.')) {
      s = s.replaceAll('.', '').replaceAll(',', '.');
    } else {
      s = s.replaceAll(',', '');
    }
  } else if (hasComma) {
    if (','.allMatches(s).length > 1) {
      s = s.replaceAll(',', '');
    } else {
      s = s.replaceAll(',', '.');
    }
  } else if (hasDot) {
    final parts = s.split('.');
    if (parts.length > 2) {
      s = parts.join();
    } else if (parts.last.length == 3 && parts.first != '0' && parts.first.isNotEmpty) {
      s = parts.join();
    }
  }
  return double.tryParse(s);
}

String formatQuantity(double q) {
  if (q == q.roundToDouble()) return q.toInt().toString();
  return q.toStringAsFixed(2).replaceAll('.', ',');
}

/// "+20,0%", "-5,3%" ou "0,0%" quando a variação é desprezível.
String formatPercent(double pct) {
  if (pct.abs() < 0.05) return '0,0%';
  final sign = pct > 0 ? '+' : '-';
  return '$sign${pct.abs().toStringAsFixed(1).replaceAll('.', ',')}%';
}

/// "37,2%" ou "5%" (sem sinal), usado em margens e descontos.
String formatPlainPercent(double v) {
  if (v == v.roundToDouble()) return '${v.toInt()}%';
  return '${v.toStringAsFixed(1).replaceAll('.', ',')}%';
}

/// Valor curto para eixos de gráfico.
String compactMoney(double v) {
  if (v.abs() >= 100) return v.toStringAsFixed(0);
  return v.toStringAsFixed(2).replaceAll('.', ',');
}
