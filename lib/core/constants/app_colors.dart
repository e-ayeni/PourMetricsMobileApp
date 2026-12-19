import 'package:flutter/material.dart';

/// Legacy shim: the light-theme design tokens under their old names, kept
/// only while screens move to `context.pm` (lib/core/design/pm_colors.dart).
/// Static colours cannot follow the dark theme, so new code must not use
/// this class. Values must match PmColors.light.
class AppColors {
  AppColors._();

  // Brand
  static const Color primary = Color(0xFFF0A020); // action
  static const Color primaryDark = Color(0xFF8A5200); // actionStrong
  static const Color primaryLight = Color(0xFFFFF1D6); // actionTint
  static const Color gold = Color(0xFFF0A020); // action

  // Backgrounds
  static const Color scaffold = Color(0xFFF4F2EE); // bg
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFECE8E0); // surfaceSunken
  static const Color midnight = Color(0xFF15120E); // surfaceInverse

  // Borders
  static const Color border = Color(0xFFE2DED6);
  static const Color borderInput = Color(0xFF857E72); // borderStrong

  // Text
  static const Color textPrimary = Color(0xFF15120E); // ink
  static const Color textMuted = Color(0xFF5F5A52); // inkMuted
  static const Color textLabel = Color(0xFF5F5A52); // inkMuted

  // Semantic
  static const Color success = Color(0xFF157F3C);
  static const Color error = Color(0xFFB42318); // danger
  static const Color warning = Color(0xFF8A5200); // actionStrong (attention)
  static const Color info = Color(0xFF1F4FD1);

  // Nav / app bar
  static const Color navBackground = Color(0xFFFFFFFF);
  static const Color navSelected = Color(0xFF15120E);
  static const Color navUnselected = Color(0xFF5F5A52);
}
