import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../logic/analytics.dart';
import '../logic/discounts.dart';
import 'common.dart';
import 'form_style.dart';
import 'purchase_breakdown.dart';
import 'product_form_page.dart';
import 'suppliers_page.dart';

/// Registra uma compra nova ou edita uma existente ([purchase]).
class PurchaseFormPage extends StatefulWidget {
  final int? productId;
  final Purchase? purchase;
  const PurchaseFormPage({super.key, this.productId, this.purchase});

  @override
  State<PurchaseFormPage> createState() => _PurchaseFormPageState();
}

class _PurchaseFormPageState extends State<PurchaseFormPage> {
  final _price = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _notes = TextEditingController();
  final _discount = TextEditingController();
  bool _discountTouched = false;
  String? _payment;

  List<Product> _products = const [];
  List<Supplier> _suppliers = const [];
  List<Purchase> _history = const [];
  Product? _product;
  Supplier? _supplier;
  DateTime _date = DateTime.now();
  bool _loaded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _price.dispose();
    _quantity.dispose();
    _notes.dispose();
    _discount.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final db = AppDb.instance;
    final products = await db.products();
    final suppliers = await db.suppliers();
    final editing = widget.purchase;
    final productId = editing?.productId ?? widget.productId;

    Product? product;
    if (productId != null) {
      for (final p in products) {
        if (p.id == productId) product = p;
      }
    }
    Supplier? supplier;
    if (editing != null) {
      for (final s in suppliers) {
        if (s.id == editing.supplierId) supplier = s;
      }
    }
    final history = product == null ? <Purchase>[] : await db.purchasesForProduct(product.id);
    if (!mounted) return;

