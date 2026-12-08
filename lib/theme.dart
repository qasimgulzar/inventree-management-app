import 'package:flutter/material.dart';

/// Palette sampled from the official InvenTree logo.
const Color kInvenTreeBlue = Color(0xFF7E97D0);
const Color kInvenTreeTan = Color(0xFFD9B383);
const Color kInvenTreeCream = Color(0xFFF6F4E7);
const Color kInvenTreePrimary = Color(0xFF4A69A8);

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: kInvenTreeBlue).copyWith(
    primary: kInvenTreePrimary,
    secondary: const Color(0xFF9C7A47),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: kInvenTreeCream,
    appBarTheme: const AppBarTheme(
      backgroundColor: kInvenTreePrimary,
      foregroundColor: Colors.white,
      titleTextStyle: TextStyle(
        color: Colors.white,
        fontSize: 20,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
