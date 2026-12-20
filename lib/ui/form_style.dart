import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Visual de campo de texto usado nos formulários: fundo suave, cantos arredondados
/// e destaque azul no foco.
InputDecoration fieldDecoration(
  String label, {
  IconData? icon,
  String? hint,
  String? error,
  Widget? suffix,
  String? prefixText,
  String? suffixText,
  String? helper,
}) {
  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: error,
    helperText: helper,
    helperMaxLines: 2,
    prefixText: prefixText,
    suffixText: suffixText,
    filled: true,
    fillColor: bg,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    border: border(Colors.transparent),
    enabledBorder: border(Colors.transparent),
    focusedBorder: border(blue, 1.6),
    errorBorder: border(upColor, 1.2),
    focusedErrorBorder: border(upColor, 1.6),
    labelStyle: const TextStyle(color: muted),
    floatingLabelStyle: const TextStyle(color: blue, fontWeight: FontWeight.w700),
    hintStyle: const TextStyle(color: subtle),
    helperStyle: const TextStyle(color: muted, fontSize: 12),
    prefixIcon: icon == null ? null : Icon(icon, size: 21),
    prefixIconColor: WidgetStateColor.resolveWith(
      (states) => states.contains(WidgetState.focused) ? blue : subtle,
    ),
    suffixIcon: suffix,
  );
}
