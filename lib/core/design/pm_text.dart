import 'package:flutter/material.dart';

/// The PourMetrics type scale.
///
/// DM Sans for the interface, Space Grotesk for every number that is data
/// (always tabular figures), Cormorant Garamond for brand moments only.
/// Styles carry no colour so they work in both themes; colour comes from the
/// surrounding [DefaultTextStyle] or is set by the widget.
abstract final class PmText {
  /// Families bundled in assets/fonts (see pubspec.yaml).
  static const sans = 'DM Sans';
  static const numeric = 'Space Grotesk';
  static const display = 'Cormorant Garamond';
  static const _tabular = [FontFeature.tabularFigures()];

  static TextStyle _sans(double size, double height, FontWeight weight,
          {double? letterSpacing}) =>
      TextStyle(
        fontFamily: sans,
        fontSize: size,
        height: height / size,
        fontWeight: weight,
        letterSpacing: letterSpacing,
      );

  static TextStyle _num(double size, double height, FontWeight weight,
          {double? letterSpacing}) =>
      TextStyle(
        fontFamily: numeric,
        fontSize: size,
        height: height / size,
        fontWeight: weight,
        letterSpacing: letterSpacing,
        fontFeatures: _tabular,
      );

  // Display: brand moments, at most once per screen.
  static TextStyle get displayLg => TextStyle(
      fontFamily: display,
      fontSize: 36,
      height: 40 / 36,
      fontWeight: FontWeight.w500);
  static TextStyle get displayMd => TextStyle(
      fontFamily: display,
      fontSize: 28,
      height: 34 / 28,
      fontWeight: FontWeight.w500);

  // Numerals.
  /// The live reading in the scale dock. One per screen.
  static TextStyle get metric2xl =>
      _num(56, 60, FontWeight.w700, letterSpacing: -1.1);
  static TextStyle get metricXl =>
      _num(40, 44, FontWeight.w700, letterSpacing: -0.8);
  static TextStyle get metricLg =>
      _num(28, 32, FontWeight.w700, letterSpacing: -0.3);
  static TextStyle get metricMd => _num(20, 24, FontWeight.w500);
  static TextStyle get metricSm => _num(15, 20, FontWeight.w500);

  // Interface.
  static TextStyle get headline => _sans(22, 28, FontWeight.w700);
  static TextStyle get title => _sans(18, 24, FontWeight.w600);
  static TextStyle get subtitle => _sans(16, 22, FontWeight.w600);
  static TextStyle get body => _sans(16, 24, FontWeight.w400);
  static TextStyle get bodySm => _sans(14, 20, FontWeight.w400);
  static TextStyle get button => _sans(16, 20, FontWeight.w600);
  static TextStyle get label => _sans(14, 20, FontWeight.w600);
  static TextStyle get caption => _sans(12, 16, FontWeight.w500);
  static TextStyle get overline =>
      _sans(11, 16, FontWeight.w600, letterSpacing: 0.9);

  /// Material text theme built from the scale, so plain [Text] and stock
  /// widgets pick up the right style.
  static TextTheme textTheme(Color ink) {
    TextStyle c(TextStyle s) => s.copyWith(color: ink);
    return TextTheme(
      displayLarge: c(displayLg),
      displayMedium: c(displayLg),
      displaySmall: c(displayLg),
      headlineLarge: c(displayMd),
      headlineMedium: c(headline),
      headlineSmall: c(headline),
      titleLarge: c(title),
      titleMedium: c(subtitle),
      titleSmall: c(label),
      bodyLarge: c(body),
      bodyMedium: c(body),
      bodySmall: c(bodySm),
      labelLarge: c(button),
      labelMedium: c(label),
      labelSmall: c(caption),
    );
  }
}
