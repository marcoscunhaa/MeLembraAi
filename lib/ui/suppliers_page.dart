import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../logic/discounts.dart';
import 'common.dart';
import 'form_style.dart';

class SuppliersPage extends StatefulWidget {
  const SuppliersPage({super.key});

  @override
  State<SuppliersPage> createState() => _SuppliersPageState();
}

class _SuppliersPageState extends State<SuppliersPage> with DbAutoRefresh<SuppliersPage> {
  List<Supplier> _suppliers = const [];
  bool _loaded = false;

  @override
  Future<void> reload() async {
    final suppliers = await AppDb.instance.suppliers();
    if (!mounted) return;
    setState(() {
      _suppliers = suppliers;
      _loaded = true;
    });
  }

  Future<void> _open([Supplier? supplier]) async {
    await showDialog<int>(
      context: context,
      useSafeArea: false,
      builder: (_) => SupplierDialog(supplier: supplier),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ScreenHeader(
          title: 'Fornecedores',
          subtitle: _loaded ? '${_suppliers.length} cadastrados' : null,
          actions: [
            HeaderIconButton(icon: Icons.add_rounded, tooltip: 'Novo fornecedor', onPressed: () => _open()),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: !_loaded
              ? const Center(child: CircularProgressIndicator())
              : _suppliers.isEmpty
                  ? Center(
                      child: EmptyState(
                        icon: Icons.storefront_outlined,
                        title: 'Nenhum fornecedor',
                        message: 'Cadastre quem vende para você, com os descontos por quantidade '
                            'e por forma de pagamento. O app usa isso para calcular o custo real.',
                        action: FilledButton.icon(
                          onPressed: () => _open(),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Novo fornecedor'),
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: reload,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(18, 4, 18, 120),
                        itemCount: _suppliers.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, i) => _SupplierTile(
                          supplier: _suppliers[i],
                          onTap: () => _open(_suppliers[i]),
                        ),
                      ),
                    ),
        ),
      ],
    );
  }
}

class _SupplierTile extends StatelessWidget {
  final Supplier supplier;
  final VoidCallback onTap;
  const _SupplierTile({required this.supplier, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = supplier;
    final details = [if (s.contact != null) s.contact!, if (s.phone != null) s.phone!].join(' · ');
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: blue.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.storefront_outlined, color: blue),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800, color: navy, fontSize: 16)),
                    Text(
                      [
                        if (details.isNotEmpty) details,
                        '${s.productCount} ${s.productCount == 1 ? 'produto' : 'produtos'}',
                        '${s.purchaseCount} ${s.purchaseCount == 1 ? 'compra' : 'compras'}',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 12.5, height: 1.3),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: subtle),
            ],
          ),
          if (s.discounts.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final r in s.discounts) SavingsPill(ruleLabel(r))],
            ),
          ],
        ],
      ),
    );
  }
}

/// Cria ou edita um fornecedor (tela cheia), incluindo as regras de desconto.
/// Devolve o id do fornecedor salvo (ou null se cancelado/excluído).
class SupplierDialog extends StatefulWidget {
  final Supplier? supplier;
  const SupplierDialog({super.key, this.supplier});

  @override
  State<SupplierDialog> createState() => _SupplierDialogState();
}

