import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/settings.dart';
import '../logic/notifier.dart';
import 'common.dart';
import 'data_page.dart';
import 'form_style.dart';

/// Avisos no celular, meta de margem e atalho para o backup.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late AppSettings _s;
  late final TextEditingController _margin;
  late final TextEditingController _minChange;
  bool _permission = true;

  @override
  void initState() {
    super.initState();
    _s = AppDb.instance.settings;
    _margin = TextEditingController(text: _fmt(_s.targetMarginPct));
    _minChange = TextEditingController(text: _fmt(_s.minChangePct));
    _checkPermission();
  }

  @override
  void dispose() {
    _margin.dispose();
    _minChange.dispose();
    super.dispose();
  }

  String _fmt(double v) =>
      (v == v.roundToDouble() ? v.toInt().toString() : v.toString()).replaceAll('.', ',');

  Future<void> _checkPermission() async {
    final ok = await PriceNotifier.instance.isEnabled();
    if (mounted) setState(() => _permission = ok);
  }

  Future<void> _save(AppSettings next) async {
    setState(() => _s = next);
    await AppDb.instance.saveSettings(next);
  }

  Future<void> _toggle({bool? increase, bool? drop}) async {
    final next = _s.copyWith(
      notifyOnIncrease: increase,
      notifyOnDrop: drop,
      notificationsAsked: true,
    );
    await _save(next);
    if ((increase ?? drop) == true && !_permission) {
      final granted = await PriceNotifier.instance.requestPermission();
      if (mounted) setState(() => _permission = granted);
    }
  }

  Future<void> _test() async {
    final granted = await PriceNotifier.instance.requestPermission();
    if (!mounted) return;
    setState(() => _permission = granted);
    if (!granted) {
      showSnack(context, 'Libere as notificações do Me Lembra Aí nos ajustes do celular.');
      return;
    }
    await PriceNotifier.instance.showTest();
  }

  void _commitNumbers() {
    final m = parseDecimal(_margin.text);
    final c = parseDecimal(_minChange.text);
    final next = _s.copyWith(
      targetMarginPct: (m != null && m > 0 && m < 100) ? m : _s.targetMarginPct,
      minChangePct: (c != null && c >= 0 && c <= 100) ? c : _s.minChangePct,
    );
    _margin.text = _fmt(next.targetMarginPct);
    _minChange.text = _fmt(next.minChangePct);
    _save(next);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
        children: [
          const SectionTitle(
            'Avisos no celular',
            subtitle: 'Uma notificação aparece mesmo com o app fechado',
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                SwitchListTile(
                  value: _s.notifyOnIncrease,
                  onChanged: (v) => _toggle(increase: v),
                  title: const Text('Quando o preço subir', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Mostra o novo custo e o que acontece com sua margem'),
                ),
                const Divider(indent: 16, endIndent: 16),
                SwitchListTile(
                  value: _s.notifyOnDrop,
                  onChanged: (v) => _toggle(drop: v),
                  title: const Text('Quando o preço cair', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Boa hora para repor estoque'),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: TextField(
                    controller: _minChange,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                    onEditingComplete: () {
                      _commitNumbers();
                      FocusScope.of(context).unfocus();
                    },
                    onTapOutside: (_) => _commitNumbers(),
                    decoration: fieldDecoration(
                      'Avisar só se variar pelo menos',
                      icon: Icons.notifications_active_outlined,
                      suffixText: '%',
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!_permission && (_s.notifyOnIncrease || _s.notifyOnDrop))
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: AppCard(
                color: const Color(0xFFFFF6E5),
                child: Row(
                  children: [
                    const Icon(Icons.notifications_off_outlined, color: warnColor),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'As notificações estão bloqueadas para este app no celular.',
                        style: TextStyle(color: navy, height: 1.3),
                      ),
                    ),
                    TextButton(onPressed: _test, child: const Text('Liberar')),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _test,
            icon: const Icon(Icons.notifications_outlined),
            label: const Text('Enviar notificação de teste'),
          ),
          const SectionTitle(
            'Margem de lucro',
            subtitle: 'Usada para sugerir o preço de venda e colorir as margens',
          ),
          AppCard(
            child: TextField(
              controller: _margin,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              onEditingComplete: () {
                _commitNumbers();
                FocusScope.of(context).unfocus();
              },
              onTapOutside: (_) => _commitNumbers(),
              decoration: fieldDecoration(
                'Margem desejada',
                icon: Icons.trending_up_rounded,
                suffixText: '%',
                helper: 'Margem = (venda − custo) ÷ venda',
              ),
            ),
          ),
          const SectionTitle('Dados'),
          AppCard(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const DataPage()),
            ),
            child: const Row(
              children: [
                Icon(Icons.backup_outlined, color: blue),
                SizedBox(width: 12),
                Expanded(
                  child: Text('Backup: exportar e importar',
                      style: TextStyle(fontWeight: FontWeight.w700, color: navy)),
                ),
                Icon(Icons.chevron_right_rounded, color: subtle),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
