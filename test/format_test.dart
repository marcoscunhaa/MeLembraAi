import 'package:flutter_test/flutter_test.dart';
import 'package:precocerto/core/format.dart';

void main() {
  group('parseDecimal', () {
    test('vírgula como separador decimal', () {
      expect(parseDecimal('12,50'), 12.5);
      expect(parseDecimal('8,9'), 8.9);
    });

    test('ponto como separador decimal não vira x100', () {
      expect(parseDecimal('12.50'), 12.5);
      expect(parseDecimal('12.5'), 12.5);
      expect(parseDecimal('0.125'), 0.125);
    });

    test('separador de milhar', () {
      expect(parseDecimal('1.234,56'), 1234.56);
      expect(parseDecimal('1,234.56'), 1234.56);
      expect(parseDecimal('1.250'), 1250);
      expect(parseDecimal('1.234.567'), 1234567);
    });

    test('ignora símbolo de moeda e espaços', () {
      expect(parseDecimal('R\$ 8,9'), 8.9);
      expect(parseDecimal('  15 '), 15);
    });

    test('entrada sem número devolve null', () {
      expect(parseDecimal(''), isNull);
      expect(parseDecimal('abc'), isNull);
    });
  });

  group('formatação', () {
    test('formatPercent', () {
      expect(formatPercent(20), '+20,0%');
      expect(formatPercent(-5), '-5,0%');
      expect(formatPercent(12.34), '+12,3%');
      expect(formatPercent(0.01), '0,0%');
    });

    test('formatQuantity', () {
      expect(formatQuantity(3), '3');
      expect(formatQuantity(2.5), '2,50');
    });

    test('shortMonthYear', () {
      expect(shortMonthYear(2026, 3), 'Mar/26');
    });
  });
}