class _SupplierDialogState extends State<SupplierDialog> {
  late final TextEditingController _name;
  late final TextEditingController _contact;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _notes;
  late List<DiscountRule> _rules;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final s = widget.supplier;
    _name = TextEditingController(text: s?.name ?? '');
    _contact = TextEditingController(text: s?.contact ?? '');
    _phone = TextEditingController(text: s?.phone ?? '');
    _email = TextEditingController(text: s?.email ?? '');
    _notes = TextEditingController(text: s?.notes ?? '');
    _rules = [...?s?.discounts];
  }

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _phone.dispose();
    _email.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _addRule(String kind) async {
    final rule = await showModalBottomSheet<DiscountRule>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RuleSheet(kind: kind, taken: _rules),
    );
    if (rule == null) return;
    setState(() {
      // Mesma forma de pagamento / mesma quantidade mínima: substitui a regra antiga.
      _rules.removeWhere((r) =>
          r.kind == rule.kind &&
          (rule.isVolume ? r.minQuantity == rule.minQuantity : r.paymentMethod == rule.paymentMethod));
      _rules.add(rule);
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showSnack(context, 'Informe o nome do fornecedor.');
      return;
    }
    setState(() => _saving = true);
    try {
      final db = AppDb.instance;
      final existing = widget.supplier;
      final int id;
      if (existing == null) {
        id = await db.addSupplier(
          name: name,
          contact: _contact.text,
          phone: _phone.text,
          email: _email.text,
          notes: _notes.text,
          discounts: _rules,
        );
      } else {
        id = existing.id;
        await db.updateSupplier(
          id,
          name: name,
          contact: _contact.text,
          phone: _phone.text,
          email: _email.text,
          notes: _notes.text,
          discounts: _rules,
        );
      }
      if (mounted) Navigator.pop(context, id);
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showSnack(context, e.message);
      }
    }
  }

  Future<void> _delete() async {
    final existing = widget.supplier;
    if (existing == null) return;
    final ok = await confirmDialog(
      context,
      title: 'Excluir fornecedor',
      message: 'Excluir "${existing.name}"?',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await AppDb.instance.deleteSupplier(existing.id);
      if (mounted) Navigator.pop(context);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message);
    }
  }

  Widget _ruleTile(DiscountRule r) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hairline),
      ),
      child: Row(
        children: [
          Icon(r.isVolume ? Icons.layers_outlined : Icons.payments_outlined, size: 20, color: blue),
          const SizedBox(width: 10),
          Expanded(
            child: Text(ruleLabel(r), style: const TextStyle(fontWeight: FontWeight.w700, color: navy)),
          ),
          IconButton(
            tooltip: 'Remover',
            icon: const Icon(Icons.close_rounded, size: 20, color: muted),
            onPressed: () => setState(() => _rules.remove(r)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.supplier != null;
    final volume = _rules.where((r) => r.isVolume).toList()
      ..sort((a, b) => (a.minQuantity ?? 0).compareTo(b.minQuantity ?? 0));
    final payment = _rules.where((r) => !r.isVolume).toList();

    return Dialog.fullscreen(
      backgroundColor: bg,
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          title: Text(editing ? 'Editar fornecedor' : 'Novo fornecedor'),
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.pop(context),
          ),
          actions: [
            if (editing)
              IconButton(
                tooltip: 'Excluir',
                onPressed: _saving ? null : _delete,
                icon: const Icon(Icons.delete_outline_rounded, color: upColor),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
          children: [
            AppCard(
              child: Column(
                children: [
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: fieldDecoration('Nome *', icon: Icons.storefront_outlined),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _contact,
                    textCapitalization: TextCapitalization.words,
                    decoration: fieldDecoration('Contato', icon: Icons.person_outline_rounded),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    decoration: fieldDecoration('Telefone / WhatsApp', icon: Icons.phone_outlined),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: fieldDecoration('E-mail', icon: Icons.mail_outline_rounded),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notes,
                    minLines: 2,
                    maxLines: 3,
                    decoration: fieldDecoration('Observações', icon: Icons.notes_rounded),
                  ),
                ],
              ),
            ),
            const SectionTitle(
              'Descontos deste fornecedor',
              subtitle: 'Entram automaticamente no custo real de cada compra',
            ),
            Text('Por quantidade',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(color: muted)),
            const SizedBox(height: 8),
            for (final r in volume) _ruleTile(r),
            OutlinedButton.icon(
              onPressed: () => _addRule(kDiscountVolume),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Desconto por quantidade'),
            ),
            const SizedBox(height: 18),
            Text('Por forma de pagamento',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(color: muted)),
            const SizedBox(height: 8),
            for (final r in payment) _ruleTile(r),
            OutlinedButton.icon(
              onPressed: () => _addRule(kDiscountPayment),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Desconto no pagamento'),
            ),
            const SizedBox(height: 10),
            const Text(
              'Quando valem os dois (ex.: 10% por quantidade e 5% no Pix), os descontos se combinam em cascata.',
              style: TextStyle(color: subtle, fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 28),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Salvando…' : 'Salvar fornecedor'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Folha para criar uma regra de desconto (por quantidade ou por pagamento).
class _RuleSheet extends StatefulWidget {
  final String kind;
  final List<DiscountRule> taken;
  const _RuleSheet({required this.kind, required this.taken});

  @override
  State<_RuleSheet> createState() => _RuleSheetState();
}

class _RuleSheetState extends State<_RuleSheet> {
  final _qty = TextEditingController();
  final _pct = TextEditingController();
  String? _method;
  String? _error;

  bool get _isVolume => widget.kind == kDiscountVolume;

  @override
  void dispose() {
    _qty.dispose();
    _pct.dispose();
    super.dispose();
  }

  void _submit() {
    final pct = parseDecimal(_pct.text);
    if (pct == null || pct <= 0 || pct >= 100) {
      setState(() => _error = 'Informe um desconto entre 0% e 100%.');
      return;
    }
    if (_isVolume) {
      final qty = parseDecimal(_qty.text);
      if (qty == null || qty <= 0) {
        setState(() => _error = 'Informe a quantidade mínima.');
        return;
      }
      Navigator.pop(context, DiscountRule.volume(minQuantity: qty, percent: pct));
    } else {
      if (_method == null) {
        setState(() => _error = 'Escolha a forma de pagamento.');
        return;
      }
      Navigator.pop(context, DiscountRule.payment(method: _method!, percent: pct));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _isVolume ? 'Desconto por quantidade' : 'Desconto no pagamento',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: navy),
            ),
            const SizedBox(height: 4),
            Text(
              _isVolume
                  ? 'Vale quando a compra chega a essa quantidade ou mais.'
                  : 'Vale quando a compra é paga dessa forma.',
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 16),
            if (_isVolume)
              TextField(
                controller: _qty,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: fieldDecoration('A partir de (unidades)', icon: Icons.layers_outlined),
              )
            else
              PaymentChips(selected: _method, onChanged: (v) => setState(() => _method = v)),
            const SizedBox(height: 12),
            TextField(
              controller: _pct,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: fieldDecoration('Desconto', icon: Icons.percent_rounded, suffixText: '%'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: upColor)),
              ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: _submit, child: const Text('Adicionar regra')),
            ),
          ],
        ),
      ),
    );
  }
}
