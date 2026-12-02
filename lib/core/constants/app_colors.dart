import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // Brand
  static const Color primary = Color(0xFFC17D2B);
  static const Color primaryDark = Color(0xFF7A4A0F);
  static const Color primaryLight = Color(0xFFFDF3E3);
  static const Color gold = Color(0xFFD9A547);

  // Backgrounds
  static const Color scaffold = Color(0xFFFAF6F0);
  static const Color surface = Colors.white;
  static const Color surfaceMuted = Color(0xFFFDF3E3);

  // Dark mode
  static const Color midnight = Color(0xFF0F0A05);

  // Borders
  static const Color border = Color(0xFFE7DFD5);
  static const Color borderInput = Color(0xFFD5C9B8);

  // Text (WCAG AA compliant on white, scaffold, and surfaceMuted)
  static const Color textPrimary = Color(0xFF1A1208);
  static const Color textMuted = Color(0xFF5C5349);
  static const Color textLabel = Color(0xFF574E44);

  // Semantic (WCAG AA compliant for text on white and tinted surfaces)
  static const Color success = Color(0xFF15803D);
  static const Color error = Color(0xFFB91C1C);
  static const Color warning = Color(0xFFB45309);
  static const Color info = Color(0xFF1D4ED8);

  // Nav / app bar
  static const Color navBackground = Colors.white;
  static const Color navSelected = primaryDark;
  static const Color navUnselected = Color(0xFF5C5349);
}
