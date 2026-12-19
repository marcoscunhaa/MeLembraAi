import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../data/models.dart';

/// Assinatura visual do PRODUTO (não da foto inteira), calculada no aparelho, sem internet.
///
/// Passos: (1) o app separa o objeto do fundo (mesa, parede, notebook...), (2) descreve só o
/// objeto com características que não mudam quando a câmera gira ou o produto muda de posição:
///   - 0..11   histograma de matiz (cores predominantes), ponderado pela intensidade da cor;
///   - 12..15  fração de pixels coloridos, escuros, cinzas e brancos;
///   - 16..27  cor média (RGB) de 4 anéis concêntricos a partir do centro do objeto;
///   - 28..30  saturação média, brilho médio e variação de brilho;
///   - 31..32  alongamento e compacidade do contorno;
///   - 33      densidade de bordas (textura/estampa);
///   - 34..39  histograma de brilho (6 faixas).
const int kSignatureLength = 40;
const int _hueStart = 0;
const int _hueEnd = 12;
const int _classEnd = 16;
const int _ringStart = 16;
const int _ringEnd = 28;
const int _valueHistStart = 34;

/// Tamanho (maior lado) da imagem de trabalho usada para recortar o produto.
const int _workSize = 96;

/// Resultado da análise de uma foto: assinatura do produto e uma prévia com o contorno.
class ProductAnalysis {
  final List<double> signature;

  /// PNG com o fundo escurecido e o contorno do produto destacado. Vazio se não deu para gerar.
  final Uint8List preview;

  /// True quando não foi possível separar o produto e o app usou o centro da foto.
  final bool usedFallback;

  ProductAnalysis({
    required this.signature,
    required this.preview,
    required this.usedFallback,
  });

  bool get isValid => signature.length == kSignatureLength;
}

class _Segmentation {
  final int w;
  final int h;
  final List<bool> mask;
  final bool usedFallback;
  const _Segmentation(this.w, this.h, this.mask, this.usedFallback);
}

/// Separa o objeto do fundo. [r], [g], [b] são canais 0..1 em ordem de linha, tamanho [w]x[h].
///
/// Ideia: as cores que dominam a BORDA da foto são o fundo; o que difere delas e fica perto do
/// centro é o produto. Depois escolhe-se a região conectada mais central e preenchem-se buracos.
@visibleForTesting
List<bool> segmentProduct(List<double> r, List<double> g, List<double> b, int w, int h) =>
    _segment(r, g, b, w, h).mask;