    setState(() {
      _products = products;
      _suppliers = suppliers;
      _product = product;
      _supplier = supplier;
      _history = history;
      if (editing != null) {
        _price.text = editing.unitPrice.toStringAsFixed(2).replaceAll('.', ',');
        _quantity.text = formatQuantity(editing.quantity);
        _notes.text = editing.notes ?? '';
        _date = editing.purchasedAt;
        _payment = editing.paymentMethod;
        _discountTouched = true;
        _discount.text = editing.discountPct > 0 ? _fmtPct(editing.discountPct) : '';
      } else if (product != null) {
        _supplier = _suggestedSupplier(suppliers, product, history);
        _payment = history.isEmpty ? null : history.first.paymentMethod;
        _recalc();
      }
      _loaded = true;
    });
  }

  String _fmtPct(double v) {
    final r = double.parse(v.toStringAsFixed(2));
    return (r == r.roundToDouble() ? r.toInt().toString() : r.toString()).replaceAll('.', ',');
  }

  List<DiscountRule> get _rules => _supplier?.discounts ?? const [];

  /// Recalcula o desconto a partir das regras do fornecedor, a menos que o usuário tenha digitado o dele.
  void _recalc() {
    if (_discountTouched) return;
    final qty = parseDecimal(_quantity.text);
    if (qty == null || qty <= 0 || _rules.isEmpty) {
      _discount.text = '';
      return;
    }
    final r = applyRules(_rules, quantity: qty, paymentMethod: _payment);
    _discount.text = r.hasAny ? _fmtPct(r.percent) : '';
  }

  double get _effectiveDiscount {
    final v = parseDecimal(_discount.text) ?? 0;
    return v.clamp(0, 99.99).toDouble();
  }

  Supplier? _supplierById(List<Supplier> list, int id) {
    for (final s in list) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Fornecedor sugerido para o produto: o da última compra; sem histórico, o que foi
  /// cadastrado junto com o produto.
  Supplier? _suggestedSupplier(List<Supplier> list, Product product, List<Purchase> history) {
    if (history.isNotEmpty) return _supplierById(list, history.first.supplierId);
    final registered = product.supplierId;
    return registered == null ? null : _supplierById(list, registered);
  }

  Future<void> _selectProduct(Product product) async {
    final history = await AppDb.instance.purchasesForProduct(product.id);
    if (!mounted) return;
    setState(() {
      _product = product;
      _history = history;
      // Sugere o fornecedor (só em compra nova e se nenhum foi escolhido).
      if (widget.purchase == null && _supplier == null) {
        _supplier = _suggestedSupplier(_suppliers, product, history);
      }
      if (widget.purchase == null && _payment == null && history.isNotEmpty) {
        _payment = history.first.paymentMethod;
      }
      _recalc();
    });
  }

  Future<void> _pickProduct() async {
    final picked = await pickFromList<Product>(
      context,
      title: 'Escolher produto',
      items: _products,
      labelOf: (p) => p.name,
      subtitleOf: (p) => p.category,
    );
    if (picked != null) await _selectProduct(picked);
  }

  Future<void> _pickSupplier() async {
    final picked = await pickFromList<Supplier>(
      context,
      title: 'Escolher fornecedor',
      items: _suppliers,
      labelOf: (s) => s.name,
      subtitleOf: (s) => s.contact,
    );
    if (picked != null && mounted) {
      setState(() {
        _supplier = picked;
        _recalc();
      });
    }
  }

  Future<void> _newProduct() async {
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => const ProductFormPage()),
    );
    if (id == null || !mounted) return;
    final products = await AppDb.instance.products();
    if (!mounted) return;
    setState(() => _products = products);
    for (final p in products) {
      if (p.id == id) {
        await _selectProduct(p);
        break;
      }
    }
  }

  Future<void> _newSupplier() async {
    final id = await showDialog<int>(
      context: context,
      useSafeArea: false,
      builder: (_) => const SupplierDialog(),
    );
    if (id == null || !mounted) return;
    final suppliers = await AppDb.instance.suppliers();
    if (!mounted) return;
    setState(() {
      _suppliers = suppliers;
      _supplier = _supplierById(suppliers, id);
      _recalc();
    });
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

  /// Compra de referência: a mais recente do produto, sem contar a que está sendo editada.
  Purchase? get _reference {
    final editingId = widget.purchase?.id;
    for (final p in _history) {
      if (p.id != editingId) return p;
    }
    return null;
  }

  Future<void> _save() async {
    final product = _product;
    final supplier = _supplier;
    if (product == null) {
      showSnack(context, 'Escolha o produto.');
      return;
    }
    if (supplier == null) {
      showSnack(context, 'Escolha o fornecedor.');
      return;
    }
    final price = parseDecimal(_price.text);
    if (price == null || price <= 0) {
      showSnack(context, 'Informe um preço unitário válido.');
      return;
    }
    final quantity = parseDecimal(_quantity.text);
    if (quantity == null || quantity <= 0) {
      showSnack(context, 'Informe uma quantidade válida.');
      return;
    }
    final rawDiscount = parseDecimal(_discount.text) ?? 0;
    if (rawDiscount < 0 || rawDiscount >= 100) {
      showSnack(context, 'O desconto precisa ficar entre 0% e 99%.');
      return;
    }

    setState(() => _saving = true);
    try {
      final db = AppDb.instance;
      final editing = widget.purchase;
      if (editing == null) {
        await db.addPurchase(
          productId: product.id,
          supplierId: supplier.id,
          unitPrice: price,
          quantity: quantity,
          purchasedAt: _date,
          notes: _notes.text,
          discountPct: rawDiscount,
          paymentMethod: _payment,
        );
      } else {
        await db.updatePurchase(
          editing.id,
          productId: product.id,
          supplierId: supplier.id,
          unitPrice: price,
          quantity: quantity,
          purchasedAt: _date,
          notes: _notes.text,
          discountPct: rawDiscount,
          paymentMethod: _payment,
        );
      }
      if (mounted) Navigator.pop(context);
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showSnack(context, e.message);
      }
    }
  }

  Future<void> _delete() async {
    final editing = widget.purchase;
    if (editing == null) return;
    final ok = await confirmDialog(
      context,
      title: 'Excluir compra',
      message: 'Excluir esta compra do histórico? Essa ação não pode ser desfeita.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await AppDb.instance.deletePurchase(editing.id);
      if (mounted) Navigator.pop(context);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message);
    }
  }

  Widget _referenceCard() {
    final ref = _reference;
    if (_product == null) return const SizedBox.shrink();
    if (ref == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _hint(
          icon: Icons.info_outline_rounded,
          color: blue,
          text: 'Primeira compra deste produto: ela vira a referência para as próximas.',
        ),
      );
    }

    final typed = parseDecimal(_price.text);
    final pct = (typed != null && typed > 0) ? pctChange(ref.netUnitPrice, netPrice(typed, _effectiveDiscount)) : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _hint(
        icon: Icons.history_rounded,
        color: blue,
        text: 'Último custo: ${money.format(ref.netUnitPrice)} em ${ref.supplierName} '
            '(${dateFmt.format(ref.purchasedAt)}).',
        trailing: pct == null ? null : ChangeChip(pct: pct),
      ),
    );
  }

  Widget _hint({required IconData icon, required Color color, required String text, Widget? trailing}) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w700))),
          if (trailing != null) ...[const SizedBox(width: 8), trailing],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.purchase != null;
    final price = parseDecimal(_price.text);
    final quantity = parseDecimal(_quantity.text);
    final target = AppDb.instance.settings.targetMarginPct;

    // Quanto cada forma de pagamento desconta neste fornecedor (destaque nos chips).
    final paymentDiscounts = <String, double>{
      for (final r in _rules)
        if (!r.isVolume && r.paymentMethod != null) r.paymentMethod!: r.percent,
    };
    final auto = (quantity == null || quantity <= 0 || _rules.isEmpty)
        ? null
        : applyRules(_rules, quantity: quantity, paymentMethod: _payment);

    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Editar compra' : 'Registrar compra'),
        actions: [
          if (editing)
            IconButton(
              tooltip: 'Excluir',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 40),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PickerField(label: 'Produto *', valueText: _product?.name, onTap: _pickProduct),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _newProduct,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Cadastrar novo produto'),
                        ),
                      ),
                      _referenceCard(),
                      PickerField(label: 'Fornecedor *', valueText: _supplier?.name, onTap: _pickSupplier),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _newSupplier,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Cadastrar novo fornecedor'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _price,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                              onChanged: (_) => setState(() {}),
                              decoration: fieldDecoration('Preço de tabela *', prefixText: r'R$ '),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _quantity,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                              onChanged: (_) => setState(_recalc),
                              decoration: fieldDecoration('Quantidade *'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      const Text('Como você pagou',
                          style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                      const SizedBox(height: 10),
                      PaymentChips(
                        selected: _payment,
                        discounts: paymentDiscounts,
                        onChanged: (v) => setState(() {
                          _payment = v;
                          _recalc();
                        }),
                      ),
                      const SizedBox(height: 18),
                      TextField(
                        controller: _discount,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                        onChanged: (_) => setState(() => _discountTouched = true),
                        decoration: fieldDecoration(
                          'Desconto da compra',
                          icon: Icons.local_offer_outlined,
                          suffixText: '%',
                          helper: _discountTouched
                              ? 'Ajustado por você'
                              : (auto != null && auto.hasAny
                                  ? 'Automático: ${discountOrigin(auto) ?? ''}'
                                  : (_rules.isEmpty
                                      ? 'Cadastre descontos no fornecedor para calcular sozinho'
                                      : 'Nenhuma regra do fornecedor vale para esta compra')),
                        ),
                      ),
                      if (_discountTouched && _rules.isNotEmpty)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () => setState(() {
                              _discountTouched = false;
                              _recalc();
                            }),
                            child: const Text('Usar desconto do fornecedor'),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                PurchaseBreakdown(
                  listPrice: price,
                  quantity: quantity,
                  discountPct: _effectiveDiscount,
                  paymentMethod: _payment,
                  rules: _rules,
                  salePrice: _product?.salePrice,
                  targetMargin: target,
                  origin: _discountTouched ? null : (auto == null ? null : discountOrigin(auto)),
                ),
                const SizedBox(height: 14),
                AppCard(
                  child: Column(
                    children: [
                      PickerField(label: 'Data da compra', valueText: dateFmt.format(_date), onTap: _pickDate),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _notes,
                        minLines: 2,
                        maxLines: 4,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: fieldDecoration('Observações', icon: Icons.notes_rounded),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(_saving ? 'Salvando...' : (editing ? 'Salvar alterações' : 'Registrar compra')),
                ),
              ],
            ),
    );
  }
}
