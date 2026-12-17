import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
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

  Future<void> _open(Product product) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProductDetailPage(productId: product.id)),
    );
  }

  Future<void> _find() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const FindProductPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Produtos',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: navy),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _search,
            onChanged: (_) => reload(),
            decoration: InputDecoration(
              hintText: 'Buscar por produto, fornecedor, categoria ou código',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                tooltip: 'Buscar por foto ou código de barras',
                onPressed: _find,
                icon: const Icon(Icons.photo_camera_outlined),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: !_loaded
                ? const Center(child: CircularProgressIndicator())
                : _products.isEmpty
                    ? Center(
                        child: EmptyState(
                          icon: Icons.inventory_2_outlined,
                          title: _search.text.trim().isEmpty ? 'Nenhum produto' : 'Nada encontrado',
                          message: _search.text.trim().isEmpty
                              ? 'Toque em "Adicionar compra" para lançar a primeira compra. '
                                  'O produto é cadastrado junto.'
                              : 'Tente outro termo ou busque pela foto do produto.',
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: reload,
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 100),
                          itemCount: _products.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, i) {
                            final p = _products[i];
                            return Card(
                              child: ListTile(
                                onTap: () => _open(p),
                                contentPadding: const EdgeInsets.all(10),
                                leading: ProductThumb(photoFile: p.photoFile),
                                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                                subtitle: Text(
                                  [
                                    if (p.supplierName != null) p.supplierName!,
                                    p.category ?? 'Sem categoria',
                                    '${p.purchaseCount} ${p.purchaseCount == 1 ? 'compra' : 'compras'}',
                                  ].join(' • '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: p.lastPrice == null
                                    ? const Icon(Icons.chevron_right)
                                    : Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            money.format(p.lastPrice),
                                            style: const TextStyle(fontWeight: FontWeight.w900, color: navy),
                                          ),
                                          Text(
                                            'último preço',
                                            style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade500),
                                          ),
                                        ],
                                      ),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}