_Segmentation _segment(List<double> r, List<double> g, List<double> b, int w, int h) {
  final n = w * h;

  // 1) Cores de fundo: caixas de cor (4x4x4) que aparecem bastante na borda.
  final border = math.max(2, (math.min(w, h) * 0.08).round());
  final binCount = List<int>.filled(64, 0);
  final binR = List<double>.filled(64, 0);
  final binG = List<double>.filled(64, 0);
  final binB = List<double>.filled(64, 0);
  var borderTotal = 0;
  int binOf(int i) {
    final qr = math.min(3, (r[i] * 4).floor());
    final qg = math.min(3, (g[i] * 4).floor());
    final qb = math.min(3, (b[i] * 4).floor());
    return qr * 16 + qg * 4 + qb;
  }

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (x >= border && x < w - border && y >= border && y < h - border) continue;
      final i = y * w + x;
      final k = binOf(i);
      binCount[k]++;
      binR[k] += r[i];
      binG[k] += g[i];
      binB[k] += b[i];
      borderTotal++;
    }
  }
  final bgR = <double>[];
  final bgG = <double>[];
  final bgB = <double>[];
  for (var k = 0; k < 64; k++) {
    if (binCount[k] >= math.max(3, borderTotal * 0.04)) {
      bgR.add(binR[k] / binCount[k]);
      bgG.add(binG[k] / binCount[k]);
      bgB.add(binB[k] / binCount[k]);
    }
  }

  // 2) Saliência: distância à cor de fundo mais parecida, favorecendo o centro.
  final weight = List<double>.filled(n, 0);
  final saliency = List<double>.filled(n, 0);
  var maxSaliency = 0.0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      final dx = (x + 0.5) / w - 0.5;
      final dy = (y + 0.5) / h - 0.5;
      weight[i] = math.exp(-(dx * dx + dy * dy) / (2 * 0.3 * 0.3));
      var best = double.infinity;
      for (var k = 0; k < bgR.length; k++) {
        final dr = r[i] - bgR[k];
        final dg = g[i] - bgG[k];
        final db = b[i] - bgB[k];
        final d = dr * dr + dg * dg + db * db;
        if (d < best) best = d;
      }
      final s = (bgR.isEmpty ? 0.0 : math.sqrt(best)) * (0.4 + 0.6 * weight[i]);
      saliency[i] = s;
      if (s > maxSaliency) maxSaliency = s;
    }
  }

  _Segmentation fallback() {
    final mask = List<bool>.filled(n, false);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final dx = ((x + 0.5) / w - 0.5) / 0.32;
        final dy = ((y + 0.5) / h - 0.5) / 0.32;
        mask[y * w + x] = dx * dx + dy * dy <= 1;
      }
    }
    return _Segmentation(w, h, mask, true);
  }

  if (maxSaliency < 0.05) return fallback();

  // 3) Limiar de Otsu sobre a saliência.
  const bins = 64;
  final hist = List<int>.filled(bins, 0);
  for (var i = 0; i < n; i++) {
    final k = math.min(bins - 1, (saliency[i] / maxSaliency * bins).floor());
    hist[k]++;
  }
  var sumAll = 0.0;
  for (var k = 0; k < bins; k++) {
    sumAll += k * hist[k];
  }
  var sumBack = 0.0;
  var weightBack = 0;
  var bestVariance = -1.0;
  var threshold = bins ~/ 2;
  for (var k = 0; k < bins; k++) {
    weightBack += hist[k];
    if (weightBack == 0) continue;
    final weightFront = n - weightBack;
    if (weightFront == 0) break;
    sumBack += k * hist[k];
    final meanBack = sumBack / weightBack;
    final meanFront = (sumAll - sumBack) / weightFront;
    final variance = weightBack.toDouble() * weightFront * (meanBack - meanFront) * (meanBack - meanFront);
    if (variance > bestVariance) {
      bestVariance = variance;
      threshold = k;
    }
  }
  final limit = (threshold + 1) / bins * maxSaliency;
  final raw = List<bool>.generate(n, (i) => saliency[i] > limit);

  // 4) Região conectada com mais "peso central" (o produto fica no meio da foto).
  final label = List<int>.filled(n, -1);
  var bestLabel = -1;
  var bestScore = 0.0;
  var labels = 0;
  final stack = <int>[];
  for (var start = 0; start < n; start++) {
    if (!raw[start] || label[start] != -1) continue;
    var score = 0.0;
    stack
      ..clear()
      ..add(start);
    label[start] = labels;
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      score += weight[i];
      final x = i % w;
      final y = i ~/ w;
      if (x > 0 && raw[i - 1] && label[i - 1] == -1) {
        label[i - 1] = labels;
        stack.add(i - 1);
      }
      if (x < w - 1 && raw[i + 1] && label[i + 1] == -1) {
        label[i + 1] = labels;
        stack.add(i + 1);
      }
      if (y > 0 && raw[i - w] && label[i - w] == -1) {
        label[i - w] = labels;
        stack.add(i - w);
      }
      if (y < h - 1 && raw[i + w] && label[i + w] == -1) {
        label[i + w] = labels;
        stack.add(i + w);
      }
    }
    if (score > bestScore) {
      bestScore = score;
      bestLabel = labels;
    }
    labels++;
  }
  if (bestLabel == -1) return fallback();
  final mask = List<bool>.generate(n, (i) => label[i] == bestLabel);

  // 5) Preenche buracos: o que não é alcançável a partir da borda, saindo do fundo, é produto.
  final outside = List<bool>.filled(n, false);
  stack.clear();
  void seed(int i) {
    if (!mask[i] && !outside[i]) {
      outside[i] = true;
      stack.add(i);
    }
  }

  for (var x = 0; x < w; x++) {
    seed(x);
    seed((h - 1) * w + x);
  }
  for (var y = 0; y < h; y++) {
    seed(y * w);
    seed(y * w + w - 1);
  }
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    final x = i % w;
    final y = i ~/ w;
    if (x > 0) seed(i - 1);
    if (x < w - 1) seed(i + 1);
    if (y > 0) seed(i - w);
    if (y < h - 1) seed(i + w);
  }
  var area = 0;
  for (var i = 0; i < n; i++) {
    if (!outside[i]) {
      mask[i] = true;
    }
    if (mask[i]) area++;
  }

  // Recorte absurdo (quase nada ou a foto toda): usa o centro da foto.
  if (area < n * 0.04 || area > n * 0.9) return fallback();
  return _Segmentation(w, h, mask, false);
}

