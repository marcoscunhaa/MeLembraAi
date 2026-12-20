import '../data/models.dart';
import 'image_signature.dart';
import 'supplier_match.dart';

/// Semelhança mínima para o app preencher sozinho o produto reconhecido pela foto.
/// Os limites são empíricos (a assinatura é de cor e formato): ajuste com fotos reais da loja.
const double kAutoMatchScore = 0.75;

/// Semelhança mínima para um produto aparecer como possível candidato.
const double kCandidateScore = 0.60;

/// Se o 1º e o 2º colocados ficam mais próximos que isso, o app não escolhe sozinho:
/// mostra os dois e deixa a decisão com o usuário.
const double kAmbiguityGap = 0.02;

/// Resultado do reconhecimento de uma foto.
class PhotoRecognition {
  /// Produto que o app preenche sozinho. Null quando a confiança é baixa ou há empate.
  final ProductMatch? auto;

  /// Produtos parecidos, do mais para o menos semelhante (inclui [auto] quando existe).
  final List<ProductMatch> candidates;

  const PhotoRecognition({this.auto, this.candidates = const []});

  bool get found => candidates.isNotEmpty;
}

/// Compara a assinatura da foto com os produtos cadastrados com foto.
PhotoRecognition recognizePhoto(
  List<double> signature,
  List<Product> products, {
  int limit = 4,
}) {
  final ranked = rankProducts(signature, products, limit: limit)
      .where((m) => m.score >= kCandidateScore)
      .toList();
  if (ranked.isEmpty) return const PhotoRecognition();

  final best = ranked.first;
  final ambiguous = ranked.length > 1 && best.score - ranked[1].score < kAmbiguityGap;
  final auto = (best.score >= kAutoMatchScore && !ambiguous) ? best : null;
  return PhotoRecognition(auto: auto, candidates: ranked);
}

/// Produto com o mesmo nome (ignora maiúsculas, acentos e espaços repetidos), ou null.
Product? findProductByName(Iterable<Product> products, String name) {
  final key = supplierKey(name);
  if (key.isEmpty) return null;
  for (final p in products) {
    if (supplierKey(p.name) == key) return p;
  }
  return null;
}

/// Produtos que combinam com o que está sendo digitado. Campo vazio não sugere nada.
List<Product> suggestProducts(Iterable<Product> products, String typed, {int limit = 4}) {
  final key = supplierKey(typed);
  if (key.isEmpty) return const [];
  final starts = <Product>[];
  final contains = <Product>[];
  for (final p in products) {
    final k = supplierKey(p.name);
    if (k.startsWith(key)) {
      starts.add(p);
    } else if (k.contains(key)) {
      contains.add(p);
    }
  }
  return [...starts, ...contains].take(limit).toList();
}

/// Valores que o app preenche sozinho quando o produto já é conhecido.
class QuickDefaults {
  final String? supplierName;
  final String? supplierContact;

  /// Preço de tabela da última compra (o desconto é recalculado pelas regras do fornecedor).
  final double? price;

  /// Forma de pagamento da última compra.
  final String? paymentMethod;
  const QuickDefaults({this.supplierName, this.supplierContact, this.price, this.paymentMethod});
}

/// Fornecedor e preço sugeridos para um produto já cadastrado: os da última compra
/// ([history] vem do mais recente para o mais antigo). Sem histórico, usa o fornecedor
/// cadastrado junto com o produto e deixa o preço em branco.
QuickDefaults quickDefaults(Product product, List<Purchase> history, List<Supplier> suppliers) {
  Supplier? byId(int? id) {
    if (id == null) return null;
    for (final s in suppliers) {
      if (s.id == id) return s;
    }
    return null;
  }

  if (history.isNotEmpty) {
    final last = history.first;
    final supplier = byId(last.supplierId);
    return QuickDefaults(
      supplierName: supplier?.name ?? last.supplierName,
      supplierContact: supplier?.contact,
      price: last.unitPrice,
      paymentMethod: last.paymentMethod,
    );
  }
  final registered = byId(product.supplierId);
  return QuickDefaults(
    supplierName: registered?.name ?? product.supplierName,
    supplierContact: registered?.contact ?? product.supplierContact,
  );
}
