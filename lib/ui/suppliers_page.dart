import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import 'common.dart';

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
      builder: (_) => SupplierDialog(supplier: supplier),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Fornecedores',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: navy),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _open(),
                icon: const Icon(Icons.add),
                label: const Text('Novo'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: !_loaded
                ? const Center(child: CircularProgressIndicator())
                : _suppliers.isEmpty
                    ? const Center(
                        child: EmptyState(
                          icon: Icons.storefront_outlined,
                          title: 'Nenhum fornecedor',
                          message: 'Cadastre os fornecedores de quem você compra para comparar preços.',
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: reload,
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 100),
                          itemCount: _suppliers.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, i) {
                            final s = _suppliers[i];
                            final details = [
                              if (s.contact != null) s.contact!,
                              if (s.phone != null) s.phone!,
                            ].join(' • ');
                            return Card(
                              child: ListTile(
                                onTap: () => _open(s),
                                leading: const CircleAvatar(
                                  backgroundColor: bg,
                                  child: Icon(Icons.storefront_outlined, color: blue),
                                ),
                                title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                                subtitle: Text(
                                  [
                                    if (details.isNotEmpty) details,
                                    [
                                      '${s.productCount} ${s.productCount == 1 ? 'produto' : 'produtos'}',
                                      '${s.purchaseCount} ${s.purchaseCount == 1 ? 'compra' : 'compras'}',
                                    ].join(' • '),
                                  ].join('\n'),
                                ),
                                isThreeLine: details.isNotEmpty,
                                trailing: const Icon(Icons.edit_outlined),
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

/// Cria ou edita um fornecedor. Devolve o id do fornecedor salvo (ou null se cancelado/excluído).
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

  @override
  Widget build(BuildContext context) {
    final editing = widget.supplier != null;
    return AlertDialog(
      title: Text(editing ? 'Editar fornecedor' : 'Novo fornecedor'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nome *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _contact,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Contato'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Telefone / WhatsApp'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-mail'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notes,
              minLines: 2,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Observações'),
            ),
          ],
        ),
      ),
      actions: [
        if (editing)
          TextButton(
            onPressed: _saving ? null : _delete,
            child: const Text('Excluir', style: TextStyle(color: upColor)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _saving ? null : _save, child: const Text('Salvar')),
      ],
    );
  }
}
