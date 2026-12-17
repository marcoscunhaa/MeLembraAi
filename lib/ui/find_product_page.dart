import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../logic/image_signature.dart';
import '../logic/photo_capture.dart';
import 'common.dart';
import 'product_detail_page.dart';
import 'product_form_page.dart';
import 'scan_page.dart';

/// Fluxo rápido da loja: lê o código de barras ou fotografa o produto
/// e abre o histórico de preços dele.
class FindProductPage extends StatefulWidget {
  /// Foto recuperada depois que o Android destruiu o app durante a captura.
  /// Quando informada, a análise começa assim que a tela abre.
  final String? initialPhotoPath;

  const FindProductPage({super.key, this.initialPhotoPath});

  @override
  State<FindProductPage> createState() => _FindProductPageState();
}

class _FindProductPageState extends State<FindProductPage> {
  bool _busy = false;
  String? _photoPath;
  List<ProductMatch>? _matches;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPhotoPath;
    if (initial != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _analyze(initial);
      });
    }
  }

  Future<void> _openProduct(int id) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ProductDetailPage(productId: id)),
    );
  }

  Future<void> _byBarcode() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const ScanPage()),
    );
    if (code == null || !mounted) return;

    final product = await AppDb.instance.productByBarcode(code);
    if (!mounted) return;
    if (product != null) {
      await _openProduct(product.id);
      return;
    }

    final create = await confirmDialog(
      context,
      title: 'Produto não cadastrado',
      message: 'O código $code ainda não está cadastrado. Deseja cadastrar agora?',
      confirmLabel: 'Cadastrar',
    );
    if (!create || !mounted) return;
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => ProductFormPage(initialBarcode: code)),
    );
    if (id != null && mounted) await _openProduct(id);
  }

  Future<void> _byPhoto(ImageSource source) async {
    if (_busy) return;
    setState(() => _busy = true);

    String? path;
    try {
      path = await PhotoCapture.pick(source, flow: PhotoFlow.find, maxWidth: 1024);
    } on PhotoException catch (e) {
      if (mounted) showSnack(context, e.message);
    }

    if (path == null || !mounted) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    await _analyze(path);
  }

  Future<void> _analyze(String path) async {
    setState(() {
      _busy = true;
      _photoPath = path;
      _matches = null;
    });
    try {
      final signature = await computeSignature(path);
      if (signature.isEmpty) {
        if (mounted) showSnack(context, 'Não foi possível ler esta imagem. Tente outra foto.');
        return;
      }
      final products = await AppDb.instance.products();
      final matches = rankProducts(signature, products);
      if (mounted) setState(() => _matches = matches);
    } catch (e) {
      if (mounted) showSnack(context, 'Não foi possível analisar a foto: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _registerNew() async {
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => ProductFormPage(initialPhotoPath: _photoPath)),
    );
    if (id != null && mounted) await _openProduct(id);
  }

  Widget _bigButton({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: _busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: blue.withValues(alpha: 0.12),
                child: Icon(icon, color: blue),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: navy)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(color: Colors.blueGrey.shade600)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matches;
    return Scaffold(
      appBar: AppBar(title: const Text('Buscar produto')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          _bigButton(
            icon: Icons.qr_code_scanner,
            title: 'Ler código de barras',
            subtitle: 'O jeito mais preciso de achar o produto',
            onTap: _byBarcode,
          ),
          const SizedBox(height: 10),
          _bigButton(
            icon: Icons.photo_camera_outlined,
            title: 'Fotografar o produto',
            subtitle: 'Compara com as fotos já cadastradas',
            onTap: () => _byPhoto(ImageSource.camera),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _byPhoto(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Escolher foto da galeria'),
          ),
          if (_photoPath != null) ...[
            const SectionTitle('Foto enviada'),
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Image.file(
                File(_photoPath!),
                height: 180,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (c, e, s) => const SizedBox(height: 60),
              ),
            ),
          ],
          if (_busy)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (matches != null) ...[
            SectionTitle(
              matches.isEmpty ? 'Nenhum candidato' : 'Será que é um destes?',
              subtitle: matches.isEmpty
                  ? 'Ainda não há produtos cadastrados com foto.'
                  : 'Toque no produto certo para ver o histórico de preços.',
            ),
            for (final m in matches) ...[
              Card(
                child: ListTile(
                  onTap: () => _openProduct(m.product.id),
                  contentPadding: const EdgeInsets.all(10),
                  leading: ProductThumb(photoFile: m.product.photoFile),
                  title: Text(m.product.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    m.product.lastPrice == null
                        ? m.label
                        : '${m.label} • último preço ${money.format(m.product.lastPrice)}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                ),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: _registerNew,
              icon: const Icon(Icons.add),
              label: const Text('Não é nenhum desses: cadastrar produto novo'),
            ),
          ],
        ],
      ),
    );
  }
}
