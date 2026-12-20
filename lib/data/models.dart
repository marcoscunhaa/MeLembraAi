import 'dart:convert';

/// Erro com mensagem já pronta para mostrar ao usuário.
class AppException implements Exception {
  final String message;
  const AppException(this.message);

  @override
  String toString() => message;
}

/// Ids gravados por um lançamento rápido de compra.
class QuickPurchaseResult {
  final int productId;
  final int purchaseId;
  const QuickPurchaseResult({required this.productId, required this.purchaseId});
}

String? _clean(Object? v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

/// Desconto por quantidade ("a partir de N unidades").
const String kDiscountVolume = 'volume';

/// Desconto por forma de pagamento (pix, dinheiro...).
const String kDiscountPayment = 'payment';

/// Regra de desconto de um fornecedor. Vale para as compras feitas com ele.
class DiscountRule {
  /// Null enquanto a regra ainda não foi gravada (rascunho no formulário).
  final int? id;
  final int supplierId;
  final String kind;

  /// Só nas regras por pagamento (chave de [kPaymentLabels]).
  final String? paymentMethod;

  /// Só nas regras por quantidade: a partir de quantas unidades vale.
  final double? minQuantity;
  final double percent;

  const DiscountRule({
    this.id,
    this.supplierId = 0,
    required this.kind,
    this.paymentMethod,
    this.minQuantity,
    required this.percent,
  });

  factory DiscountRule.volume({required double minQuantity, required double percent}) =>
      DiscountRule(kind: kDiscountVolume, minQuantity: minQuantity, percent: percent);

  factory DiscountRule.payment({required String method, required double percent}) =>
      DiscountRule(kind: kDiscountPayment, paymentMethod: method, percent: percent);

  bool get isVolume => kind == kDiscountVolume;

  factory DiscountRule.fromMap(Map<String, Object?> m) => DiscountRule(
        id: (m['id'] as num?)?.toInt(),
        supplierId: (m['supplier_id'] as num?)?.toInt() ?? 0,
        kind: m['kind'] as String,
        paymentMethod: _clean(m['payment_method']),
        minQuantity: (m['min_quantity'] as num?)?.toDouble(),
        percent: (m['percent'] as num).toDouble(),
      );

  Map<String, Object?> toMap(int supplierId) => {
        'supplier_id': supplierId,
        'kind': kind,
        'payment_method': paymentMethod,
        'min_quantity': minQuantity,
        'percent': percent,
      };
}

class Supplier {
  final int id;
  final String name;
  final String? contact;
  final String? phone;
  final String? email;
  final String? notes;
  final int purchaseCount;

  /// Quantos produtos têm este fornecedor cadastrado como o seu fornecedor.
  final int productCount;

  /// Descontos combinados com este fornecedor.
  final List<DiscountRule> discounts;

  const Supplier({
    required this.id,
    required this.name,
    this.contact,
    this.phone,
    this.email,
    this.notes,
    this.purchaseCount = 0,
    this.productCount = 0,
    this.discounts = const [],
  });

  factory Supplier.fromMap(Map<String, Object?> m, {List<DiscountRule> discounts = const []}) =>
      Supplier(
        id: m['id'] as int,
        name: m['name'] as String,
        contact: _clean(m['contact']),
        phone: _clean(m['phone']),
        email: _clean(m['email']),
        notes: _clean(m['notes']),
        purchaseCount: (m['purchase_count'] as num?)?.toInt() ?? 0,
        productCount: (m['product_count'] as num?)?.toInt() ?? 0,
        discounts: discounts,
      );
}

class Product {
  final int id;
  final String name;
  final String? category;
  final String? barcode;
  final String? description;

  /// Nome do arquivo dentro da pasta de fotos do app (não é um caminho completo).
  final String? photoFile;

  /// Assinatura visual da foto, usada na busca por imagem.
  final List<double>? photoSignature;
  final int purchaseCount;

  /// Custo real da última compra (já com o desconto aplicado).
  final double? lastPrice;

  /// Preço pelo qual o lojista vende o produto (base da margem).
  final double? salePrice;

  /// Fornecedor cadastrado junto com o produto (pode ser null em produtos antigos).
  final int? supplierId;
  final String? supplierName;
  final String? supplierContact;

  const Product({
    required this.id,
    required this.name,
    this.category,
    this.barcode,
    this.description,
    this.photoFile,
    this.photoSignature,
    this.purchaseCount = 0,
    this.lastPrice,
    this.salePrice,
    this.supplierId,
    this.supplierName,
    this.supplierContact,
  });

  factory Product.fromMap(Map<String, Object?> m) => Product(
        id: m['id'] as int,
        name: m['name'] as String,
        category: _clean(m['category']),
        barcode: _clean(m['barcode']),
        description: _clean(m['description']),
        photoFile: _clean(m['photo_path']),
        photoSignature: decodeSignature(m['photo_signature']),
        purchaseCount: (m['purchase_count'] as num?)?.toInt() ?? 0,
        lastPrice: (m['last_price'] as num?)?.toDouble(),
        salePrice: (m['sale_price'] as num?)?.toDouble(),
        supplierId: (m['supplier_id'] as num?)?.toInt(),
        supplierName: _clean(m['supplier_name']),
        supplierContact: _clean(m['supplier_contact']),
      );
}

class Purchase {
  final int id;
  final int productId;
  final int supplierId;

  /// Preço unitário de tabela, antes do desconto.
  final double unitPrice;
  final double quantity;
  final DateTime purchasedAt;
  final String? notes;
  final String? productName;
  final String? supplierName;

  /// Desconto total aplicado nesta compra, em % (já combina quantidade e pagamento).
  final double discountPct;

  /// Chave de [kPaymentLabels] (pix, dinheiro...). Null = não informado.
  final String? paymentMethod;

  const Purchase({
    required this.id,
    required this.productId,
    required this.supplierId,
    required this.unitPrice,
    required this.quantity,
    required this.purchasedAt,
    this.notes,
    this.productName,
    this.supplierName,
    this.discountPct = 0,
    this.paymentMethod,
  });

  /// Custo real por unidade: preço de tabela menos o desconto.
  double get netUnitPrice => unitPrice * (1 - discountPct / 100);

  /// Quanto realmente foi pago na compra.
  double get total => netUnitPrice * quantity;

  /// Quanto teria sido pago sem nenhum desconto.
  double get grossTotal => unitPrice * quantity;

  /// Quanto o desconto economizou.
  double get savings => grossTotal - total;

  factory Purchase.fromMap(Map<String, Object?> m) => Purchase(
        id: m['id'] as int,
        productId: m['product_id'] as int,
        supplierId: m['supplier_id'] as int,
        unitPrice: (m['unit_price'] as num).toDouble(),
        quantity: (m['quantity'] as num).toDouble(),
        purchasedAt: DateTime.parse(m['purchased_at'] as String),
        notes: _clean(m['notes']),
        productName: m['product_name'] as String?,
        supplierName: m['supplier_name'] as String?,
        discountPct: (m['discount_pct'] as num?)?.toDouble() ?? 0,
        paymentMethod: _clean(m['payment_method']),
      );
}

List<double>? decodeSignature(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  try {
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => (e as num).toDouble()).toList();
  } catch (_) {
    return null;
  }
}

String encodeSignature(List<double> signature) =>
    jsonEncode(signature.map((v) => double.parse(v.toStringAsFixed(4))).toList());
