import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../logic/analytics.dart';
import '../logic/discounts.dart';
import '../logic/image_signature.dart';
import '../logic/photo_capture.dart';
import '../logic/quick_match.dart';
import '../logic/supplier_match.dart';
import 'common.dart';
import 'form_style.dart';
import 'purchase_breakdown.dart';
import 'product_detail_page.dart';
import 'scan_page.dart';

/// Como o usuário quer identificar o produto no lançamento rápido.
enum QuickMode { camera, gallery, barcode, manual }

/// Resultado de um lançamento rápido, usado para avisar o usuário depois de salvar.
class QuickAddOutcome {
  final int productId;
  final String productName;
  final bool newProduct;
  const QuickAddOutcome({
    required this.productId,
    required this.productName,
    required this.newProduct,
  });
}

/// Ponto de entrada do botão flutuante: o usuário escolhe foto ou código de barras,
/// o app identifica o produto e abre a folha de lançamento já preenchida.
Future<void> startQuickAdd(BuildContext context) async {
  final mode = await showModalBottomSheet<QuickMode>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => const _ChooserSheet(),
  );
  if (mode == null || !context.mounted) return;

  String? photo;
  String? barcode;
  switch (mode) {
    case QuickMode.camera:
    case QuickMode.gallery:
      try {
        photo = await PhotoCapture.pick(
          mode == QuickMode.camera ? ImageSource.camera : ImageSource.gallery,
          flow: PhotoFlow.quick,
          maxWidth: 1024,
        );
      } on PhotoException catch (e) {
        if (context.mounted) showSnack(context, e.message);
        return;
      }
      if (photo == null) return;
    case QuickMode.barcode:
      barcode = await Navigator.push<String>(
        context,
        MaterialPageRoute(builder: (_) => const ScanPage()),
      );
      if (barcode == null) return;
    case QuickMode.manual:
      break;
  }
  if (!context.mounted) return;
  await openQuickPurchase(context, photoPath: photo, barcode: barcode);
}

/// Abre a folha de lançamento e, ao salvar, avisa com um atalho para o histórico do produto.
/// Devolve o resultado para quem quiser reagir (ou null se o usuário fechou sem salvar).
Future<QuickAddOutcome?> openQuickPurchase(
  BuildContext context, {
  String? photoPath,
  String? barcode,
}) async {
  final outcome = await showModalBottomSheet<QuickAddOutcome>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _QuickPurchaseSheet(photoPath: photoPath, barcode: barcode),
  );
  if (outcome == null || !context.mounted) return outcome;

  final navigator = Navigator.of(context);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          outcome.newProduct
              ? 'Produto novo e compra lançados: ${outcome.productName}'
              : 'Compra lançada em ${outcome.productName}',
        ),
        action: SnackBarAction(
          label: 'Ver histórico',
          onPressed: () => navigator.push(
            MaterialPageRoute(builder: (_) => ProductDetailPage(productId: outcome.productId)),
          ),
        ),
      ),
    );
  return outcome;
}

// -----------------------------------------------------------------------------
// Escolha: foto ou código de barras
// -----------------------------------------------------------------------------

class _ChooserSheet extends StatelessWidget {
  const _ChooserSheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Lançar compra',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: navy),
            ),
            const SizedBox(height: 4),
            Text(
              'Como você quer identificar o produto?',
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 18),
            _ChoiceTile(
              icon: Icons.photo_camera_outlined,
              title: 'Fotografar o produto',
              subtitle: 'O app reconhece se você já comprou antes',
              highlight: true,
              onTap: () => Navigator.pop(context, QuickMode.camera),
            ),
            const SizedBox(height: 10),
            _ChoiceTile(
              icon: Icons.qr_code_scanner,
              title: 'Ler código de barras',
              subtitle: 'O jeito mais preciso de achar o produto',
              onTap: () => Navigator.pop(context, QuickMode.barcode),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _SmallChoice(
                    icon: Icons.photo_library_outlined,
                    label: 'Foto da galeria',
                    onTap: () => Navigator.pop(context, QuickMode.gallery),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SmallChoice(
                    icon: Icons.edit_outlined,
                    label: 'Digitar',
                    onTap: () => Navigator.pop(context, QuickMode.manual),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool highlight;
  final VoidCallback onTap;

  const _ChoiceTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = highlight ? Colors.white : navy;
    final sub = highlight ? const Color(0xFFB8C2E0) : muted;
    return Material(
      color: highlight ? navy : bg,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: highlight ? Colors.white.withValues(alpha: 0.12) : blue.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: highlight ? gold : blue),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: fg)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 13, color: sub)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: fg),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallChoice extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _SmallChoice({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 54,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: blue),
              const SizedBox(width: 8),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w700, color: navy)),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Folha de lançamento
