import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:precocerto/data/models.dart';
import 'package:precocerto/logic/image_signature.dart';

/// Foto sintética: fundo com "parede", "mesa" e um "notebook" escuro, e um produto de cor [color]
/// (retângulo girado em [angleDeg]) no centro. [variant] muda a bagunça do fundo.
Uint8List scene({
  required List<int> color,
  double angleDeg = 0,
  int variant = 0,
  int w = 200,
  int h = 150,
}) {
  final image = img.Image(width: w, height: h);
  final wall = variant == 0 ? [232, 222, 200] : [175, 180, 190];
  final desk = variant == 0 ? [120, 82, 52] : [205, 190, 160];
  final dark = variant == 0 ? [35, 38, 48] : [70, 70, 75];
  final angle = angleDeg * math.pi / 180;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var c = y > h * 0.68 ? desk : wall;
      final inNotebook = variant == 0 ? (x < w * 0.28 && y < h * 0.4) : (x > w * 0.72 && y < h * 0.35);
      if (inNotebook) c = dark;
      // Produto: retângulo 56x80 girado em torno do centro.
      final dx = x - w / 2;
      final dy = y - h / 2;
      final rx = dx * math.cos(angle) + dy * math.sin(angle);
      final ry = -dx * math.sin(angle) + dy * math.cos(angle);
      if (rx.abs() <= 28 && ry.abs() <= 40) {
        // Faixa clara no meio do produto (rótulo).
        c = (ry.abs() < 8 && rx.abs() < 18) ? [245, 245, 245] : color;
      }
      image.setPixelRgb(x, y, c[0], c[1], c[2]);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

List<double> fakeSignature(int seed) {
  final random = math.Random(seed);
  final values = List<double>.generate(kSignatureLength, (_) => random.nextDouble());
  var hueSum = 0.0;
  for (var i = 0; i < 12; i++) {
    hueSum += values[i];
  }
  for (var i = 0; i < 12; i++) {
    values[i] /= hueSum;
  }
  var valueSum = 0.0;
  for (var i = 34; i < 40; i++) {
    valueSum += values[i];
  }
  for (var i = 34; i < 40; i++) {
    values[i] /= valueSum;
  }
  var classSum = 0.0;
  for (var i = 12; i < 16; i++) {
    classSum += values[i];
  }
  for (var i = 12; i < 16; i++) {
    values[i] /= classSum;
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

  test('assinatura com tamanho inválido (inclusive a antiga, de 124 valores) devolve 0', () {
    expect(signatureSimilarity(const [1, 2, 3], fakeSignature(1)), 0);
    expect(signatureSimilarity(List.filled(124, 0.5), fakeSignature(1)), 0);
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

  group('recorte do produto', () {
    test('separa o produto do fundo (mesa, parede e notebook ficam de fora)', () {
      const w = 64;
      const h = 48;
      final r = List<double>.filled(w * h, 0.9);
      final g = List<double>.filled(w * h, 0.85);
      final b = List<double>.filled(w * h, 0.8);
      // Mesa marrom embaixo e notebook escuro no canto.
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final i = y * w + x;
          if (y > h * 0.7) {
            r[i] = 0.47;
            g[i] = 0.32;
            b[i] = 0.2;
          }
          if (x < 16 && y < 18) {
            r[i] = 0.14;
            g[i] = 0.15;
            b[i] = 0.19;
          }
        }
      }
      // Produto azul no centro: colunas 24..40, linhas 12..36.
      for (var y = 12; y < 36; y++) {
        for (var x = 24; x < 40; x++) {
          final i = y * w + x;
          r[i] = 0.1;
          g[i] = 0.25;
          b[i] = 0.8;
        }
      }
      final mask = segmentProduct(r, g, b, w, h);
      bool at(int x, int y) => mask[y * w + x];
      expect(at(32, 24), isTrue);
      expect(at(2, 2), isFalse); // notebook
      expect(at(32, 44), isFalse); // mesa
      expect(at(60, 5), isFalse); // parede
    });

    test('mesmo produto em fundos e ângulos diferentes continua parecido', () {
      final blue = [30, 70, 200];
      final a = analyzePhotoSync(scene(color: blue));
      final b = analyzePhotoSync(scene(color: blue, angleDeg: 40, variant: 1));
      expect(a.isValid, isTrue);
      expect(b.isValid, isTrue);
      expect(a.usedFallback, isFalse);
      expect(b.usedFallback, isFalse);
      expect(a.preview, isNotEmpty);
      expect(signatureSimilarity(a.signature, b.signature), greaterThan(0.8));
    });

    test('produto de outra cor fica bem menos parecido que o mesmo produto girado', () {
      final blue = analyzePhotoSync(scene(color: [30, 70, 200]));
      final blueRotated = analyzePhotoSync(scene(color: [30, 70, 200], angleDeg: 40, variant: 1));
      final red = analyzePhotoSync(scene(color: [210, 40, 40], variant: 1));
      final same = signatureSimilarity(blue.signature, blueRotated.signature);
      final other = signatureSimilarity(blue.signature, red.signature);
      expect(same - other, greaterThan(0.25));
      expect(other, lessThan(kSignatureCandidateCeiling));
    });

    test('bytes que não são imagem devolvem análise inválida', () {
      expect(analyzePhotoSync(Uint8List.fromList([1, 2, 3])).isValid, isFalse);
    });
  });
}

/// Abaixo disso um produto diferente não deve nem aparecer como candidato.
const double kSignatureCandidateCeiling = 0.7;
