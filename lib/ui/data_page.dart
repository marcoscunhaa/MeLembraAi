import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:share_plus/share_plus.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import 'common.dart';

/// Backup: situação do data.sql, exportação e importação.
class DataPage extends StatefulWidget {
  const DataPage({super.key});

  @override
  State<DataPage> createState() => _DataPageState();
}

class _DataPageState extends State<DataPage> with DbAutoRefresh<DataPage> {
  int _suppliers = 0;
  int _products = 0;
  int _purchases = 0;
  int? _sqlBytes;
  bool _busy = false;

  @override
  Future<void> reload() async {
    final db = AppDb.instance;
    final suppliers = await db.count('suppliers');
    final products = await db.count('products');
    final purchases = await db.count('purchases');
    int? bytes;
    final file = File(db.sqlPath);
    if (await file.exists()) bytes = await file.length();
    if (!mounted) return;
    setState(() {
      _suppliers = suppliers;
      _products = products;
      _purchases = purchases;
      _sqlBytes = bytes;
    });
  }

  Future<void> _refreshNow() async {
    setState(() => _busy = true);
    await AppDb.instance.exportSql();
    await reload();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _share() async {
    final db = AppDb.instance;
    setState(() => _busy = true);
    try {
      await db.exportSql();
      await SharePlus.instance.share(
        ShareParams(files: [XFile(db.sqlPath)], text: 'Backup Me Lembra Aí (data.sql)'),
      );
    } catch (e) {
      if (mounted) showSnack(context, 'Não foi possível exportar: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.any, allowMultiple: false);
    final path = picked?.files.single.path;
    if (path == null || !mounted) return;

    final String text;
    try {
      text = await File(path).readAsString();
    } catch (_) {
      if (mounted) showSnack(context, 'Não consegui ler esse arquivo. Escolha o data.sql exportado pelo app.');
      return;
    }
    if (!mounted) return;

    final hasData = _suppliers + _products + _purchases > 0;
    final ok = await confirmDialog(
      context,
      title: 'Importar backup?',
      message: hasData
          ? 'Todos os dados atuais ($_products produtos, $_suppliers fornecedores, '
              '$_purchases compras) serão substituídos pelo conteúdo do arquivo. '
              'Uma cópia dos dados atuais fica guardada como segurança.'
          : 'Os dados do arquivo serão carregados no app.',
      confirmLabel: 'Importar',
      destructive: hasData,
    );
    if (!ok || !mounted) return;

    setState(() => _busy = true);
    try {
      final count = await AppDb.instance.importBackup(text);
      await reload();
      if (mounted) showSnack(context, 'Backup importado: $count registros.');
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      if (mounted) showSnack(context, 'Não foi possível importar: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = AppDb.instance;
    final at = db.lastBackupAt;
    final error = db.lastBackupError;
    final kb = _sqlBytes == null ? null : (_sqlBytes! / 1024).toStringAsFixed(1).replaceAll('.', ',');

    return Scaffold(
      appBar: AppBar(title: const Text('Dados e backup')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
        children: [
          StatGrid(
            children: [
              StatCard(label: 'Produtos', value: '$_products', icon: Icons.inventory_2_outlined),
              StatCard(label: 'Fornecedores', value: '$_suppliers', icon: Icons.storefront_outlined),
              StatCard(label: 'Compras', value: '$_purchases', icon: Icons.receipt_long_outlined),
              StatCard(
                label: 'Arquivo',
                value: kb == null ? '—' : '$kb KB',
                icon: Icons.description_outlined,
              ),
            ],
          ),
          const SizedBox(height: 16),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      error == null ? Icons.check_circle_rounded : Icons.error_rounded,
                      color: error == null ? downColor : upColor,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        at == null
                            ? 'Backup automático ativo'
                            : 'Atualizado em ${dateFmt.format(at)} '
                                '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
                        style: const TextStyle(fontWeight: FontWeight.w800, color: navy),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'O app reescreve o arquivo data.sql a cada alteração. '
                  'Se o banco estiver vazio ao abrir, os dados voltam a partir dele.',
                  style: TextStyle(color: muted, height: 1.4),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('Erro no último backup: $error', style: const TextStyle(color: upColor)),
                  ),
              ],
            ),
          ),
          const SectionTitle('Exportar', subtitle: 'Guarde uma cópia no Drive, WhatsApp ou e-mail'),
          FilledButton.icon(
            onPressed: _busy ? null : _share,
            icon: const Icon(Icons.ios_share_rounded),
            label: const Text('Exportar backup'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _refreshNow,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Atualizar arquivo agora'),
          ),
          const SectionTitle('Importar', subtitle: 'Trocou de celular ou perdeu os dados?'),
          OutlinedButton.icon(
            onPressed: _busy ? null : _import,
            icon: const Icon(Icons.file_open_outlined),
            label: const Text('Importar backup (data.sql)'),
          ),
          const SizedBox(height: 10),
          const Text(
            'A importação substitui todos os dados do app pelo arquivo escolhido, em uma única operação: '
            'se algo estiver errado no arquivo, nada é alterado.',
            style: TextStyle(color: subtle, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 20),
          const Text(
            'As fotos ficam na pasta interna do app e não entram no backup (só o nome de cada arquivo). '
            'Para não perdê-las ao trocar de celular, mantenha o backup automático do Android ativado.',
            style: TextStyle(color: subtle, fontSize: 12.5, height: 1.4),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}
