import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../logic/analytics.dart';
import 'charts.dart';
import 'common.dart';
import 'product_form_page.dart';
import 'purchase_form_page.dart';

/// Tudo sobre um produto: preço atual, variação, fornecedores e histórico completo.
class ProductDetailPage extends StatefulWidget {
  final int productId;
  const ProductDetailPage({super.key, required this.productId});

  @override
  State<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends State<ProductDetailPage> with DbAutoRefresh<ProductDetailPage> {
  Product? _product;
  List<Purchase> _history = const [];
  bool _loaded = false;

  @override
  Future<void> reload() async {
    final db = AppDb.instance;
    final product = await db.productById(widget.productId);
    final history = await db.purchasesForProduct(widget.productId);
    if (!mounted) return;
    setState(() {
      // Se o produto foi apagado, mantém a última versão carregada na tela.
      _product = product ?? _product;
      _history = history;
      _loaded = true;
    });
  }

  Future<void> _edit() async {
    final product = _product;
    if (product == null) return;
    await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => ProductFormPage(product: product)),
    );
  }

  Future<void> _delete() async {
    final product = _product;
    if (product == null) return;
    final ok = await confirmDialog(
      context,
      title: 'Excluir produto',
      message: 'Excluir "${product.name}"? Essa ação não pode ser desfeita.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await AppDb.instance.deleteProduct(product.id);
      if (mounted) Navigator.pop(context);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message);
    }
  }

  Future<void> _newPurchase() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PurchaseFormPage(productId: widget.productId)),
    );
  }

  Future<void> _editPurchase(Purchase purchase) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PurchaseFormPage(purchase: purchase)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    if (!_loaded || product == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: _loaded ? const Text('Produto não encontrado.') : const CircularProgressIndicator()),
      );
    }

    final summary = summarize(_history);
    final deltas = purchaseDeltas(_history);

    return Scaffold(
      appBar: AppBar(
        title: Text(product.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'Editar', onPressed: _edit, icon: const Icon(Icons.edit_outlined)),
          IconButton(tooltip: 'Excluir', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newPurchase,
        icon: const Icon(Icons.add_shopping_cart),
        label: const Text('Nova compra'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 100),
        children: [
          _header(product),
          const SizedBox(height: 14),
          if (_history.isEmpty)
            const Card(
              child: EmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'Sem compras ainda',
                message: 'Registre a primeira compra para começar o histórico de preços.',
              ),
            )
          else ...[
            _alerts(summary),
            _stats(summary),
            const SectionTitle('Evolução do preço unitário'),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 16, 16, 8),
                child: PriceLineChart(
                  values: [for (final p in _history.reversed) p.unitPrice],
                  labels: [
                    for (final p in _history.reversed)
                      '${p.purchasedAt.day.toString().padLeft(2, '0')}/${p.purchasedAt.month.toString().padLeft(2, '0')}',
                  ],
                ),
              ),
            ),
            if (summary.supplierCount > 1) ..._suppliers(),
            const SectionTitle(
              'Histórico de compras',
              subtitle: 'Com quem você comprou, quanto pagou e quando',
            ),
            for (final d in deltas) ...[
              _historyTile(d),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }

  Widget _header(Product product) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            ProductThumb(photoFile: product.photoFile, size: 84),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: navy),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    product.category ?? 'Sem categoria',
                    style: TextStyle(color: Colors.blueGrey.shade600),
                  ),
                  if (product.supplierName != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: InfoBadge(
                        icon: Icons.storefront_outlined,
                        text: product.supplierContact == null
                            ? product.supplierName!
                            : '${product.supplierName} • ${product.supplierContact}',
                      ),
                    ),
                  if (product.barcode != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        'Código: ${product.barcode}',
                        style: TextStyle(fontSize: 12.5, color: Colors.blueGrey.shade500),
                      ),
                    ),
                  if (product.description != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        product.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: Colors.blueGrey.shade500),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Faixas de aviso: preço subiu/caiu e mudança de fornecedor na última compra.
  Widget _alerts(ProductSummary s) {
    final banners = <Widget>[];
    final pct = s.pctVsPrevious;
    if (pct != null && pct.abs() >= 0.05) {
      final up = pct > 0;
      banners.add(_banner(
        icon: up ? Icons.trending_up : Icons.trending_down,
        color: up ? upColor : downColor,
        text: up
            ? 'Está mais caro: ${formatPercent(pct)} em relação à compra anterior '
                '(${money.format(s.previous!.unitPrice)} → ${money.format(s.last!.unitPrice)}).'
            : 'Está mais barato: ${formatPercent(pct)} em relação à compra anterior '
                '(${money.format(s.previous!.unitPrice)} → ${money.format(s.last!.unitPrice)}).',
      ));
    } else if (pct != null) {
      banners.add(_banner(
        icon: Icons.drag_handle,
        color: Colors.blueGrey,
        text: 'Preço igual ao da compra anterior (${money.format(s.last!.unitPrice)}).',
      ));
    }
    if (s.supplierChanged) {
      banners.add(_banner(
        icon: Icons.swap_horiz,
        color: blue,
        text: 'Mudou de fornecedor na última compra: '
            '${s.previous!.supplierName} → ${s.last!.supplierName}.',
      ));
    }
    if (banners.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          for (var i = 0; i < banners.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            banners[i],
          ],
        ],
      ),
    );
  }

  Widget _banner({required IconData icon, required Color color, required String text}) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _stats(ProductSummary s) {
    final last = s.last!;
    final cheapest = s.cheapest!;
    final priciest = s.priciest!;
    return StatGrid(
      children: [
        StatCard(
          label: 'Último preço',
          value: money.format(last.unitPrice),
          caption: '${last.supplierName} • ${dateFmt.format(last.purchasedAt)}',
        ),
        StatCard(
          label: 'Preço médio',
          value: money.format(s.average),
          caption: '${s.purchaseCount} ${s.purchaseCount == 1 ? 'compra' : 'compras'}',
        ),
        StatCard(
          label: 'Menor preço',
          value: money.format(cheapest.unitPrice),
          valueColor: downColor,
          caption: '${cheapest.supplierName} • ${dateFmt.format(cheapest.purchasedAt)}',
        ),
        StatCard(
          label: 'Maior preço',
          value: money.format(priciest.unitPrice),
          valueColor: upColor,
          caption: '${priciest.supplierName} • ${dateFmt.format(priciest.purchasedAt)}',
        ),
        StatCard(
          label: 'Fornecedores',
          value: '${s.supplierCount}',
          caption: s.bestSupplier == null ? 'Só um fornecedor até agora' : 'Mais barato: ${s.bestSupplier!.name}',
        ),
        StatCard(
          label: 'Última compra',
          value: switch (s.daysSinceLast) {
            0 => 'Hoje',
            1 => 'há 1 dia',
            final days => 'há $days dias',
          },
          caption: s.pctVsFirst == null
              ? null
              : 'Desde a 1ª compra: ${formatPercent(s.pctVsFirst!)}',
        ),
      ],
    );
  }

  List<Widget> _suppliers() {
    final prices = supplierPrices(_history);
    final maxPrice = prices.fold<double>(0, (a, b) => b.avgPrice > a ? b.avgPrice : a);
    return [
      const SectionTitle('Comparação entre fornecedores', subtitle: 'Preço unitário médio pago em cada um'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              for (var i = 0; i < prices.length; i++)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              prices[i].name,
                              style: const TextStyle(fontWeight: FontWeight.w800, color: navy),
                            ),
                          ),
                          if (i == 0) const InfoBadge(icon: Icons.emoji_events_outlined, text: 'Mais barato', color: downColor),
                          const SizedBox(width: 8),
                          Text(money.format(prices[i].avgPrice), style: const TextStyle(fontWeight: FontWeight.w800)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: maxPrice == 0 ? 0 : prices[i].avgPrice / maxPrice,
                          minHeight: 8,
                          backgroundColor: bg,
                          color: i == 0 ? downColor : blue,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${prices[i].count} ${prices[i].count == 1 ? 'compra' : 'compras'}',
                        style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade500),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _historyTile(PurchaseDelta d) {
    final p = d.purchase;
    final pct = d.pctVsPrevious;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _editPurchase(p),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      dateFmt.format(p.purchasedAt),
                      style: TextStyle(color: Colors.blueGrey.shade600, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (pct != null) ChangeChip(pct: pct),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(
                    money.format(p.unitPrice),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: navy),
                  ),
                  Text(
                    '  × ${formatQuantity(p.quantity)}  =  ${money.format(p.total)}',
                    style: TextStyle(color: Colors.blueGrey.shade600),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.storefront_outlined, size: 17, color: blue),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      p.supplierName ?? 'Fornecedor não informado',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: navy),
                    ),
                  ),
                ],
              ),
              if (d.supplierChanged)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: InfoBadge(
                    icon: Icons.swap_horiz,
                    text: 'Mudou de fornecedor (antes: ${d.previousSupplierName})',
                  ),
                ),
              if (p.notes != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(p.notes!, style: TextStyle(fontSize: 12.5, color: Colors.blueGrey.shade500)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