/// Descreve só os pixels do produto. Ver o formato em [kSignatureLength].
List<double> _describe(List<double> r, List<double> g, List<double> b, _Segmentation seg) {
  final w = seg.w;
  final h = seg.h;
  final mask = seg.mask;

  var area = 0;
  var cx = 0.0;
  var cy = 0.0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (!mask[y * w + x]) continue;
      area++;
      cx += x;
      cy += y;
    }
  }
  if (area == 0) return const <double>[];
  cx /= area;
  cy /= area;

  // Momentos para alongamento e raio máximo; perímetro para compacidade.
  var mxx = 0.0;
  var myy = 0.0;
  var mxy = 0.0;
  var maxRadius = 1.0;
  var perimeter = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      if (!mask[i]) continue;
      final dx = x - cx;
      final dy = y - cy;
      mxx += dx * dx;
      myy += dy * dy;
      mxy += dx * dy;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d > maxRadius) maxRadius = d;
      final onEdge = x == 0 ||
          y == 0 ||
          x == w - 1 ||
          y == h - 1 ||
          !mask[i - 1] ||
          !mask[i + 1] ||
          !mask[i - w] ||
          !mask[i + w];
      if (onEdge) perimeter++;
    }
  }
  mxx /= area;
  myy /= area;
  mxy /= area;
  final trace = mxx + myy;
  final det = mxx * myy - mxy * mxy;
  final disc = math.sqrt(math.max(0.0, trace * trace / 4 - det));
  final major = trace / 2 + disc;
  final minor = math.max(0.0, trace / 2 - disc);
  final elongation = major <= 1e-9 ? 1.0 : math.sqrt(minor / major);
  final compactness = perimeter == 0 ? 0.0 : math.min(1.0, 4 * math.pi * area / (perimeter * perimeter * 1.6));

  final hue = List<double>.filled(12, 0);
  final cls = List<double>.filled(4, 0);
  final ringSum = List<double>.filled(12, 0);
  final ringCount = List<int>.filled(4, 0);
  final valueHist = List<double>.filled(6, 0);
  var sumS = 0.0;
  var sumV = 0.0;
  var sumV2 = 0.0;
  var edgeSum = 0.0;
  var edgeCount = 0;

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      if (!mask[i]) continue;
      final pr = r[i];
      final pg = g[i];
      final pb = b[i];
      final maxC = math.max(pr, math.max(pg, pb));
      final minC = math.min(pr, math.min(pg, pb));
      final delta = maxC - minC;
      final v = maxC;
      final s = maxC <= 1e-6 ? 0.0 : delta / maxC;
      sumS += s;
      sumV += v;
      sumV2 += v * v;
      valueHist[math.min(5, (v * 6).floor())] += 1;

      if (s > 0.25 && v > 0.2) {
        double hh;
        if (maxC == pr) {
          hh = ((pg - pb) / delta) % 6;
        } else if (maxC == pg) {
          hh = (pb - pr) / delta + 2;
        } else {
          hh = (pr - pg) / delta + 4;
        }
        hh *= 60;
        if (hh < 0) hh += 360;
        hue[(hh / 30).floor() % 12] += delta;
        cls[0] += 1;
      } else if (v < 0.35) {
        cls[1] += 1;
      } else if (v > 0.7) {
        cls[3] += 1;
      } else {
        cls[2] += 1;
      }

      final dist = math.sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy));
      final ring = math.min(3, (dist / maxRadius * 4).floor());
      ringSum[ring * 3] += pr;
      ringSum[ring * 3 + 1] += pg;
      ringSum[ring * 3 + 2] += pb;
      ringCount[ring]++;

      // Borda interna: diferença de brilho para o vizinho da direita e de baixo (só dentro do produto).
      final lum = 0.299 * pr + 0.587 * pg + 0.114 * pb;
      if (x < w - 1 && mask[i + 1]) {
        final j = i + 1;
        edgeSum += (lum - (0.299 * r[j] + 0.587 * g[j] + 0.114 * b[j])).abs();
        edgeCount++;
      }
      if (y < h - 1 && mask[i + w]) {
        final j = i + w;
        edgeSum += (lum - (0.299 * r[j] + 0.587 * g[j] + 0.114 * b[j])).abs();
        edgeCount++;
      }
    }
  }

  final meanV = sumV / area;
  final stdV = math.sqrt(math.max(0.0, sumV2 / area - meanV * meanV));

  var totalR = 0.0;
  var totalG = 0.0;
  var totalB = 0.0;
  for (var k = 0; k < 4; k++) {
    totalR += ringSum[k * 3];
    totalG += ringSum[k * 3 + 1];
    totalB += ringSum[k * 3 + 2];
  }

  final out = <double>[];
  final hueSum = hue.fold<double>(0, (a, v) => a + v);
  for (final v in hue) {
    out.add(hueSum <= 1e-9 ? 0.0 : v / hueSum);
  }
  for (final v in cls) {
    out.add(v / area);
  }
  for (var k = 0; k < 4; k++) {
    if (ringCount[k] == 0) {
      out
        ..add(totalR / area)
        ..add(totalG / area)
        ..add(totalB / area);
    } else {
      out
        ..add(ringSum[k * 3] / ringCount[k])
        ..add(ringSum[k * 3 + 1] / ringCount[k])
        ..add(ringSum[k * 3 + 2] / ringCount[k]);
    }
  }
  out
    ..add(sumS / area)
    ..add(meanV)
    ..add(stdV)
    ..add(elongation)
    ..add(compactness)
    ..add(edgeCount == 0 ? 0.0 : math.min(1.0, edgeSum / edgeCount * 4));
  for (final v in valueHist) {
    out.add(v / area);
  }
  return out;
}

