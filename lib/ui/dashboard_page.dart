import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../logic/analytics.dart';
import '../logic/margin.dart';
import 'charts.dart';
import 'common.dart';
import 'data_page.dart';
import 'product_detail_page.dart';
import 'settings_page.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with DbAutoRefresh<DashboardPage> {
  List<Purchase> _purchases = const [];
  List<Product> _products = const [];
  Map<int, PurchaseDelta> _deltas = const {};
  List<PriceAlert> _alerts = const [];
  List<MonthStat> _season = const [];
  List<MonthIndex> _index = const [];
  List<MonthSpend> _spend = const [];
  List<SupplierScore> _scores = const [];
  List<ProductMargin> _margins = const [];
  double _savings = 0;
  int _supplierCount = 0;
  bool _loaded = false;

  @override
  Future<void> reload() async {
    final db = AppDb.instance;
    final purchases = await db.allPurchases();
    final products = await db.products();
    final suppliers = await db.count('suppliers');
    if (!mounted) return;
    setState(() {
      _purchases = purchases;
      _products = products;
      _deltas = deltasById(purchases);
      _alerts = latestChanges(purchases);
      _season = seasonality(purchases);
      _index = priceIndexByMonth(purchases);
      _spend = spendByMonth(purchases);
      _scores = supplierScores(purchases);
      _margins = productMargins(products);
      _savings = totalSavings(purchases);
      _supplierCount = suppliers;
      _loaded = true;
    });
  }

  Future<void> _openProduct(int id) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ProductDetailPage(productId: id)),
      );

  Future<void> _push(Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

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
        '(${formatPercent(high.deviationPct!)}), comparado ao custo médio de cada produto.';
    if (withData.length < 6) {
      return '$base Ainda há poucos meses de histórico; a leitura melhora com 12 meses.';
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());

    final target = AppDb.instance.settings.targetMarginPct;
    final totalSpend = _spend.fold<double>(0, (a, b) => a + b.total);
    final avgMargin = averageMargin(_margins);
    final insight = _seasonInsight();
    final lowMargin = _margins.where((m) => marginLevel(m.marginPct, target) == MarginLevel.bad).toList();
    final withoutSale = _products.where((p) => p.salePrice == null && p.lastPrice != null).length;

    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 120),
        children: [
          ScreenHeader(
            title: 'Painel',
            subtitle: 'Custos reais, margem e variação de preços',
            actions: [
              HeaderIconButton(
                icon: Icons.tune_rounded,
                tooltip: 'Ajustes e avisos',
                onPressed: () => _push(const SettingsPage()),
              ),
              HeaderIconButton(
                icon: Icons.backup_outlined,
                tooltip: 'Dados e backup',
                onPressed: () => _push(const DataPage()),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _HeroCard(
            spend: totalSpend,
            savings: _savings,
            purchases12m: _spend.isEmpty ? 0 : _purchases.where((p) => !p.purchasedAt.isBefore(DateTime(_spend.first.year, _spend.first.month, 1))).length,
          ),
          const SizedBox(height: 12),
          StatGrid(
            children: [
              StatCard(
                icon: Icons.percent_rounded,
                label: 'Margem média',
                value: avgMargin == null ? '—' : formatPlainPercent(avgMargin),
                valueColor: avgMargin == null ? null : marginColor(avgMargin, target),
                caption: avgMargin == null
                    ? 'Informe o preço de venda dos produtos'
                    : '${_margins.length} ${_margins.length == 1 ? 'produto' : 'produtos'} · meta ${formatPlainPercent(target)}',
              ),
              StatCard(
                icon: Icons.inventory_2_outlined,
                label: 'Cadastros',
                value: '${_products.length} produtos',
                caption: '$_supplierCount ${_supplierCount == 1 ? 'fornecedor' : 'fornecedores'}',
              ),
            ],
          ),
          if (_purchases.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 20),
              child: AppCard(
                child: EmptyState(
                  icon: Icons.insights_outlined,
                  title: 'Seu painel começa aqui',
                  message: 'Toque em "Adicionar compra", fotografe o produto ou leia o código de barras '
                      'e informe o preço. Margem, descontos e alertas de preço aparecem sozinhos.',
                ),
              ),
            )
          else ...[
            if (lowMargin.isNotEmpty || withoutSale > 0) ...[
              const SectionTitle('Atenção', subtitle: 'Onde o lucro pode estar escapando'),
              if (lowMargin.isNotEmpty)
                _AttentionTile(
                  icon: Icons.trending_down_rounded,
                  color: upColor,
                  title: '${lowMargin.length} ${lowMargin.length == 1 ? 'produto com' : 'produtos com'} margem baixa',
                  message: lowMargin.take(3).map((m) => m.product.name).join(', ') +
                      (lowMargin.length > 3 ? ' e mais ${lowMargin.length - 3}' : ''),
                  onTap: () => _openProduct(lowMargin.first.product.id),
                ),
              if (withoutSale > 0)
                _AttentionTile(
                  icon: Icons.sell_outlined,
                  color: warnColor,
                  title: '$withoutSale ${withoutSale == 1 ? 'produto sem' : 'produtos sem'} preço de venda',
                  message: 'Sem o preço de venda não dá para saber a margem.',
                ),
            ],
            const SectionTitle(
              'Variações de custo',
              subtitle: 'Última compra comparada com a anterior (já com desconto)',
            ),
            if (_alerts.isEmpty)
              const AppCard(
                child: Text(
                  'Nenhuma variação ainda. Os alertas aparecem quando um produto é comprado pela segunda vez.',
                  style: TextStyle(color: muted, height: 1.4),
                ),
              )
            else
              for (final a in _alerts) ...[
                AppCard(
                  onTap: () => _openProduct(a.productId),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              a.productName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w800, color: navy, fontSize: 15.5),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${money.format(a.previousPrice)}  →  ${money.format(a.lastPrice)}',
                              style: const TextStyle(color: muted, fontFeatures: kTabular),
                            ),
                            if (a.supplierName != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '${a.supplierName}${a.supplierChanged ? ' · mudou de fornecedor' : ''}',
                                  style: const TextStyle(color: subtle, fontSize: 12.5),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      ChangeChip(pct: a.pct),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
            const SectionTitle(
              'Quando você paga menos',
              subtitle: 'Desvio do custo em cada mês (verde = mais barato)',
            ),
            AppCard(
              padding: const EdgeInsets.fromLTRB(10, 16, 16, 14),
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
                      style: const TextStyle(color: muted, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            const SectionTitle(
              'Índice de custo ao longo do tempo',
              subtitle: '100 = custo médio de cada produto; abaixo disso, você pagou menos',
            ),
            AppCard(
              padding: const EdgeInsets.fromLTRB(10, 16, 16, 10),
              child: PriceLineChart(
                values: [for (final m in _index) m.index],
                labels: [for (final m in _index) shortMonthYear(m.year, m.month)],
              ),
            ),
            const SectionTitle('Gasto por mês', subtitle: 'O que você realmente pagou, com descontos'),
            AppCard(
              padding: const EdgeInsets.fromLTRB(10, 16, 16, 14),
              child: LabeledBars(
                labels: [for (final m in _spend) monthShort[m.month - 1].substring(0, 1)],
                values: [for (final m in _spend) m.total],
                colorFor: (_) => blue,
                axisLabel: _thousands,
              ),
            ),
            if (_scores.length > 1) ...[
              const SectionTitle(
                'Fornecedores: quem sai mais barato',
                subtitle: 'Custo real comparado à média de cada produto comprado mais de uma vez',
              ),
              for (final s in _scores.take(5)) ...[
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.name,
                                style: const TextStyle(fontWeight: FontWeight.w800, color: navy, fontSize: 15.5)),
                            Text(
                              '${s.purchases} ${s.purchases == 1 ? 'compra analisada' : 'compras analisadas'}',
                              style: const TextStyle(color: subtle, fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      ChangeChip(pct: s.index - 100),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
            const SectionTitle('Últimas compras'),
            for (final p in _purchases.take(5)) ...[
              AppCard(
                onTap: () => _openProduct(p.productId),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.productName ?? 'Produto',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, color: navy, fontSize: 15.5),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${p.supplierName} · ${dateFmt.format(p.purchasedAt)}',
                            style: const TextStyle(color: subtle, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(money.format(p.netUnitPrice), style: numberStyle(16)),
                        if (_deltas[p.id]?.pctVsPrevious != null) ...[
                          const SizedBox(height: 4),
                          ChangeChip(pct: _deltas[p.id]!.pctVsPrevious!),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }
}

/// Cartão de destaque escuro: gasto em 12 meses e quanto os descontos pouparam.
class _HeroCard extends StatelessWidget {
  final double spend;
  final double savings;
  final int purchases12m;
  const _HeroCard({required this.spend, required this.savings, required this.purchases12m});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [navy, Color(0xFF1B2C5E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Gasto em 12 meses',
            style: TextStyle(color: Color(0xFFB8C2E0), fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(money.format(spend), style: numberStyle(34, color: Colors.white)),
          ),
          const SizedBox(height: 4),
          Text(
            '$purchases12m ${purchases12m == 1 ? 'compra' : 'compras'} no período',
            style: const TextStyle(color: Color(0xFF8E9BC4), fontSize: 12.5),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(Icons.local_offer_rounded, color: gold, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    savings > 0
                        ? 'Os descontos já pouparam ${money.format(savings)}'
                        : 'Cadastre descontos nos fornecedores para ver quanto você economiza',
                    style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.3),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AttentionTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String message;
  final VoidCallback? onTap;
  const _AttentionTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.message,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
                  const SizedBox(height: 2),
                  Text(message, style: const TextStyle(color: muted, fontSize: 13, height: 1.3)),
                ],
              ),
            ),
            if (onTap != null) const Icon(Icons.chevron_right_rounded, color: subtle),
          ],
        ),
      ),
    );
  }
}
