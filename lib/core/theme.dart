import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// Tinta principal: textos fortes, botões e superfícies escuras.
const Color navy = Color(0xFF0E1A3A);

/// Azul de ação (links, foco, gráficos).
const Color blue = Color(0xFF3157D5);

/// Rosa da marca (o "Aí" do logotipo). Usado com parcimônia.
const Color pink = Color(0xFFE8267D);

/// Dourado de destaque (economia, detalhes sobre fundo escuro).
const Color gold = Color(0xFFFFC857);

/// Fundo das telas.
const Color bg = Color(0xFFF5F6FA);

/// Fio fino de contorno dos cartões.
const Color hairline = Color(0xFFE6E9F2);

/// Texto secundário.
const Color muted = Color(0xFF66718C);

/// Texto terciário e ícones discretos.
const Color subtle = Color(0xFF9AA3B8);

/// Preço subiu (ruim para quem compra) ou margem ruim.
const Color upColor = Color(0xFFD6453D);

/// Preço caiu (bom para quem compra) ou margem boa.
const Color downColor = Color(0xFF14935F);

/// Atenção (margem abaixo da meta).
const Color warnColor = Color(0xFFD98A0B);

/// Números alinhados em coluna (preços, percentuais).
const List<FontFeature> kTabular = [FontFeature.tabularFigures()];

/// Estilo dos números em destaque (valores em reais, percentuais grandes).
TextStyle numberStyle(
  double size, {
  Color color = navy,
  FontWeight weight = FontWeight.w800,
}) =>
    TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: -0.4,
      fontFeatures: kTabular,
    );

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: blue).copyWith(
    primary: blue,
    surface: Colors.white,
    onSurface: navy,
    secondary: pink,
    error: upColor,
    outlineVariant: hairline,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
  );

  OutlineInputBorder inputBorder(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: navy, displayColor: navy),
    appBarTheme: const AppBarTheme(
      backgroundColor: bg,
      foregroundColor: navy,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: navy,
        letterSpacing: -0.3,
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: hairline),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: inputBorder(hairline),
      enabledBorder: inputBorder(hairline),
      focusedBorder: inputBorder(blue, 1.6),
      errorBorder: inputBorder(upColor),
      focusedErrorBorder: inputBorder(upColor, 1.6),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      hintStyle: const TextStyle(color: subtle),
      labelStyle: const TextStyle(color: muted),
      floatingLabelStyle: const TextStyle(color: blue, fontWeight: FontWeight.w700),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: navy,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        side: const BorderSide(color: Color(0xFFD5DAE8)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: blue,
        textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      elevation: 0,
      height: 68,
      surfaceTintColor: Colors.transparent,
      indicatorColor: navy.withValues(alpha: 0.08),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
          color: states.contains(WidgetState.selected) ? navy : muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected) ? navy : muted,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: navy,
      foregroundColor: Colors.white,
      elevation: 3,
      highlightElevation: 4,
      extendedTextStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: navy,
      contentTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
      actionTextColor: gold,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: navy),
      contentTextStyle: const TextStyle(fontSize: 14.5, color: muted, height: 1.4),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      modalBackgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: Color(0xFFD5DAE8),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? navy : const Color(0xFFD5DAE8),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    dividerTheme: const DividerThemeData(color: hairline, thickness: 1, space: 1),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: navy),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: blue),
  );
}
