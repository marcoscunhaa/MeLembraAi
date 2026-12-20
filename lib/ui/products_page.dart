import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../logic/margin.dart';
import 'common.dart';
import 'find_product_page.dart';
import 'product_detail_page.dart';

class ProductsPage extends StatefulWidget {
  const ProductsPage({super.key});

  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> with DbAutoRefresh<ProductsPage> {
  final _search = TextEditingController();
  List<Product> _products = const [];
  bool _loaded = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Future<void> reload() async {
    final products = await AppDb.instance.products(search: _search.text);
    if (!mounted) return;
    setState(() {
      _products = products;
      _loaded = true;
    });
  }

  Future<void> _open(Product product) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ProductDetailPage(productId: product.id)),
      );

  Future<void> _find() => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const FindProductPage()),
      );

  @override
  Widget build(BuildContext context) {
    final target = AppDb.instance.settings.targetMarginPct;
    final searching = _search.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ScreenHeader(
          title: 'Produtos',
          subtitle: _loaded ? '${_products.length} ${_products.length == 1 ? 'item' : 'itens'}' : null,
          actions: [
            HeaderIconButton(
              icon: Icons.photo_camera_outlined,
              tooltip: 'Buscar por foto ou código de barras',
              onPressed: _find,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
          child: SearchBox(
            controller: _search,
            hint: 'Produto, fornecedor, categoria ou código',
            onChanged: (_) => reload(),
          ),
        ),
        Expanded(
          child: !_loaded
              ? const Center(child: CircularProgressIndicator())
              : _products.isEmpty
                  ? Center(
                      child: EmptyState(
                        icon: Icons.inventory_2_outlined,
                        title: searching ? 'Nada encontrado' : 'Nenhum produto',
                        message: searching
                            ? 'Tente outro termo ou busque pela foto do produto.'
                            : 'Toque em "Adicionar compra" para lançar a primeira compra. '
                                'O produto é cadastrado junto.',
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: reload,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(18, 4, 18, 120),
                        itemCount: _products.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, i) => _ProductTile(
                          product: _products[i],
                          target: target,
                          onTap: () => _open(_products[i]),
                        ),
                      ),
                    ),
        ),
      ],
    );
  }
}

class _ProductTile extends StatelessWidget {
  final Product product;
  final double target;
  final VoidCallback onTap;
  const _ProductTile({required this.product, required this.target, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = product;
    final margin = marginPct(p.salePrice, p.lastPrice);
    final sub = [
      if (p.supplierName != null) p.supplierName!,
      p.category ?? 'Sem categoria',
    ].join(' · ');
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          ProductThumb(photoFile: p.photoFile, size: 58),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, color: navy, fontSize: 15.5),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: muted, fontSize: 12.5),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (margin != null) MarginPill(margin: margin, target: target),
                    Text(
                      '${p.purchaseCount} ${p.purchaseCount == 1 ? 'compra' : 'compras'}',
                      style: const TextStyle(color: subtle, fontSize: 12),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (p.lastPrice != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(money.format(p.lastPrice), style: numberStyle(16)),
                const Text('custo real', style: TextStyle(fontSize: 11, color: subtle)),
                if (p.salePrice != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'vende ${money.format(p.salePrice)}',
                      style: const TextStyle(fontSize: 11.5, color: muted, fontFeatures: kTabular),
                    ),
                  ),
              ],
            )
          else
            const Icon(Icons.chevron_right_rounded, color: subtle),
        ],
      ),
    );
  }
}
