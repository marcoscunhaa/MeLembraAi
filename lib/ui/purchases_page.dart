import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../logic/analytics.dart';
import 'common.dart';
import 'purchase_form_page.dart';

class PurchasesPage extends StatefulWidget {
  const PurchasesPage({super.key});

  @override
  State<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends State<PurchasesPage> with DbAutoRefresh<PurchasesPage> {
  List<Purchase> _purchases = const [];
  Map<int, PurchaseDelta> _deltas = const {};
  bool _loaded = false;

  @override
  Future<void> reload() async {
    final purchases = await AppDb.instance.allPurchases();
    if (!mounted) return;
    setState(() {
      _purchases = purchases;
      _deltas = deltasById(purchases);
      _loaded = true;
    });
  }

  Future<void> _edit(Purchase purchase) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PurchaseFormPage(purchase: purchase)),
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
            'Compras',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: navy),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: !_loaded
                ? const Center(child: CircularProgressIndicator())
                : _purchases.isEmpty
                    ? const Center(
                        child: EmptyState(
                          icon: Icons.receipt_long_outlined,
                          title: 'Nenhuma compra registrada',
                          message: 'Registre uma compra para começar a acompanhar a variação dos preços.',
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: reload,
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 100),
                          itemCount: _purchases.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, i) {
                            final p = _purchases[i];
                            final delta = _deltas[p.id];
                            final pct = delta?.pctVsPrevious;
                            return Card(
                              child: ListTile(
                                onTap: () => _edit(p),
                                title: Text(
                                  p.productName ?? 'Produto',
                                  style: const TextStyle(fontWeight: FontWeight.w800),
                                ),
                                subtitle: Text(
                                  '${p.supplierName}\n'
                                  '${dateFmt.format(p.purchasedAt)} • ${formatQuantity(p.quantity)} un. '
                                  '• total ${money.format(p.total)}'
                                  '${delta != null && delta.supplierChanged ? '\nMudou de fornecedor' : ''}',
                                ),
                                isThreeLine: true,
                                trailing: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      money.format(p.unitPrice),
                                      style: const TextStyle(fontWeight: FontWeight.w900, color: navy),
                                    ),
                                    if (pct != null) ...[
                                      const SizedBox(height: 4),
                                      ChangeChip(pct: pct),
                                    ],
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
