import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:precocerto/data/models.dart';
import 'package:precocerto/logic/image_signature.dart';
import 'package:precocerto/logic/quick_match.dart';

/// Assinatura sintética no formato do app (40 valores: matiz, classes de cor, anéis, estatísticas,
/// histograma de brilho). [inverse] a torna o oposto de uma assinatura normal.
List<double> sig({bool inverse = false, List<double>? hue, double ringShift = 0, bool peakedValues = false}) {
  final classes = inverse ? <double>[0.1, 0.2, 0.2, 0.5] : <double>[0.5, 0.2, 0.2, 0.1];
  final rings = List.generate(12, (i) {
    final v = (math.sin(i * 0.9) + 1) / 2;
    return (inverse ? 1 - v : v) + ringShift;
  });
  final stats = inverse ? List<double>.filled(6, 0.9) : List<double>.filled(6, 0.4);
  final values = (peakedValues || inverse) ? <double>[1, 0, 0, 0, 0, 0] : List<double>.filled(6, 1 / 6);
  return [...(hue ?? List.filled(12, 1 / 12)), ...classes, ...rings, ...stats, ...values];
}

List<double> hueOf(Map<int, double> values) {
  final out = List<double>.filled(12, 0);
  values.forEach((i, v) => out[i] = v);
  return out;
}

Product product(int id, String name, {List<double>? signature}) =>
    Product(id: id, name: name, photoSignature: signature);

Purchase buy(int id, {required int supplier, required double price, required DateTime date, String? supplierName}) =>
    Purchase(
      id: id,
      productId: 1,
      supplierId: supplier,
      unitPrice: price,
      quantity: 1,
      purchasedAt: date,
      supplierName: supplierName ?? 'Fornecedor $supplier',
    );

void main() {
  test('a assinatura sintética tem o tamanho esperado pelo app', () {
    expect(sig().length, kSignatureLength);
  });

  group('recognizePhoto', () {
    test('foto igual à de um produto: preenche sozinho', () {
      final result = recognizePhoto(sig(), [product(1, 'Linha azul', signature: sig())]);
      expect(result.auto?.product.id, 1);
      expect(result.candidates.length, 1);
      expect(result.found, isTrue);
    });

    test('foto muito diferente: nenhum candidato', () {
      final far = sig(inverse: true, hue: hueOf({6: 1}));
      final result = recognizePhoto(sig(), [product(1, 'Botão', signature: far)]);
      expect(result.found, isFalse);
      expect(result.auto, isNull);
    });

    test('semelhança média: mostra como candidato, mas não preenche sozinho', () {
      // Cor com matiz diferente (0,55 x 0,6 = 0,33) + anéis 0,1 mais claros (0,10 x 0,7 = 0,07)
      // + brilho concentrado (0,15 x 1/6 = 0,025) + estatísticas (0,08) + formato (0,12) = 0,625.
      final query = sig(hue: hueOf({0: 1}));
      final similar = sig(hue: hueOf({6: 1}), ringShift: 0.1, peakedValues: true);
      final result = recognizePhoto(query, [product(1, 'Zíper', signature: similar)]);
      expect(result.candidates.single.score, closeTo(0.625, 0.001));
      expect(result.auto, isNull);
      expect(result.found, isTrue);
    });

    test('empate entre dois produtos: não escolhe sozinho, mostra os dois', () {
      final result = recognizePhoto(sig(), [
        product(1, 'Linha azul 10', signature: sig()),
        product(2, 'Linha azul 20', signature: sig()),
      ]);
      expect(result.auto, isNull);
      expect(result.candidates.map((m) => m.product.id).toSet(), {1, 2});
    });

    test('produto sem foto cadastrada é ignorado', () {
      final result = recognizePhoto(sig(), [product(1, 'Sem foto')]);
      expect(result.found, isFalse);
    });

    test('assinatura inválida não reconhece nada', () {
      final result = recognizePhoto(const <double>[], [product(1, 'X', signature: sig())]);
      expect(result.found, isFalse);
    });
  });

  group('nome do produto', () {
    final products = [
      product(1, 'Linha de Costura Azul'),
      product(2, 'Botão Azul'),
      product(3, 'Azulejo decorativo'),
    ];

    test('findProductByName ignora caixa, acento e espaços repetidos', () {
      expect(findProductByName(products, '  botao   AZUL ')?.id, 2);
    });

    test('findProductByName não confunde parecido com igual', () {
      expect(findProductByName(products, 'Botão'), isNull);
      expect(findProductByName(products, ''), isNull);
    });

    test('suggestProducts coloca quem começa igual antes de quem só contém', () {
      final result = suggestProducts(products, 'azul');
      expect(result.map((p) => p.id), [3, 1, 2]);
    });

    test('suggestProducts com campo vazio não sugere nada', () {
      expect(suggestProducts(products, '  '), isEmpty);
    });

    test('suggestProducts respeita o limite', () {
      expect(suggestProducts(products, 'azul', limit: 2).length, 2);
    });
  });

  group('quickDefaults', () {
    const suppliers = [
      Supplier(id: 1, name: 'Armarinho Central', contact: '(85) 99999-0000'),
      Supplier(id: 2, name: 'Tecidos & Cia'),
    ];

    test('com histórico, usa fornecedor e preço da última compra', () {
      final history = [
        buy(2, supplier: 2, price: 12.5, date: DateTime(2026, 3, 1)),
        buy(1, supplier: 1, price: 10, date: DateTime(2026, 2, 1)),
      ];
      final d = quickDefaults(product(1, 'X'), history, suppliers);
      expect(d.supplierName, 'Tecidos & Cia');
      expect(d.price, 12.5);
      expect(d.supplierContact, isNull);
    });

    test('traz o contato do fornecedor da última compra', () {
      final history = [buy(1, supplier: 1, price: 10, date: DateTime(2026, 2, 1))];
      final d = quickDefaults(product(1, 'X'), history, suppliers);
      expect(d.supplierName, 'Armarinho Central');
      expect(d.supplierContact, '(85) 99999-0000');
    });

    test('fornecedor apagado da lista cai no nome gravado na compra', () {
      final history = [buy(1, supplier: 99, price: 7, date: DateTime(2026, 2, 1), supplierName: 'Antigo')];
      final d = quickDefaults(product(1, 'X'), history, suppliers);
      expect(d.supplierName, 'Antigo');
      expect(d.price, 7);
    });

    test('sem histórico, usa o fornecedor cadastrado no produto e deixa o preço vazio', () {
      final p = Product(id: 1, name: 'X', supplierId: 1, supplierName: 'Armarinho Central');
      final d = quickDefaults(p, const [], suppliers);
      expect(d.supplierName, 'Armarinho Central');
      expect(d.supplierContact, '(85) 99999-0000');
      expect(d.price, isNull);
    });

    test('sem histórico e sem fornecedor: tudo vazio', () {
      final d = quickDefaults(product(1, 'X'), const [], suppliers);
      expect(d.supplierName, isNull);
      expect(d.price, isNull);
    });
  });
}