// -----------------------------------------------------------------------------

class _QuickPurchaseSheet extends StatefulWidget {
  final String? photoPath;
  final String? barcode;
  const _QuickPurchaseSheet({this.photoPath, this.barcode});

  @override
  State<_QuickPurchaseSheet> createState() => _QuickPurchaseSheetState();
}

class _QuickPurchaseSheetState extends State<_QuickPurchaseSheet> {
  final _name = TextEditingController();
  final _category = TextEditingController();
  final _supplierName = TextEditingController();
  final _supplierContact = TextEditingController();
  final _price = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _notes = TextEditingController();
  final _salePrice = TextEditingController();
  final _discount = TextEditingController();
  String? _payment;

  List<Product> _products = const [];
  List<Supplier> _suppliers = const [];
  List<ProductMatch> _candidates = const [];
  List<Purchase> _history = const [];
  Product? _product; // produto já cadastrado (reconhecido ou escolhido)
  int? _rejectedId; // produto que o app sugeriu e o usuário disse que não era
  List<double>? _signature;
  Uint8List? _preview;
  bool _usedFallback = false;
  bool _recognizing = false;
  bool _autoMatched = false;
  bool _barcodeFound = false;
  bool _showMore = false;
  bool _saving = false;
  DateTime _date = DateTime.now();

