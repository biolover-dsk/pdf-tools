import 'package:flutter/material.dart';

const kBg = Color(0xFF12131A);
const kCard = Color(0xFF1D1E24);
const kPrimary = Color(0xFF066CFF);

final appTheme = ThemeData(
  useMaterial3: true,
  colorScheme: const ColorScheme.dark(primary: kPrimary, surface: kCard),
  scaffoldBackgroundColor: kBg,
  appBarTheme: const AppBarTheme(
    backgroundColor: kBg,
    foregroundColor: Colors.white,
    elevation: 0,
  ),
  cardTheme: CardThemeData(
    color: kCard,
    elevation: 0,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(52),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  ),
);