/// PNG de prévia: fundo escurecido e contorno do produto em rosa.
Uint8List _renderPreview(img.Image source, _Segmentation seg) {
  const maxSide = 420;
  final scale = maxSide / math.max(source.width, source.height);
  final pw = math.max(1, (source.width * scale).round());
  final ph = math.max(1, (source.height * scale).round());
  final big = img.copyResize(source, width: pw, height: ph, interpolation: img.Interpolation.average);

  bool inside(int x, int y) {
    final mx = math.min(seg.w - 1, math.max(0, (x * seg.w / pw).floor()));
    final my = math.min(seg.h - 1, math.max(0, (y * seg.h / ph).floor()));
    return seg.mask[my * seg.w + mx];
  }

  const step = 3;
  for (var y = 0; y < ph; y++) {
    for (var x = 0; x < pw; x++) {
      final here = inside(x, y);
      final edge = here != inside(math.max(0, x - step), y) ||
          here != inside(math.min(pw - 1, x + step), y) ||
          here != inside(x, math.max(0, y - step)) ||
          here != inside(x, math.min(ph - 1, y + step));
      final px = big.getPixel(x, y);
      if (edge && here) {
        big.setPixelRgb(x, y, 255, 46, 147);
      } else if (!here) {
        big.setPixelRgb(
          x,
          y,
          (px.r.toInt() * 0.35).round(),
          (px.g.toInt() * 0.35).round(),
          (px.b.toInt() * 0.35).round(),
        );
      }
    }
  }
  return Uint8List.fromList(img.encodePng(big));
}

