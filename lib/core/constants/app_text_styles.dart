import 'package:flutter/material.dart';
import '../design/pm_colors.dart';
import '../design/pm_text.dart';

/// Legacy shim mapping the old style names onto the PmText scale with
/// light-theme colours. New code uses PmText and `context.pm`.
class AppTextStyles {
  AppTextStyles._();

  static const _l = PmColors.light;

  static TextStyle get heading => PmText.headline.copyWith(color: _l.ink);
  static TextStyle get title => PmText.subtitle.copyWith(color: _l.ink);
  static TextStyle get body => PmText.body.copyWith(color: _l.ink);
  static TextStyle get caption => PmText.bodySm.copyWith(color: _l.inkMuted);
  static TextStyle get label => PmText.bodySm.copyWith(color: _l.inkMuted);
  static TextStyle get mono => PmText.metricSm.copyWith(color: _l.ink);
  static TextStyle get tag => PmText.overline;
  static TextStyle get navSelected =>
      PmText.caption.copyWith(fontWeight: FontWeight.w600, color: _l.ink);
  static TextStyle get navUnselected =>
      PmText.caption.copyWith(color: _l.inkMuted);
  static TextStyle get button => PmText.button;
  static TextStyle get amount => PmText.metricSm.copyWith(color: _l.ink);
  static TextStyle get brandHeading =>
      PmText.metricLg.copyWith(color: _l.ink);
  static TextStyle get displayHeading =>
      PmText.displayMd.copyWith(color: _l.ink);
}
