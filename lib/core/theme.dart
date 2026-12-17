import 'package:flutter/material.dart';

const Color navy = Color(0xFF101B35);
const Color blue = Color(0xFF3157D5);
const Color gold = Color(0xFFFFC857);
const Color bg = Color(0xFFF4F6FA);

/// Preço subiu (ruim para quem compra).
const Color upColor = Color(0xFFC62828);

/// Preço caiu (bom para quem compra).
const Color downColor = Color(0xFF2E7D32);

ThemeData buildTheme() {
  return ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: bg,
    colorScheme: ColorScheme.fromSeed(seedColor: blue),
    appBarTheme: const AppBarTheme(
      backgroundColor: bg,
      foregroundColor: navy,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
  );
}
