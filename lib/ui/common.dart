import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../logic/discounts.dart';
import '../logic/margin.dart';

/// Faz a tela recarregar sozinha sempre que o banco muda (qualquer tela pode gravar dados).
mixin DbAutoRefresh<T extends StatefulWidget> on State<T> {
  Future<void> reload();

  @override
  void initState() {
    super.initState();
    AppDb.instance.addListener(_onDbChanged);
    reload();
  }

  @override
  void dispose() {
    AppDb.instance.removeListener(_onDbChanged);
    super.dispose();
  }

  void _onDbChanged() {
    reload();
  }
}

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirmar',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancelar', style: TextStyle(color: muted)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(
            confirmLabel,
            style: destructive ? const TextStyle(color: upColor) : null,
          ),
        ),
      ],
    ),
  );
  return result ?? false;
}

// -----------------------------------------------------------------------------
// Estrutura de tela
// -----------------------------------------------------------------------------

/// Cabeçalho grande das abas principais (no lugar da AppBar).
class ScreenHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  const ScreenHeader({super.key, required this.title, this.subtitle, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    color: navy,
                    letterSpacing: -0.9,
                    height: 1.05,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(subtitle!, style: const TextStyle(fontSize: 13.5, color: muted)),
                  ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// Botão redondo e discreto para a barra de cabeçalho.
class HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  const HeaderIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(side: BorderSide(color: hairline)),
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: Icon(icon, size: 21, color: navy),
        ),
      ),
    );
  }
}

/// Campo de busca arredondado das listas.
class SearchBox extends StatelessWidget {
  final String hint;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;
  const SearchBox({super.key, required this.hint, required this.onChanged, this.controller});

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search_rounded, color: subtle),
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const SectionTitle(this.title, {super.key, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 26, bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: navy,
                    letterSpacing: -0.3,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!, style: const TextStyle(fontSize: 12.5, color: muted)),
                  ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Cartão branco com contorno fino. Com [onTap] vira um cartão tocável.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return Material(
      color: color ?? Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: const BorderSide(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: navy.withValues(alpha: 0.06),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: navy.withValues(alpha: 0.55)),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: navy),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: muted, height: 1.4),
          ),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  final String label;
  final String value;
  final String? caption;
  final Color? valueColor;
  final IconData? icon;
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.valueColor,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: subtle),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, color: muted, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: numberStyle(22, color: valueColor ?? navy)),
          ),
          if (caption != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                caption!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: subtle, height: 1.3),
              ),
            ),
        ],
      ),
    );
  }
}

/// Cards em duas colunas que se ajustam à altura do conteúdo.
class StatGrid extends StatelessWidget {
  final List<Widget> children;
  const StatGrid({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = (box.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final c in children) SizedBox(width: width, child: c)],
        );
      },
    );
  }
}

class ProductThumb extends StatelessWidget {
  final String? photoFile;
  final double size;
  const ProductThumb({super.key, required this.photoFile, this.size = 56});

