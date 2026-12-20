import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../logic/analytics.dart';
import '../logic/discounts.dart';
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
          IconButton(tooltip: 'Excluir', onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newPurchase,
        icon: const Icon(Icons.add_shopping_cart_rounded),
        label: const Text('Nova compra'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 110),
        children: [
          _header(product),
          const SizedBox(height: 12),
          if (_history.isEmpty)
            const AppCard(
              child: EmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'Sem compras ainda',
                message: 'Registre a primeira compra para começar o histórico de custos.',
              ),
            )
          else ...[
            _alerts(summary),
            _stats(summary),
            const SectionTitle('Evolução do custo real', subtitle: 'Preço unitário já com desconto'),
            AppCard(
              padding: const EdgeInsets.fromLTRB(10, 16, 16, 10),
              child: PriceLineChart(
                values: [for (final p in _history.reversed) p.netUnitPrice],
                labels: [
                  for (final p in _history.reversed)
                    '${p.purchasedAt.day.toString().padLeft(2, '0')}/${p.purchasedAt.month.toString().padLeft(2, '0')}',
                ],
              ),
            ),
            if (summary.supplierCount > 1) ..._suppliers(),
            const SectionTitle(
              'Histórico de compras',
              subtitle: 'Com quem você comprou, quanto pagou e quando',
            ),
            for (final d in deltas) ...[
              _historyTile(d),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }

  Widget _header(Product product) {
    return AppCard(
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
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: navy, letterSpacing: -0.3),
                ),
                const SizedBox(height: 3),
                Text(product.category ?? 'Sem categoria', style: const TextStyle(color: muted)),
                if (product.supplierName != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: InfoBadge(
                      icon: Icons.storefront_outlined,
                      text: product.supplierContact == null
                          ? product.supplierName!
                          : '${product.supplierName} · ${product.supplierContact}',
                    ),
                  ),
                if (product.barcode != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Código: ${product.barcode}',
                        style: const TextStyle(fontSize: 12.5, color: subtle)),
                  ),
                if (product.description != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      product.description!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: subtle),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Faixas de aviso: custo subiu/caiu, e mudança de fornecedor.
  Widget _alerts(ProductSummary s) {
    final banners = <Widget>[];
    final pct = s.pctVsPrevious;
    if (pct != null && pct.abs() >= 0.05) {
      final up = pct > 0;
      banners.add(_banner(
        icon: up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
        color: up ? upColor : downColor,
        text: '${up ? 'Está mais caro' : 'Está mais barato'}: ${formatPercent(pct)} em relação à compra anterior '
            '(${money.format(s.previous!.netUnitPrice)} → ${money.format(s.last!.netUnitPrice)}).',
      ));
    } else if (pct != null) {
      banners.add(_banner(
        icon: Icons.drag_handle_rounded,
        color: muted,
        text: 'Custo igual ao da compra anterior (${money.format(s.last!.netUnitPrice)}).',
      ));
    }
    if (s.supplierChanged) {
      banners.add(_banner(
        icon: Icons.swap_horiz_rounded,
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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w700, height: 1.35)),
          ),
        ],
      ),
    );
  }

  Widget _stats(ProductSummary s) {
    final last = s.last!;
    final cheapest = s.cheapest!;
    final priciest = s.priciest!;
    final invested = _history.fold<double>(0, (a, p) => a + p.total);
    final units = _history.fold<double>(0, (a, p) => a + p.quantity);
    final discount = _history.fold<double>(0, (a, p) => a + p.savings);
    return StatGrid(
      children: [
        StatCard(
          icon: Icons.sell_outlined,
          label: 'Valor unitário',
          value: money.format(last.netUnitPrice),
          caption: last.discountPct > 0
              ? 'Já com ${formatPlainPercent(last.discountPct)} de desconto · ${last.supplierName}'
              : '${last.supplierName} · ${dateFmt.format(last.purchasedAt)}',
        ),
        StatCard(
          icon: Icons.account_balance_wallet_outlined,
          label: 'Valor investido',
          value: money.format(invested),
          caption: '${formatQuantity(units)} un. compradas no total',
        ),
        StatCard(
          icon: Icons.local_offer_outlined,
          label: 'Desconto obtido',
          value: money.format(discount),
          valueColor: discount > 0 ? downColor : null,
          caption: discount > 0 ? 'Economia somando todas as compras' : 'Nenhum desconto lançado',
        ),
        StatCard(
          label: 'Custo médio',
          value: money.format(s.average),
          caption: '${s.purchaseCount} ${s.purchaseCount == 1 ? 'compra' : 'compras'}',
        ),
        StatCard(
          label: 'Menor custo',
          value: money.format(cheapest.netUnitPrice),
          valueColor: downColor,
          caption: '${cheapest.supplierName} · ${dateFmt.format(cheapest.purchasedAt)}',
        ),
        StatCard(
          label: 'Maior custo',
          value: money.format(priciest.netUnitPrice),
          valueColor: upColor,
          caption: '${priciest.supplierName} · ${dateFmt.format(priciest.purchasedAt)}',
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
          caption: s.pctVsFirst == null ? null : 'Desde a 1ª compra: ${formatPercent(s.pctVsFirst!)}',
        ),
      ],
    );
  }

  List<Widget> _suppliers() {
    final prices = supplierPrices(_history);
    final maxPrice = prices.fold<double>(0, (a, b) => b.avgPrice > a ? b.avgPrice : a);
    return [
      const SectionTitle('Comparação entre fornecedores', subtitle: 'Custo real médio em cada um'),
      AppCard(
        child: Column(
          children: [
            for (var i = 0; i < prices.length; i++)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(prices[i].name,
                              style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
                        ),
                        if (i == 0)
                          const InfoBadge(icon: Icons.emoji_events_outlined, text: 'Mais barato', color: downColor),
                        const SizedBox(width: 8),
                        Text(money.format(prices[i].avgPrice), style: numberStyle(15)),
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
                      style: const TextStyle(fontSize: 12, color: subtle),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ];
  }

  Widget _historyTile(PurchaseDelta d) {
    final p = d.purchase;
    final pct = d.pctVsPrevious;
    return AppCard(
      onTap: () => _editPurchase(p),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(dateFmt.format(p.purchasedAt),
                    style: const TextStyle(color: muted, fontWeight: FontWeight.w700)),
              ),
              if (pct != null) ChangeChip(pct: pct),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(money.format(p.netUnitPrice), style: numberStyle(20)),
              Flexible(
                child: Text(
                  '  × ${formatQuantity(p.quantity)}  =  ${money.format(p.total)}',
                  style: const TextStyle(color: muted),
                ),
              ),
            ],
          ),
          if (p.discountPct > 0 || p.paymentMethod != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (p.discountPct > 0)
                  SavingsPill('Tabela ${money.format(p.unitPrice)} · −${formatPlainPercent(p.discountPct)}'),
                if (p.paymentMethod != null)
                  Pill(text: paymentLabel(p.paymentMethod), color: muted, icon: Icons.payments_outlined),
              ],
            ),
          ],
          const SizedBox(height: 8),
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
                icon: Icons.swap_horiz_rounded,
                text: 'Mudou de fornecedor (antes: ${d.previousSupplierName})',
              ),
            ),
          if (p.notes != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(p.notes!, style: const TextStyle(fontSize: 12.5, color: subtle)),
            ),
        ],
      ),
    );
  }
}

