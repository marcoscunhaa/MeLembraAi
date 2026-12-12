import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../data/models.dart';

/// Assinatura visual simples de uma foto, calculada no aparelho (sem internet, sem modelo de IA):
///   - 48 valores: cor média (RGB) de uma grade 4x4;
///   - 12 valores: histograma de matiz (cores predominantes);
///   - 64 valores: luminância de uma grade 8x8 (formato geral do objeto).
const int kSignatureLength = 124;
const int _gridEnd = 48;
const int _hueEnd = 60;

/// Calcula a assinatura a partir dos bytes da imagem. Roda em um isolate via [computeSignature].
List<double> computeSignatureSync(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return const <double>[];
  final oriented = img.bakeOrientation(decoded);
  final small = img.copyResize(
    oriented,
    width: 64,
    height: 64,
    interpolation: img.Interpolation.average,
  );

  final grid = List<double>.filled(48, 0);
  final gridCount = List<int>.filled(16, 0);
  final lum = List<double>.filled(64, 0);
  final lumCount = List<int>.filled(64, 0);
  final hue = List<double>.filled(12, 0.001);

  for (var y = 0; y < 64; y++) {
    for (var x = 0; x < 64; x++) {
      final px = small.getPixel(x, y);
      final r = px.rNormalized.toDouble();
      final g = px.gNormalized.toDouble();
      final b = px.bNormalized.toDouble();

      final cell = (y ~/ 16) * 4 + (x ~/ 16);
      grid[cell * 3] += r;
      grid[cell * 3 + 1] += g;
      grid[cell * 3 + 2] += b;
      gridCount[cell]++;

      final lumIndex = (y ~/ 8) * 8 + (x ~/ 8);
      lum[lumIndex] += 0.299 * r + 0.587 * g + 0.114 * b;
      lumCount[lumIndex]++;

      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final delta = maxC - minC;
      if (delta > 1e-6) {
        double h;
        if (maxC == r) {
          h = ((g - b) / delta) % 6;
        } else if (maxC == g) {
          h = (b - r) / delta + 2;
        } else {
          h = (r - g) / delta + 4;
        }
        h *= 60;
        if (h < 0) h += 360;
        // peso = saturação * brilho = delta
        hue[(h / 30).floor() % 12] += delta;
      }
    }
  }

  final signature = <double>[];
  for (var c = 0; c < 16; c++) {
    for (var k = 0; k < 3; k++) {
      signature.add(gridCount[c] == 0 ? 0 : grid[c * 3 + k] / gridCount[c]);
    }
  }
  final hueSum = hue.fold<double>(0, (a, b) => a + b);
  for (final v in hue) {
    signature.add(v / hueSum);
  }
  for (var i = 0; i < 64; i++) {
    signature.add(lumCount[i] == 0 ? 0 : lum[i] / lumCount[i]);
  }
  return signature;
}

Future<List<double>> computeSignature(String path) async {
  final bytes = await File(path).readAsBytes();
  return compute(computeSignatureSync, bytes);
}

double _pearson(List<double> a, List<double> b, int start, int end) {
  final n = end - start;
  var meanA = 0.0;
  var meanB = 0.0;
  for (var i = start; i < end; i++) {
    meanA += a[i];
    meanB += b[i];
  }
  meanA /= n;
  meanB /= n;
  var cov = 0.0;
  var varA = 0.0;
  var varB = 0.0;
  for (var i = start; i < end; i++) {
    final da = a[i] - meanA;
    final db = b[i] - meanB;
    cov += da * db;
    varA += da * da;
    varB += db * db;
  }
  if (varA < 1e-12 || varB < 1e-12) return 0;
  return cov / math.sqrt(varA * varB);
}

double _intersection(List<double> a, List<double> b, int start, int end) {
  var sum = 0.0;
  for (var i = start; i < end; i++) {
    sum += math.min(a[i], b[i]);
  }
  return sum;
}

/// Similaridade entre 0 e 1 (1 = idêntica). Zero se alguma assinatura for inválida.
double signatureSimilarity(List<double> a, List<double> b) {
  if (a.length != kSignatureLength || b.length != kSignatureLength) return 0;
  final grid = (_pearson(a, b, 0, _gridEnd) + 1) / 2;
  final lum = (_pearson(a, b, _hueEnd, kSignatureLength) + 1) / 2;
  final hue = _intersection(a, b, _gridEnd, _hueEnd);
  return 0.35 * grid + 0.35 * lum + 0.30 * hue;
}

class ProductMatch {
  final Product product;
  final double score;
  const ProductMatch(this.product, this.score);

  /// Rótulo para mostrar ao usuário. Os limites são empíricos e podem ser ajustados.
  String get label {
    if (score >= 0.85) return 'Muito parecido';
    if (score >= 0.70) return 'Parecido';
    return 'Pouco parecido';
  }
}

/// Ordena os produtos que têm foto pela semelhança com [query].
List<ProductMatch> rankProducts(List<double> query, List<Product> products, {int limit = 5}) {
  if (query.length != kSignatureLength) return const <ProductMatch>[];
  final matches = <ProductMatch>[];
  for (final product in products) {
    final signature = product.photoSignature;
    if (signature == null) continue;
    matches.add(ProductMatch(product, signatureSimilarity(query, signature)));
  }
  matches.sort((a, b) => b.score.compareTo(a.score));
  return matches.take(limit).toList();
}