  @override
  Widget build(BuildContext context) {
    final name = photoFile;
    final placeholder = Center(
      child: Icon(Icons.inventory_2_outlined, color: subtle, size: size * 0.42),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.26),
      child: Container(
        width: size,
        height: size,
        color: bg,
        child: name == null
            ? placeholder
            : Image.file(
                AppDb.instance.photoFile(name),
                fit: BoxFit.cover,
                cacheWidth: (size * 3).round(),
                errorBuilder: (context, error, stack) => placeholder,
              ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Selos
// -----------------------------------------------------------------------------

/// Pílula de cor suave com ícone opcional.
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const Pill({super.key, required this.text, this.color = blue, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: color,
                fontFeatures: kTabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Variação de preço: vermelho quando subiu, verde quando caiu.
class ChangeChip extends StatelessWidget {
  final double pct;
  const ChangeChip({super.key, required this.pct});

  @override
  Widget build(BuildContext context) {
    final flat = pct.abs() < 0.05;
    final color = flat ? muted : (pct > 0 ? upColor : downColor);
    final icon = flat
        ? Icons.drag_handle_rounded
        : (pct > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded);
    return Pill(text: formatPercent(pct), color: color, icon: icon);
  }
}

/// Selo informativo (ex.: "Mudou de fornecedor").
class InfoBadge extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;
  const InfoBadge({super.key, required this.icon, required this.text, this.color = blue});

  @override
  Widget build(BuildContext context) => Pill(text: text, color: color, icon: icon);
}

/// Margem de lucro colorida pela meta do usuário (verde, âmbar ou vermelho).
class MarginPill extends StatelessWidget {
  final double margin;
  final double target;
  const MarginPill({super.key, required this.margin, required this.target});

  @override
  Widget build(BuildContext context) {
    final color = marginColor(margin, target);
    return Pill(
      text: 'Margem ${formatPlainPercent(margin)}',
      color: color,
      icon: Icons.trending_up_rounded,
    );
  }
}

Color marginColor(double margin, double target) {
  switch (marginLevel(margin, target)) {
    case MarginLevel.good:
      return downColor;
    case MarginLevel.warn:
      return warnColor;
    case MarginLevel.bad:
      return upColor;
  }
}

/// Selo dourado de economia ("Economizou R$ 12,00").
class SavingsPill extends StatelessWidget {
  final String text;
  const SavingsPill(this.text, {super.key});

  @override
  Widget build(BuildContext context) =>
      Pill(text: text, color: const Color(0xFFB7791F), icon: Icons.local_offer_outlined);
}

// -----------------------------------------------------------------------------
// Entradas
// -----------------------------------------------------------------------------

/// Escolha da forma de pagamento em chips. Tocar de novo no selecionado desmarca.
class PaymentChips extends StatelessWidget {
  final String? selected;
  final ValueChanged<String?> onChanged;

  /// Chaves com desconto cadastrado no fornecedor: ganham um destaque.
  final Map<String, double> discounts;
  const PaymentChips({
    super.key,
    required this.selected,
    required this.onChanged,
    this.discounts = const {},
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final entry in kPaymentLabels.entries)
          _chip(entry.key, entry.value, discounts[entry.key]),
      ],
    );
  }

  Widget _chip(String key, String label, double? discount) {
    final on = selected == key;
    return GestureDetector(
      onTap: () => onChanged(on ? null : key),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: on ? navy : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? navy : const Color(0xFFD5DAE8)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: on ? Colors.white : navy,
              ),
            ),
            if (discount != null) ...[
              const SizedBox(width: 6),
              Text(
                '−${formatPlainPercent(discount)}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: on ? gold : const Color(0xFFB7791F),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Campo que parece um input, mas abre uma lista pesquisável.
class PickerField extends StatelessWidget {
  final String label;
  final String? valueText;
  final VoidCallback onTap;
  const PickerField({
    super.key,
    required this.label,
    required this.valueText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: InputDecorator(
        isEmpty: valueText == null,
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.expand_more_rounded, color: subtle),
        ),
        child: Text(valueText ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

Future<T?> pickFromList<T>(
  BuildContext context, {
  required String title,
  required List<T> items,
  required String Function(T) labelOf,
  String? Function(T)? subtitleOf,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _PickerSheet<T>(
      title: title,
      items: items,
      labelOf: labelOf,
      subtitleOf: subtitleOf,
    ),
  );
}

class _PickerSheet<T> extends StatefulWidget {
  final String title;
  final List<T> items;
  final String Function(T) labelOf;
  final String? Function(T)? subtitleOf;
  const _PickerSheet({
    required this.title,
    required this.items,
    required this.labelOf,
    this.subtitleOf,
  });

  @override
  State<_PickerSheet<T>> createState() => _PickerSheetState<T>();
}

class _PickerSheetState<T> extends State<_PickerSheet<T>> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.items
        : widget.items.where((e) => widget.labelOf(e).toLowerCase().contains(q)).toList();
    final height = MediaQuery.of(context).size.height * 0.7;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: navy,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SearchBox(hint: 'Pesquisar', onChanged: (v) => setState(() => _query = v)),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(child: Text('Nada encontrado.', style: TextStyle(color: muted)))
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (ctx, i) {
                        final item = filtered[i];
                        final sub = widget.subtitleOf?.call(item);
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                          title: Text(
                            widget.labelOf(item),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: sub == null ? null : Text(sub),
                          onTap: () => Navigator.pop(ctx, item),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