/// Analisa a foto: recorta o produto, calcula a assinatura e gera a prévia. Roda em isolate.
ProductAnalysis analyzePhotoSync(Uint8List bytes) {
  final empty = ProductAnalysis(signature: const <double>[], preview: _noBytes, usedFallback: true);
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return empty;
  final oriented = img.bakeOrientation(decoded);
  final scale = _workSize / math.max(oriented.width, oriented.height);
  final w = math.max(8, (oriented.width * scale).round());
  final h = math.max(8, (oriented.height * scale).round());
  final small = img.copyResize(oriented, width: w, height: h, interpolation: img.Interpolation.average);

  final r = List<double>.filled(w * h, 0);
  final g = List<double>.filled(w * h, 0);
  final b = List<double>.filled(w * h, 0);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final px = small.getPixel(x, y);
      final i = y * w + x;
      r[i] = px.rNormalized.toDouble();
      g[i] = px.gNormalized.toDouble();
      b[i] = px.bNormalized.toDouble();
    }
  }

  final seg = _segment(r, g, b, w, h);
  final signature = _describe(r, g, b, seg);
  if (signature.length != kSignatureLength) return empty;
  Uint8List preview;
  try {
    preview = _renderPreview(oriented, seg);
  } catch (_) {
    preview = _noBytes;
  }
  return ProductAnalysis(signature: signature, preview: preview, usedFallback: seg.usedFallback);
}

final Uint8List _noBytes = Uint8List(0);

/// Calcula só a assinatura (usado ao salvar produto e ao reindexar fotos antigas).
List<double> computeSignatureSync(Uint8List bytes) => analyzePhotoSync(bytes).signature;

Future<ProductAnalysis> analyzePhoto(String path) async {
  final bytes = await File(path).readAsBytes();
  return compute(analyzePhotoSync, bytes);
}

Future<List<double>> computeSignature(String path) async => (await analyzePhoto(path)).signature;

double _intersection(List<double> a, List<double> b, int start, int end) {
  var sum = 0.0;
  for (var i = start; i < end; i++) {
    sum += math.min(a[i], b[i]);
  }
  return sum;
}

/// Suaviza o histograma circular de matiz: matizes vizinhos (azul e azul-claro) contam como parecidos.
List<double> _smoothHue(List<double> s) {
  final out = List<double>.filled(12, 0);
  for (var i = 0; i < 12; i++) {
    out[i] = 0.5 * s[_hueStart + i] +
        0.25 * s[_hueStart + (i + 11) % 12] +
        0.25 * s[_hueStart + (i + 1) % 12];
  }
  return out;
}

double _clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

/// Similaridade entre 0 e 1 (1 = idêntica). Zero se alguma assinatura for inválida
/// (inclusive assinaturas antigas, de outro formato, que são recalculadas ao abrir o app).
double signatureSimilarity(List<double> a, List<double> b) {
  if (a.length != kSignatureLength || b.length != kSignatureLength) return 0;

  final hueA = _smoothHue(a);
  final hueB = _smoothHue(b);
  var hueSim = 0.0;
  for (var i = 0; i < 12; i++) {
    hueSim += math.min(hueA[i], hueB[i]);
  }
  final classSim = _intersection(a, b, _hueEnd, _classEnd);
  final colored = math.min(a[_hueEnd], b[_hueEnd]);
  final colorSim = colored * (0.8 * hueSim + 0.2 * classSim) + (1 - colored) * classSim;

  var ringDiff = 0.0;
  for (var i = _ringStart; i < _ringEnd; i++) {
    ringDiff += (a[i] - b[i]).abs();
  }
  final ringSim = 1 - _clamp01(ringDiff / (_ringEnd - _ringStart) * 3);

  final valueSim = _intersection(a, b, _valueHistStart, kSignatureLength);

  final statDiff = ((a[28] - b[28]).abs() + (a[29] - b[29]).abs() + (a[30] - b[30]).abs() + (a[33] - b[33]).abs()) / 4;
  final statSim = 1 - _clamp01(statDiff * 3);

  // Só o alongamento entra: o perímetro em pixels varia com a rotação e não é confiável.
  final shapeSim = 1 - _clamp01((a[31] - b[31]).abs() * 1.5);

  // A cor domina: é o que mais resiste a girar a câmera. Anéis (disposição das cores) pesam pouco.
  return 0.55 * colorSim + 0.10 * ringSim + 0.15 * valueSim + 0.08 * statSim + 0.12 * shapeSim;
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
