import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/models.dart';
import '../logic/image_signature.dart';
import '../logic/photo_capture.dart';
import '../logic/supplier_match.dart';
import 'common.dart';
import 'form_style.dart';
import 'product_detail_page.dart';
import 'scan_page.dart';

/// Cadastro/edição de produto, já com o fornecedor (nome + contato opcional).
/// Ao salvar, devolve o id do produto com Navigator.pop.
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
  final _supplierName = TextEditingController();
  final _supplierContact = TextEditingController();
  final _salePrice = TextEditingController();
  final _nameFocus = FocusNode();
  final _supplierFocus = FocusNode();

  List<Supplier> _suppliers = const [];
  String? _pickedPath;
  String? _existingFile;
  String? _nameError;
  String? _supplierError;
  bool _saving = false;

  bool get _editing => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      _name.text = p.name;
      _category.text = p.category ?? '';
      _barcode.text = p.barcode ?? '';
      _description.text = p.description ?? '';
      _supplierName.text = p.supplierName ?? '';
      _supplierContact.text = p.supplierContact ?? '';
      _existingFile = p.photoFile;
      if (p.salePrice != null) {
        _salePrice.text = p.salePrice!.toStringAsFixed(2).replaceAll('.', ',');
      }
    }
    if (widget.initialBarcode != null) _barcode.text = widget.initialBarcode!;
    _pickedPath = widget.initialPhotoPath;

    // Some o aviso de erro assim que o campo é corrigido.
    _name.addListener(() {
      if (_nameError != null && _name.text.trim().isNotEmpty) setState(() => _nameError = null);
    });
    _supplierName.addListener(() {
      if (_supplierError != null && _supplierName.text.trim().isNotEmpty) {
        setState(() => _supplierError = null);
      }
    });
    _loadSuppliers();
  }

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    _barcode.dispose();
    _description.dispose();
    _supplierName.dispose();
    _supplierContact.dispose();
    _salePrice.dispose();
    _nameFocus.dispose();
    _supplierFocus.dispose();
    super.dispose();
  }

  Future<void> _loadSuppliers() async {
    final list = await AppDb.instance.suppliers();
    if (mounted) setState(() => _suppliers = list);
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

  /// Ao escolher um fornecedor da lista, o contato dele já vem preenchido.
  void _onSupplierSelected(Supplier supplier) {
    _supplierContact.text = supplier.contact ?? '';
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final supplierName = _supplierName.text.trim();

    final nameError = name.isEmpty ? 'Informe o nome do produto.' : null;
    // Produto novo precisa de fornecedor; ao editar, deixar em branco remove o vínculo.
    final supplierError =
        (!_editing && supplierName.isEmpty) ? 'Informe o fornecedor deste produto.' : null;
    if (nameError != null || supplierError != null) {
      setState(() {
        _nameError = nameError;
        _supplierError = supplierError;
      });
      (nameError != null ? _nameFocus : _supplierFocus).requestFocus();
      return;
    }

    final saleText = _salePrice.text.trim();
    final sale = saleText.isEmpty ? null : parseDecimal(saleText);
    if (saleText.isNotEmpty && (sale == null || sale <= 0)) {
      showSnack(context, 'Preço de venda inválido.');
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
          supplierName: supplierName,
          supplierContact: _supplierContact.text,
          salePrice: sale,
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
          supplierName: supplierName,
          supplierContact: _supplierContact.text,
          salePrice: sale,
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

  // ---------------------------------------------------------------------------
  // Visual
  // ---------------------------------------------------------------------------

  InputDecoration _decoration(
    String label, {
    IconData? icon,
    String? hint,
    String? error,
    Widget? suffix,
  }) =>
      fieldDecoration(label, icon: icon, hint: hint, error: error, suffix: suffix);

  Widget _photoHero() {
    final picked = _pickedPath;
    final existing = _existingFile;

    Widget? image;
    if (picked != null) {
      image = SizedBox.expand(
        key: ValueKey(picked),
        child: Image.file(File(picked), fit: BoxFit.cover, errorBuilder: (c, e, s) => _emptyPhoto()),
      );
    } else if (existing != null) {
      image = SizedBox.expand(
        key: ValueKey('existing-$existing'),
        child: Image.file(
          AppDb.instance.photoFile(existing),
          fit: BoxFit.cover,
          errorBuilder: (c, e, s) => _emptyPhoto(),
        ),
      );
    }

    return Container(
      height: 220,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(color: navy.withValues(alpha: 0.08), blurRadius: 24, offset: const Offset(0, 10)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              child: image ?? _emptyPhoto(),
            ),
            if (image != null)
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00101B35), Color(0x99101B35)],
                    stops: [0.45, 1],
                  ),
                ),
              ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 14,
              child: Row(
                children: [
                  Expanded(
                    child: _PhotoPill(
                      icon: Icons.photo_camera_outlined,
                      label: 'Câmera',
                      onTap: () => _pick(ImageSource.camera),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PhotoPill(
                      icon: Icons.photo_library_outlined,
                      label: 'Galeria',
                      onTap: () => _pick(ImageSource.gallery),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyPhoto() {
    return SizedBox.expand(
      key: const ValueKey('empty-photo'),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.white, Color(0xFFE6ECFA)],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 62),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: blue.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.add_a_photo_outlined, color: blue, size: 26),
              ),
              const SizedBox(height: 10),
              const Text(
                'Foto do produto',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: navy),
              ),
              const SizedBox(height: 3),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 30),
                child: Text(
                  'De frente, sozinho e com fundo neutro melhora a busca por foto.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5, color: subtle),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Aviso animado embaixo do nome do fornecedor: já existe (reaproveita) ou será criado.
  Widget _supplierStatus() {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _supplierName,
      builder: (context, value, _) {
        final typed = value.text.trim();
        Widget? badge;
        String badgeKey = 'none';
        if (typed.isNotEmpty) {
          final match = findSupplierByName(_suppliers, typed);
          if (match != null) {
            badgeKey = 'match-${match.id}';
            badge = InfoBadge(
              icon: Icons.verified_outlined,
              text: _knownSupplierLabel(match),
              color: downColor,
            );
          } else {
            badgeKey = 'new';
            badge = const InfoBadge(
              icon: Icons.add_circle_outline,
              text: 'Novo fornecedor, será cadastrado ao salvar',
            );
          }
        }
        return AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topLeft,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: badge == null
                ? SizedBox(key: ValueKey(badgeKey), width: double.infinity)
                : Padding(
                    key: ValueKey(badgeKey),
                    padding: const EdgeInsets.only(top: 10),
                    child: Align(alignment: Alignment.centerLeft, child: badge),
                  ),
          ),
        );
      },
    );
  }

  String _knownSupplierLabel(Supplier s) {
    if (s.purchaseCount > 0) {
      return 'Fornecedor cadastrado • ${s.purchaseCount} ${s.purchaseCount == 1 ? 'compra' : 'compras'}';
    }
    if (s.productCount > 0) {
      return 'Fornecedor cadastrado • ${s.productCount} ${s.productCount == 1 ? 'produto' : 'produtos'}';
    }
    return 'Fornecedor já cadastrado';
  }

  Widget _supplierNameField() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return RawAutocomplete<Supplier>(
          textEditingController: _supplierName,
          focusNode: _supplierFocus,
          displayStringForOption: (s) => s.name,
          optionsBuilder: (value) => suggestSuppliers(_suppliers, value.text),
          onSelected: _onSupplierSelected,
          fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
            return TextField(
              controller: controller,
              focusNode: focusNode,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              // Enter só passa para o próximo campo: nunca escolhe uma sugestão sem você tocar.
              onSubmitted: (_) => FocusScope.of(context).nextFocus(),
              decoration: _decoration(
                _editing ? 'Nome do fornecedor' : 'Nome do fornecedor *',
                icon: Icons.storefront_outlined,
                error: _supplierError,
              ),
            );
          },
          optionsViewBuilder: (context, onSelected, options) =>
              _supplierOptions(onSelected, options, width),
        );
      },
    );
  }

  Widget _supplierOptions(
    AutocompleteOnSelected<Supplier> onSelected,
    Iterable<Supplier> options,
    double width,
  ) {
    final list = options.toList();
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Material(
          elevation: 8,
          shadowColor: navy.withValues(alpha: 0.30),
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: 240, maxWidth: width),
            child: SizedBox(
              width: width,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 6),
                shrinkWrap: true,
                itemCount: list.length,
                separatorBuilder: (_, _) => const Divider(height: 1, indent: 58, color: bg),
                itemBuilder: (context, i) {
                  final s = list[i];
                  return InkWell(
                    onTap: () => onSelected(s),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        children: [
                          const CircleAvatar(
                            radius: 16,
                            backgroundColor: bg,
                            child: Icon(Icons.storefront_outlined, size: 17, color: blue),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, color: navy),
                                ),
                                if (s.contact != null)
                                  Text(
                                    s.contact!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12, color: subtle),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _saveBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(color: navy.withValues(alpha: 0.07), blurRadius: 16, offset: const Offset(0, -4)),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          child: SizedBox(
            height: 54,
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _save,
              style: FilledButton.styleFrom(
                backgroundColor: blue,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.check_rounded),
              label: Text(_saving ? 'Salvando...' : (_editing ? 'Salvar alterações' : 'Salvar produto')),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _editing ? 'Editar produto' : 'Novo produto',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      bottomNavigationBar: _saveBar(),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
        children: [
          _Reveal(index: 0, child: _photoHero()),
          const SizedBox(height: 16),
          _Reveal(
            index: 1,
            child: _FormSection(
              icon: Icons.inventory_2_outlined,
              title: 'Produto',
              caption: 'Como ele aparece na sua lista',
              children: [
                TextField(
                  controller: _name,
                  focusNode: _nameFocus,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration(
                    'Nome do produto *',
                    icon: Icons.sell_outlined,
                    error: _nameError,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _category,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration('Categoria', icon: Icons.category_outlined),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _barcode,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration(
                    'Código de barras',
                    icon: Icons.qr_code_2_rounded,
                    suffix: IconButton(
                      tooltip: 'Ler código',
                      onPressed: _scan,
                      icon: const Icon(Icons.qr_code_scanner),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _Reveal(
            index: 2,
            child: _FormSection(
              icon: Icons.storefront_outlined,
              title: 'Fornecedor',
              caption: 'De quem você compra este produto',
              children: [
                _supplierNameField(),
                _supplierStatus(),
                const SizedBox(height: 12),
                TextField(
                  controller: _supplierContact,
                  textInputAction: TextInputAction.next,
                  decoration: _decoration(
                    'Contato (opcional)',
                    icon: Icons.contact_phone_outlined,
                    hint: 'Telefone, WhatsApp ou nome',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _Reveal(
            index: 3,
            child: _FormSection(
              icon: Icons.sell_outlined,
              title: 'Venda',
              caption: 'Para calcular sua margem de lucro',
              children: [
                TextField(
                  controller: _salePrice,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  decoration: _decoration('Preço de venda', icon: Icons.attach_money_rounded)
                      .copyWith(prefixText: 'R\$ '),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _Reveal(
            index: 4,
            child: _FormSection(
              icon: Icons.notes_outlined,
              title: 'Observações',
              caption: 'Opcional',
              children: [
                TextField(
                  controller: _description,
                  minLines: 3,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: _decoration('Anotações sobre o produto'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Cartão de uma seção do formulário: ícone, título, legenda e os campos.
class _FormSection extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? caption;
  final List<Widget> children;

  const _FormSection({
    required this.icon,
    required this.title,
    required this.children,
    this.caption,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(color: navy.withValues(alpha: 0.05), blurRadius: 18, offset: const Offset(0, 6)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: blue.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 19, color: blue),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: navy),
                    ),
                    if (caption != null)
                      Text(
                        caption!,
                        style: const TextStyle(fontSize: 12.5, color: subtle),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }
}

/// Botão em pílula sobre a foto (câmera / galeria).
class _PhotoPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _PhotoPill({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.95),
      elevation: 1.5,
      shadowColor: navy.withValues(alpha: 0.25),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: hairline),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          height: 42,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: navy),
              const SizedBox(width: 7),
              Text(
                label,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: navy),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Entrada suave (fade + subida) das seções quando a tela abre.
class _Reveal extends StatelessWidget {
  final int index;
  final Widget child;
  const _Reveal({required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 360 + index * 90),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: child),
      ),
      child: child,
    );
  }
}
