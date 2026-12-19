import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:share_plus/share_plus.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import 'common.dart';

/// Situação do data.sql e exportação do arquivo.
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
      if (mounted) showSnack(context, 'Não foi possível compartilhar: $e');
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
        padding: const EdgeInsets.all(18),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'data.sql',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: navy),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'O app reescreve este arquivo inteiro a cada alteração (produto, fornecedor ou compra). '
                    'Se o banco estiver vazio ao abrir o app, os dados são restaurados a partir dele.',
                    style: TextStyle(color: Colors.blueGrey.shade600),
                  ),
                  const SizedBox(height: 12),
                  Text('Fornecedores: $_suppliers • Produtos: $_products • Compras: $_purchases'),
                  const SizedBox(height: 4),
                  Text(
                    at == null
                        ? 'Ainda não atualizado nesta sessão.'
                        : 'Última atualização: ${dateFmt.format(at)} '
                            '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}'
                            '${kb == null ? '' : ' • $kb KB'}',
                    style: TextStyle(color: Colors.blueGrey.shade600),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('Erro no último backup: $error', style: const TextStyle(color: upColor)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _busy ? null : _share,
            icon: const Icon(Icons.ios_share),
            label: const Text('Exportar data.sql'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _refreshNow,
            icon: const Icon(Icons.refresh),
            label: const Text('Atualizar arquivo agora'),
          ),
          const SizedBox(height: 18),
          Text(
            'As fotos ficam na pasta interna do app e não entram no data.sql (apenas o nome de cada arquivo). '
            'Para não perder fotos ao trocar de celular, mantenha o backup automático do Android ativado.',
            style: TextStyle(fontSize: 12.5, color: Colors.blueGrey.shade500),
          ),
        ],
      ),
    );
  }
}
