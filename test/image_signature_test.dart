import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:precocerto/data/models.dart';
import 'package:precocerto/logic/image_signature.dart';

/// Assinatura sintética válida: o trecho do histograma de matiz (48..59) soma 1.
List<double> fakeSignature(int seed) {
  final random = math.Random(seed);
  final values = List<double>.generate(kSignatureLength, (_) => random.nextDouble());
  var hueSum = 0.0;
  for (var i = 48; i < 60; i++) {
    hueSum += values[i];
  }
  for (var i = 48; i < 60; i++) {
    values[i] /= hueSum;
  }
  return values;
}

void main() {
  test('assinaturas idênticas têm similaridade 1', () {
    final a = fakeSignature(1);
    expect(signatureSimilarity(a, a), closeTo(1.0, 1e-9));
  });

  test('assinaturas diferentes têm similaridade menor', () {
    expect(signatureSimilarity(fakeSignature(1), fakeSignature(2)), lessThan(0.95));
  });

  test('assinatura com tamanho inválido devolve 0', () {
    expect(signatureSimilarity(const [1, 2, 3], fakeSignature(1)), 0);
  });

  test('rankProducts ordena por semelhança e ignora produtos sem foto', () {
    final a = fakeSignature(1);
    final b = fakeSignature(2);
    final products = [
      Product(id: 1, name: 'Almofada', photoSignature: b),
      Product(id: 2, name: 'Cortina', photoSignature: a),
      const Product(id: 3, name: 'Sem foto'),
    ];
    final ranked = rankProducts(a, products);
    expect(ranked, hasLength(2));
    expect(ranked.first.product.id, 2);
    expect(ranked.first.score, closeTo(1.0, 1e-9));
  });

  test('rankProducts com consulta inválida devolve lista vazia', () {
    expect(rankProducts(const [], const [Product(id: 1, name: 'x')]), isEmpty);
  });
}
