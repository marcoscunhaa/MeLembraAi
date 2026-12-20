import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../logic/analytics.dart';
import '../logic/discounts.dart';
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

  Future<void> _edit(Purchase purchase) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PurchaseFormPage(purchase: purchase)),
      );

  @override
  Widget build(BuildContext context) {
    final saved = _purchases.fold<double>(0, (a, p) => a + p.savings);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ScreenHeader(
          title: 'Compras',
          subtitle: !_loaded
              ? null
              : saved > 0
                  ? '${_purchases.length} registros · ${money.format(saved)} economizados'
                  : '${_purchases.length} registros',
        ),
        const SizedBox(height: 8),
        Expanded(
          child: !_loaded
              ? const Center(child: CircularProgressIndicator())
              : _purchases.isEmpty
                  ? const Center(
                      child: EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'Nenhuma compra registrada',
                        message: 'Registre uma compra para começar a acompanhar custos e margens.',
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: reload,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(18, 4, 18, 120),
                        itemCount: _purchases.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, i) {
                          final p = _purchases[i];
                          final delta = _deltas[p.id];
                          final pct = delta?.pctVsPrevious;
                          return AppCard(
                            onTap: () => _edit(p),
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            p.productName ?? 'Produto',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800, color: navy, fontSize: 15.5),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${p.supplierName} · ${dateFmt.format(p.purchasedAt)}',
                                            style: const TextStyle(color: muted, fontSize: 12.5),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(money.format(p.netUnitPrice), style: numberStyle(16)),
                                        const Text('custo real / un.',
                                            style: TextStyle(fontSize: 11, color: subtle)),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Pill(
                                      text: '${formatQuantity(p.quantity)} un. · ${money.format(p.total)}',
                                      color: navy,
                                    ),
                                    if (p.discountPct > 0)
                                      SavingsPill(
                                          '−${formatPlainPercent(p.discountPct)} · poupou ${money.format(p.savings)}'),
                                    if (p.paymentMethod != null)
                                      Pill(
                                          text: paymentLabel(p.paymentMethod),
                                          color: muted,
                                          icon: Icons.payments_outlined),
                                    if (pct != null) ChangeChip(pct: pct),
                                    if (delta != null && delta.supplierChanged)
                                      const InfoBadge(icon: Icons.swap_horiz_rounded, text: 'Outro fornecedor'),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }
}
