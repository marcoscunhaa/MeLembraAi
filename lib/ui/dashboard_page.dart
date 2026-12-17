import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../logic/analytics.dart';
import 'charts.dart';
import 'common.dart';
import 'data_page.dart';
import 'find_product_page.dart';
import 'product_detail_page.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with DbAutoRefresh<DashboardPage> {
  List<Purchase> _purchases = const [];
  Map<int, PurchaseDelta> _deltas = const {};
  List<PriceAlert> _alerts = const [];
  List<MonthStat> _season = const [];
  List<MonthIndex> _index = const [];
  List<MonthSpend> _spend = const [];
  List<SupplierScore> _scores = const [];
  int _productCount = 0;
  int _supplierCount = 0;
  bool _loaded = false;

  @override
  Future<void> reload() async {
    final db = AppDb.instance;
    final purchases = await db.allPurchases();
    final products = await db.count('products');
    final suppliers = await db.count('suppliers');
    if (!mounted) return;
    setState(() {
      _purchases = purchases;
      _deltas = deltasById(purchases);
      _alerts = latestChanges(purchases);
      _season = seasonality(purchases);
      _index = priceIndexByMonth(purchases);
      _spend = spendByMonth(purchases);
      _scores = supplierScores(purchases);
      _productCount = products;
      _supplierCount = suppliers;
      _loaded = true;
    });
  }

  Future<void> _openProduct(int id) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProductDetailPage(productId: id)),
    );
  }

  Future<void> _openFind() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const FindProductPage()));
  }

  Future<void> _openData() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const DataPage()));
  }

  String _thousands(double v) {
    if (v.abs() >= 1000) return '${(v / 1000).toStringAsFixed(1).replaceAll('.', ',')}k';
    return v.toStringAsFixed(0);
  }

  String? _seasonInsight() {
    final withData = _season.where((m) => m.deviationPct != null).toList();
    if (withData.length < 2) return null;
    withData.sort((a, b) => a.deviationPct!.compareTo(b.deviationPct!));
    final low = withData.first;
    final high = withData.last;
    final base = 'Você costuma pagar menos em ${monthLong[low.month - 1]} '
        '(${formatPercent(low.deviationPct!)}) e mais em ${monthLong[high.month - 1]} '
        '(${formatPercent(high.deviationPct!)}), comparado ao preço médio de cada produto.';
    if (withData.length < 6) {
      return '$base Ainda há poucos meses de histórico; a leitura melhora com 12 meses.';
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());

    final totalSpend = _spend.fold<double>(0, (a, b) => a + b.total);
    final insight = _seasonInsight();

    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 110),
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PreçoCerto',
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: navy),
                    ),
                    Text('Seu histórico de preços de compra'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Dados e backup',
                onPressed: _openData,
                icon: const Icon(Icons.storage_outlined),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            color: navy,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: _openFind,
              child: const Padding(
                padding: EdgeInsets.all(18),
                child: Row(
                  children: [
                    Icon(Icons.manage_search, color: gold, size: 34),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Buscar produto',
                            style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Leia o código de barras ou fotografe o item e veja todo o histórico.',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: Colors.white),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          StatGrid(
            children: [
              StatCard(
                label: 'Gasto em 12 meses',
                value: money.format(totalSpend),
                caption: '${_purchases.length} ${_purchases.length == 1 ? 'compra' : 'compras'} no total',
              ),
              StatCard(
                label: 'Cadastros',
                value: '$_productCount produtos',
                caption: '$_supplierCount ${_supplierCount == 1 ? 'fornecedor' : 'fornecedores'}',
              ),
            ],
          ),
          if (_purchases.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 20),
              child: Card(
                child: EmptyState(
                  icon: Icons.insights_outlined,
                  title: 'Seu painel começa aqui',
                  message: 'Cadastre produtos e fornecedores e registre suas compras. '
                      'Os gráficos e alertas de preço aparecem automaticamente.',
                ),
              ),
            )
          else ...[
            const SectionTitle(
              'Alertas de preço',
              subtitle: 'Última compra comparada com a anterior de cada produto',
            ),
            if (_alerts.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Nenhuma variação ainda. Os alertas aparecem quando um produto é comprado pela segunda vez.',
                    style: TextStyle(color: Colors.blueGrey.shade600),
                  ),
                ),
              )
            else
              for (final a in _alerts) ...[
                Card(
                  child: ListTile(
                    onTap: () => _openProduct(a.productId),
                    title: Text(a.productName, style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      '${money.format(a.previousPrice)} → ${money.format(a.lastPrice)}'
                      '${a.supplierName == null ? '' : '\n${a.supplierName}'}'
                      '${a.supplierChanged ? ' (mudou de fornecedor)' : ''}',
                    ),
                    isThreeLine: a.supplierName != null,
                    trailing: ChangeChip(pct: a.pct),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            const SectionTitle(
              'Quando você paga menos',
              subtitle: 'Desvio do preço pago em cada mês do ano (verde = mais barato)',
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 16, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LabeledBars(
                      labels: [for (final m in monthShort) m.substring(0, 1)],
                      values: [for (final m in _season) m.deviationPct],
                      colorFor: (v) => v <= 0 ? downColor : upColor,
                      axisLabel: (v) => '${v.round()}%',
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 10, 0, 0),
                      child: Text(
                        insight ??
                            'Precisa de produtos comprados mais de uma vez, em meses diferentes, para mostrar a sazonalidade.',
                        style: TextStyle(color: Colors.blueGrey.shade700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SectionTitle(
              'Índice de preços ao longo do tempo',
              subtitle: '100 = preço médio de cada produto; abaixo disso, você pagou menos',
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 16, 16, 8),
                child: PriceLineChart(
                  values: [for (final m in _index) m.index],
                  labels: [for (final m in _index) shortMonthYear(m.year, m.month)],
                ),
              ),
            ),
            const SectionTitle('Gasto por mês', subtitle: 'Preço × quantidade nos últimos 12 meses'),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 16, 16, 12),
                child: LabeledBars(
                  labels: [for (final m in _spend) monthShort[m.month - 1].substring(0, 1)],
                  values: [for (final m in _spend) m.total],
                  colorFor: (_) => blue,
                  axisLabel: _thousands,
                ),
              ),
            ),
            if (_scores.length > 1) ...[
              const SectionTitle(
                'Fornecedores: quem vende mais barato',
                subtitle: 'Comparado ao preço médio de cada produto que você já comprou mais de uma vez',
              ),
              for (final s in _scores.take(5)) ...[
                Card(
                  child: ListTile(
                    title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text('${s.purchases} ${s.purchases == 1 ? 'compra analisada' : 'compras analisadas'}'),
                    trailing: ChangeChip(pct: s.index - 100),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
            const SectionTitle('Últimas compras'),
            for (final p in _purchases.take(5)) ...[
              Card(
                child: ListTile(
                  onTap: () => _openProduct(p.productId),
                  title: Text(p.productName ?? 'Produto', style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text('${p.supplierName} • ${dateFmt.format(p.purchasedAt)}'),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        money.format(p.unitPrice),
                        style: const TextStyle(fontWeight: FontWeight.w900, color: navy),
                      ),
                      if (_deltas[p.id]?.pctVsPrevious != null) ...[
                        const SizedBox(height: 4),
                        ChangeChip(pct: _deltas[p.id]!.pctVsPrevious!),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }
}