  String? _nameError;
  String? _supplierError;
  String? _priceError;
  String? _qtyError;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    for (final c in [_name, _supplierName, _price, _quantity, _salePrice, _discount]) {
      c.addListener(_onChanged);
    }
    _init();
  }

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    _supplierName.dispose();
    _supplierContact.dispose();
    _price.dispose();
    _quantity.dispose();
    _notes.dispose();
    _salePrice.dispose();
    _discount.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {
      if (_nameError != null && _name.text.trim().isNotEmpty) _nameError = null;
      if (_supplierError != null && _supplierName.text.trim().isNotEmpty) _supplierError = null;
      if (_priceError != null && (parseDecimal(_price.text) ?? 0) > 0) _priceError = null;
      if (_qtyError != null && (parseDecimal(_quantity.text) ?? 0) > 0) _qtyError = null;
    });
  }

  /// Regras de desconto do fornecedor digitado (vazio se ele ainda não existe).
  List<DiscountRule> get _rules {
    final typed = _supplierName.text.trim();
    if (typed.isEmpty) return const [];
    return findSupplierByName(_suppliers, typed)?.discounts ?? const [];
  }

  DiscountResult? get _auto {
    final qty = parseDecimal(_quantity.text);
    if (qty == null || qty <= 0 || _rules.isEmpty) return null;
    return applyRules(_rules, quantity: qty, paymentMethod: _payment);
  }

  /// Desconto digitado à mão (se houver) ou o automático das regras do fornecedor.
  double get _effectiveDiscount {
    if (_discount.text.trim().isNotEmpty) {
      return (parseDecimal(_discount.text) ?? 0).clamp(0, 99.99).toDouble();
    }
    return _auto?.percent ?? 0;
  }

  String _fmtPrice(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

  Future<void> _init() async {
    final db = AppDb.instance;
    final products = await db.products();
    final suppliers = await db.suppliers();
    if (!mounted) return;
    setState(() {
      _products = products;
      _suppliers = suppliers;
      _recognizing = widget.photoPath != null;
    });

    final code = widget.barcode;
    if (code != null) {
      final found = await db.productByBarcode(code);
      if (!mounted) return;
      if (found != null) {
        _barcodeFound = true;
        await _select(found);
      }
    }

    final path = widget.photoPath;
    if (path != null) {
      try {
        final analysis = await analyzePhoto(path);
        if (!mounted) return;
        if (analysis.isValid) {
          final signature = analysis.signature;
          _signature = signature;
          final result = recognizePhoto(signature, products);
          setState(() {
            _candidates = result.candidates;
            _preview = analysis.preview.isEmpty ? null : analysis.preview;
            _usedFallback = analysis.usedFallback;
          });
          // Só preenche sozinho se o usuário ainda não escolheu nem começou a digitar.
          final auto = result.auto;
          if (auto != null && _product == null && _name.text.trim().isEmpty) {
            _autoMatched = true;
            await _select(auto.product);
          }
        }
      } catch (_) {
        // Sem reconhecimento: segue como produto novo.
      }
      if (mounted) setState(() => _recognizing = false);
    }
  }

  Future<void> _select(Product product) async {
    final history = await AppDb.instance.purchasesForProduct(product.id);
    if (!mounted) return;
    final defaults = quickDefaults(product, history, _suppliers);
    // Os campos de texto são preenchidos fora do setState: cada um avisa a tela sozinho.
    _name.text = product.name;
    _supplierName.text = defaults.supplierName ?? '';
    _supplierContact.text = defaults.supplierContact ?? '';
    _price.text = defaults.price == null ? '' : _fmtPrice(defaults.price!);
    _salePrice.text = product.salePrice == null ? '' : _fmtPrice(product.salePrice!);
    _discount.clear();
    setState(() {
      _payment = defaults.paymentMethod ?? _payment;
      _product = product;
      _history = history;
      _rejectedId = null;
      _nameError = null;
    });
  }

  void _clearProduct() {
    final old = _product;
    if (old != null && _name.text == old.name) _name.clear();
    _supplierName.clear();
    _supplierContact.clear();
    _price.clear();
    _salePrice.clear();
    setState(() {
      if (_autoMatched && old != null) _rejectedId = old.id;
      _product = null;
      _history = const [];
      _autoMatched = false;
      _barcodeFound = false;
    });
  }

  void _pickSupplier(Supplier s) {
    _supplierName.text = s.name;
    _supplierContact.text = s.contact ?? '';
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      locale: const Locale('pt', 'BR'),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    final db = AppDb.instance;

    final typedName = _name.text.trim();
    // Nome igual ao de um produto já cadastrado: a compra entra nele, sem duplicar.
    final product = _product ?? (typedName.isEmpty ? null : findProductByName(_products, typedName));
    final supplier = _supplierName.text.trim();
    final price = parseDecimal(_price.text);
    final quantity = parseDecimal(_quantity.text);
    final saleText = _salePrice.text.trim();
    final sale = saleText.isEmpty ? null : parseDecimal(saleText);

    final nameError = (product == null && typedName.isEmpty) ? 'Informe o nome do produto.' : null;
    final supplierError = supplier.isEmpty ? 'Informe o fornecedor.' : null;
    final priceError = (price == null || price <= 0) ? 'Informe o preço.' : null;
    final qtyError = (quantity == null || quantity <= 0) ? 'Quantidade inválida.' : null;
    final manual = parseDecimal(_discount.text);
    if (_discount.text.trim().isNotEmpty && (manual == null || manual < 0 || manual >= 100)) {
      setState(() {
        _showMore = true;
        _saveError = 'O desconto precisa ficar entre 0% e 99%.';
      });
      return;
    }
    if (saleText.isNotEmpty && (sale == null || sale <= 0)) {
      setState(() => _saveError = 'Preço de venda inválido.');
      return;
    }
    if (nameError != null || supplierError != null || priceError != null || qtyError != null) {
      setState(() {
        _nameError = nameError;
        _supplierError = supplierError;
        _priceError = priceError;
        _qtyError = qtyError;
        _saveError = null;
      });
      return;
    }

    setState(() {
      _saving = true;
      _saveError = null;
    });
    String? savedPhoto;
    try {
      List<double>? signature;
      final path = widget.photoPath;
      // A foto só é guardada se o produto é novo ou ainda não tinha foto.
      if (path != null && (product == null || product.photoFile == null)) {
        savedPhoto = await db.savePhotoCopy(path);
        signature = _signature;
        if (signature == null || signature.isEmpty) {
          final computed = await computeSignature(db.photoFile(savedPhoto).path);
          signature = computed.isEmpty ? null : computed;
        }
      }

      final result = await db.addQuickPurchase(
        productId: product?.id,
        productName: typedName,
        category: _category.text,
        barcode: widget.barcode,
        photoFile: savedPhoto,
        photoSignature: signature,
        supplierName: supplier,
        supplierContact: _supplierContact.text,
        unitPrice: price!,
        quantity: quantity!,
        purchasedAt: _date,
        notes: _notes.text,
        discountPct: _effectiveDiscount,
        paymentMethod: _payment,
        salePrice: sale,
      );
      if (!mounted) return;
      Navigator.pop(
        context,
        QuickAddOutcome(
          productId: result.productId,
          productName: product?.name ?? typedName,
          newProduct: product == null,
        ),
      );
    } on AppException catch (e) {
      if (savedPhoto != null) await db.discardPhoto(savedPhoto);
      if (mounted) setState(() => _saveError = e.message);
    } catch (e) {
      if (savedPhoto != null) await db.discardPhoto(savedPhoto);
      if (mounted) setState(() => _saveError = 'Não foi possível salvar: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ---------------------------------------------------------------------------
  // Visual
  // ---------------------------------------------------------------------------

  Widget _thumb() {
    final path = widget.photoPath;
    Widget child;
    if (_preview != null) {
      child = Image.memory(_preview!, width: 64, height: 64, fit: BoxFit.cover, gaplessPlayback: true);
    } else if (path != null) {
      child = Image.file(
        File(path),
        width: 64,
        height: 64,
        fit: BoxFit.cover,
        errorBuilder: (c, e, s) => _thumbIcon(Icons.image_not_supported_outlined),
      );
    } else {
      child = _thumbIcon(widget.barcode != null ? Icons.qr_code_2_rounded : Icons.edit_outlined);
    }
    return ClipRRect(borderRadius: BorderRadius.circular(16), child: child);
  }

  Widget _thumbIcon(IconData icon) => Container(
        width: 64,
        height: 64,
        color: bg,
        child: Icon(icon, color: blue, size: 28),
      );

  Widget _status() {
    Widget badge;
    String key;
    if (_recognizing) {
      key = 'recognizing';
      badge = Row(
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Text(
            'Procurando produto parecido...',
            style: const TextStyle(color: muted, fontWeight: FontWeight.w600),
          ),
        ],
      );
    } else if (_product != null) {
      key = 'found';
      badge = InfoBadge(
        icon: Icons.verified_outlined,
        color: downColor,
        text: _autoMatched
            ? 'Reconhecido pela foto'
            : (_barcodeFound ? 'Código reconhecido' : 'Produto cadastrado'),
      );
    } else if (widget.photoPath != null) {
      key = 'new-photo';
      badge = InfoBadge(
        icon: Icons.add_circle_outline,
        text: _candidates.isEmpty
            ? (_usedFallback ? 'Produto novo (centralize o produto na foto)' : 'Produto novo: preencha o nome')
            : 'Confira os parecidos ou crie um novo',
      );
    } else if (widget.barcode != null) {
      key = 'new-barcode';
      badge = InfoBadge(icon: Icons.add_circle_outline, text: 'Código ${widget.barcode} ainda não cadastrado');
    } else {
      key = 'manual';
      badge = Text(
        'Informe o produto, o fornecedor e o valor.',
        style: const TextStyle(color: muted),
      );
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: Align(key: ValueKey(key), alignment: Alignment.centerLeft, child: badge),
    );
  }

  Widget _header() {
    return Row(
      children: [
        _thumb(),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Lançar compra',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: navy),
              ),
              const SizedBox(height: 6),
              _status(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
            color: subtle,
          ),
        ),
      );

  Widget _selectedProductCard(Product product) {
    final last = _history.isEmpty ? null : _history.first;
    final detail = [
      if (product.category != null) product.category!,
      if (last != null) 'último custo ${money.format(last.netUnitPrice)}' else 'sem compras ainda',
    ].join(' • ');
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: downColor.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          ProductThumb(photoFile: product.photoFile, size: 52),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: navy),
                ),
                const SizedBox(height: 2),
                Text(detail, style: const TextStyle(fontSize: 12.5, color: muted)),
              ],
            ),
          ),
          TextButton(
            onPressed: _clearProduct,
            child: Text(_autoMatched ? 'Não é este' : 'Trocar'),
          ),
        ],
      ),
    );
  }

  Widget _candidateTile(ProductMatch m) {
    final p = m.product;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _select(p),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            ProductThumb(photoFile: p.photoFile, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, color: navy),
                  ),
                  Text(
                    p.lastPrice == null
                        ? m.label
                        : '${m.label} • último custo ${money.format(p.lastPrice)}',
                    style: const TextStyle(fontSize: 12.5, color: muted),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: blue),
          ],
        ),
      ),
    );
  }

  Widget _productSection() {
    final product = _product;
    if (product != null) return _selectedProductCard(product);

    final typed = _name.text.trim();
    final candidates = _candidates.where((m) => m.product.id != _rejectedId).toList();
    final exact = typed.isEmpty ? null : findProductByName(_products, typed);
    final suggestions = suggestProducts(_products, typed).where((p) => p.id != exact?.id).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          decoration: fieldDecoration(
            'Nome do produto *',
            icon: Icons.sell_outlined,
            error: _nameError,
          ),
        ),
        if (exact != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                const Expanded(
                  child: InfoBadge(
                    icon: Icons.link,
                    text: 'Já existe com este nome: a compra entra nele',
                    color: downColor,
                  ),
                ),
                TextButton(onPressed: () => _select(exact), child: const Text('Usar')),
              ],
            ),
          ),
        if (suggestions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final p in suggestions)
                  ActionChip(
                    avatar: const Icon(Icons.inventory_2_outlined, size: 16),
                    label: Text(p.name),
                    onPressed: () => _select(p),
                  ),
              ],
            ),
          ),
        if (candidates.isNotEmpty) ...[
          const SizedBox(height: 14),
          _label('PARECIDOS COM A FOTO'),
          for (final m in candidates.take(3)) _candidateTile(m),
        ],
      ],
    );
  }

  Widget _supplierSection() {
    final typed = _supplierName.text.trim();
    final match = typed.isEmpty ? null : findSupplierByName(_suppliers, typed);
    final suggestions = match == null ? suggestSuppliers(_suppliers, typed, limit: 5) : const <Supplier>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _supplierName,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: fieldDecoration(
            'Fornecedor *',
            icon: Icons.storefront_outlined,
            error: _supplierError,
          ),
        ),
        if (typed.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: match != null
                ? const InfoBadge(icon: Icons.verified_outlined, text: 'Fornecedor já cadastrado', color: downColor)
                : const InfoBadge(icon: Icons.add_circle_outline, text: 'Novo fornecedor, será cadastrado ao salvar'),
          ),
        if (suggestions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final s in suggestions)
                  ActionChip(
                    avatar: const Icon(Icons.storefront_outlined, size: 16),
                    label: Text(s.name),
                    onPressed: () => _pickSupplier(s),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _supplierContact,
          textInputAction: TextInputAction.next,
          decoration: fieldDecoration(
            'Contato (opcional)',
            icon: Icons.contact_phone_outlined,
            hint: 'Telefone, WhatsApp ou nome',
          ),
        ),
      ],
    );
  }

  Widget _referenceHint() {
    final product = _product;
    if (product == null) return const SizedBox.shrink();
    final typed = parseDecimal(_price.text);

    if (_history.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 12),
        child: InfoBadge(icon: Icons.info_outline, text: 'Primeira compra deste produto'),
      );
    }
    final ref = _history.first;
    final pct = (typed != null && typed > 0) ? pctChange(ref.netUnitPrice, netPrice(typed, _effectiveDiscount)) : null;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: blue.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            const Icon(Icons.history, color: blue, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Último custo: ${money.format(ref.netUnitPrice)} em ${ref.supplierName} '
                '(${dateFmt.format(ref.purchasedAt)})',
                style: const TextStyle(color: blue, fontWeight: FontWeight.w700),
              ),
            ),
            if (pct != null) ...[const SizedBox(width: 8), ChangeChip(pct: pct)],
          ],
        ),
      ),
    );
  }

  Widget _valueSection() {
    final price = parseDecimal(_price.text);
    final quantity = parseDecimal(_quantity.text);
    final now = DateTime.now();
    final isToday = _date.year == now.year && _date.month == now.month && _date.day == now.day;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: fieldDecoration(
                  'Preço de tabela *',
                  prefixText: r'R$ ',
                  error: _priceError,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _quantity,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: fieldDecoration('Quantidade *', error: _qtyError),
              ),
            ),
          ],
        ),
        _referenceHint(),
        const SizedBox(height: 16),
        _label('FORMA DE PAGAMENTO'),
        PaymentChips(
          selected: _payment,
          discounts: {
            for (final r in _rules)
              if (!r.isVolume && r.paymentMethod != null) r.paymentMethod!: r.percent,
          },
          onChanged: (v) => setState(() => _payment = v),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _salePrice,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          decoration: fieldDecoration(
            'Preço de venda (opcional)',
            icon: Icons.sell_outlined,
            prefixText: r'R$ ',
            helper: 'Com ele o app calcula sua margem de lucro',
          ),
        ),
        const SizedBox(height: 14),
        PurchaseBreakdown(
          listPrice: price,
          quantity: quantity,
          discountPct: _effectiveDiscount,
          paymentMethod: _payment,
          rules: _rules,
          salePrice: parseDecimal(_salePrice.text),
          targetMargin: AppDb.instance.settings.targetMarginPct,
          origin: _discount.text.trim().isNotEmpty || _auto == null ? null : discountOrigin(_auto!),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickDate,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  side: BorderSide(color: hairline),
                ),
                icon: const Icon(Icons.event_outlined, size: 19),
                label: Text(isToday ? 'Hoje' : dateFmt.format(_date)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _moreSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          onPressed: () => setState(() => _showMore = !_showMore),
          icon: Icon(_showMore ? Icons.expand_less : Icons.expand_more),
          label: Text(_showMore ? 'Menos detalhes' : 'Mais detalhes'),
        ),
        if (_showMore) ...[
          if (_product == null) ...[
            TextField(
              controller: _category,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              decoration: fieldDecoration('Categoria', icon: Icons.category_outlined),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _discount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            decoration: fieldDecoration(
              'Desconto à mão',
              icon: Icons.local_offer_outlined,
              suffixText: '%',
              helper: _auto != null && _auto!.hasAny
                  ? 'Em branco = automático (${discountOrigin(_auto!) ?? ''})'
                  : 'Em branco = usar as regras do fornecedor',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: fieldDecoration('Observações da compra'),
          ),
        ],
      ],
    );
  }

  Widget _saveBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(color: navy.withValues(alpha: 0.07), blurRadius: 16, offset: const Offset(0, -4)),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_saveError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InfoBadge(icon: Icons.error_outline, text: _saveError!, color: upColor),
            ),
          SizedBox(
            height: 54,
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: blue,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.check_rounded),
              label: Text(_saving ? 'Salvando...' : 'Salvar compra'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 150),
      padding: EdgeInsets.only(bottom: keyboard),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: ListView(
              shrinkWrap: true,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              children: [
                _header(),
                const SizedBox(height: 20),
                _label('PRODUTO'),
                _productSection(),
                const SizedBox(height: 20),
                _label('FORNECEDOR'),
                _supplierSection(),
                const SizedBox(height: 20),
                _label('VALOR'),
                _valueSection(),
                const SizedBox(height: 4),
                _moreSection(),
              ],
            ),
          ),
          _saveBar(),
        ],
      ),
    );
  }
}
