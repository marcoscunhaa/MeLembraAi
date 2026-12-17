import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/database.dart';
import '../data/models.dart';
import '../logic/image_signature.dart';
import '../logic/photo_capture.dart';
import 'common.dart';
import 'product_detail_page.dart';
import 'scan_page.dart';

/// Cadastro/edição de produto. Ao salvar, devolve o id do produto com Navigator.pop.
class ProductFormPage extends StatefulWidget {
  final Product? product;
  final String? initialBarcode;

  /// Foto já tirada (por exemplo na busca por foto) para pré-preencher o cadastro.
  final String? initialPhotoPath;

  const ProductFormPage({
    super.key,
    this.product,
    this.initialBarcode,
    this.initialPhotoPath,
  });

  @override
  State<ProductFormPage> createState() => _ProductFormPageState();
}

class _ProductFormPageState extends State<ProductFormPage> {
  final _name = TextEditingController();
  final _category = TextEditingController();
  final _barcode = TextEditingController();
  final _description = TextEditingController();

  String? _pickedPath;
  String? _existingFile;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      _name.text = p.name;
      _category.text = p.category ?? '';
      _barcode.text = p.barcode ?? '';
      _description.text = p.description ?? '';
      _existingFile = p.photoFile;
    }
    if (widget.initialBarcode != null) _barcode.text = widget.initialBarcode!;
    _pickedPath = widget.initialPhotoPath;
  }

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    _barcode.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final path = await PhotoCapture.pick(
        source,
        flow: PhotoFlow.form,
        productId: widget.product?.id,
      );
      if (path != null && mounted) setState(() => _pickedPath = path);
    } on PhotoException catch (e) {
      if (mounted) showSnack(context, e.message);
    }
  }

  Future<void> _scan() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const ScanPage()),
    );
    if (code == null || !mounted) return;
    setState(() => _barcode.text = code);

    final other = await AppDb.instance.productByBarcode(code);
    if (other == null || other.id == widget.product?.id || !mounted) return;
    final open = await confirmDialog(
      context,
      title: 'Código já cadastrado',
      message: 'O código $code já pertence a "${other.name}". Deseja abrir esse produto?',
      confirmLabel: 'Abrir produto',
    );
    if (open && mounted) {
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => ProductDetailPage(productId: other.id)),
      );
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showSnack(context, 'Informe o nome do produto.');
      return;
    }
    setState(() => _saving = true);
    // Foto copiada nesta tentativa: se o banco falhar, ela é apagada para não ficar órfã.
    String? newPhoto;
    try {
      final db = AppDb.instance;
      var photoFile = _existingFile;
      var signature = widget.product?.photoSignature;

      if (_pickedPath != null) {
        newPhoto = await db.savePhotoCopy(_pickedPath!);
        photoFile = newPhoto;
        final computed = await computeSignature(db.photoFile(newPhoto).path);
        signature = computed.isEmpty ? null : computed;
      }

      final int id;
      final existing = widget.product;
      if (existing == null) {
        id = await db.addProduct(
          name: name,
          category: _category.text,
          barcode: _barcode.text,
          description: _description.text,
          photoFile: photoFile,
          photoSignature: signature,
        );
      } else {
        id = existing.id;
        await db.updateProduct(
          id,
          name: name,
          category: _category.text,
          barcode: _barcode.text,
          description: _description.text,
          photoFile: photoFile,
          photoSignature: signature,
        );
      }
      if (!mounted) return;
      Navigator.pop(context, id);
    } on AppException catch (e) {
      if (newPhoto != null) await AppDb.instance.discardPhoto(newPhoto);
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      if (newPhoto != null) await AppDb.instance.discardPhoto(newPhoto);
      if (mounted) showSnack(context, 'Não foi possível salvar: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _photoPreview() {
    Widget placeholder() => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add_a_photo_outlined, size: 40, color: Colors.blueGrey.shade300),
              const SizedBox(height: 6),
              Text('Adicionar foto', style: TextStyle(color: Colors.blueGrey.shade500)),
            ],
          ),
        );

    final picked = _pickedPath;
    final existing = _existingFile;
    Widget child;
    if (picked != null) {
      child = Image.file(File(picked), fit: BoxFit.cover, errorBuilder: (c, e, s) => placeholder());
    } else if (existing != null) {
      child = Image.file(
        AppDb.instance.photoFile(existing),
        fit: BoxFit.cover,
        errorBuilder: (c, e, s) => placeholder(),
      );
    } else {
      child = placeholder();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 190,
        width: double.infinity,
        color: Colors.white,
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.product != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Editar produto' : 'Novo produto')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          _photoPreview(),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pick(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Câmera'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pick(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Galeria'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(
              'Dica: fotografe o produto de frente, sozinho e com fundo neutro. '
              'Isso melhora a busca por foto depois.',
              style: TextStyle(fontSize: 12.5, color: Colors.blueGrey.shade500),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Nome do produto *'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _category,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Categoria'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _barcode,
            decoration: InputDecoration(
              labelText: 'Código de barras',
              suffixIcon: IconButton(
                tooltip: 'Ler código',
                onPressed: _scan,
                icon: const Icon(Icons.qr_code_scanner),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Observações'),
          ),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check),
            label: Text(_saving ? 'Salvando...' : 'Salvar produto'),
          ),
        ],
      ),
    );
  }
}
