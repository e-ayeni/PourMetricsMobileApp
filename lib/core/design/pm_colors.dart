import 'package:flutter/material.dart';

/// PourMetrics colour tokens. One field per token in the design system.
///
/// Colour carries four meanings only:
/// amber [action] = this is for you to do, green [success] = done and correct,
/// red [danger] = stop, blue [info] = wait, the system is working.
/// Everything else is black, white and warm grey.
@immutable
class PmColors extends ThemeExtension<PmColors> {
  const PmColors({
    required this.bg,
    required this.surface,
    required this.surfaceSunken,
    required this.surfaceInverse,
    required this.onInverse,
    required this.onInverseMuted,
    required this.border,
    required this.borderStrong,
    required this.ink,
    required this.inkMuted,
    required this.action,
    required this.onAction,
    required this.actionStrong,
    required this.actionTint,
    required this.success,
    required this.onSuccess,
    required this.successTint,
    required this.danger,
    required this.onDanger,
    required this.dangerTint,
    required this.info,
    required this.onInfo,
    required this.infoTint,
    required this.scrim,
  });

  /// The screen behind everything.
  final Color bg;

  /// Cards, the app bar, sheets and dialogs.
  final Color surface;

  /// Progress tracks, the empty part of a gauge, disabled controls.
  final Color surfaceSunken;

  /// The dark dock: hero card, scale dock and pinned action bar.
  final Color surfaceInverse;
  final Color onInverse;
  final Color onInverseMuted;

  /// Decorative hairline. Never the only edge of a control.
  final Color border;

  /// Edge of inputs, secondary buttons and unselected pills (3:1 or better).
  final Color borderStrong;

  final Color ink;
  final Color inkMuted;

  /// Amber: the primary button fill, gauge liquid, progress. Never text on a
  /// light ground; use [actionStrong] for that.
  final Color action;
  final Color onAction;
  final Color actionStrong;
  final Color actionTint;

  final Color success;
  final Color onSuccess;
  final Color successTint;
  final Color danger;
  final Color onDanger;
  final Color dangerTint;
  final Color info;
  final Color onInfo;
  final Color infoTint;
  final Color scrim;

  static const light = PmColors(
    bg: Color(0xFFF4F2EE),
    surface: Color(0xFFFFFFFF),
    surfaceSunken: Color(0xFFECE8E0),
    surfaceInverse: Color(0xFF15120E),
    onInverse: Color(0xFFFFFFFF),
    onInverseMuted: Color(0xFFB9B2A6),
    border: Color(0xFFE2DED6),
    borderStrong: Color(0xFF857E72),
    ink: Color(0xFF15120E),
    inkMuted: Color(0xFF5F5A52),
    action: Color(0xFFF0A020),
    onAction: Color(0xFF15120E),
    actionStrong: Color(0xFF8A5200),
    actionTint: Color(0xFFFFF1D6),
    success: Color(0xFF157F3C),
    onSuccess: Color(0xFFFFFFFF),
    successTint: Color(0xFFE4F4E9),
    danger: Color(0xFFB42318),
    onDanger: Color(0xFFFFFFFF),
    dangerTint: Color(0xFFFCE9E7),
    info: Color(0xFF1F4FD1),
    onInfo: Color(0xFFFFFFFF),
    infoTint: Color(0xFFE7EDFC),
    scrim: Color(0x800C0B09),
  );

  static const dark = PmColors(
    bg: Color(0xFF0C0B09),
    surface: Color(0xFF181613),
    surfaceSunken: Color(0xFF262219),
    surfaceInverse: Color(0xFF2B2620),
    onInverse: Color(0xFFF6F2EA),
    onInverseMuted: Color(0xFFB3ACA0),
    border: Color(0xFF34302A),
    borderStrong: Color(0xFF8A8275),
    ink: Color(0xFFF6F2EA),
    inkMuted: Color(0xFFB3ACA0),
    action: Color(0xFFF5A623),
    onAction: Color(0xFF15120E),
    actionStrong: Color(0xFFF5B84A),
    actionTint: Color(0xFF3A2A0C),
    success: Color(0xFF5FD08B),
    onSuccess: Color(0xFF0C0B09),
    successTint: Color(0xFF12301F),
    danger: Color(0xFFFF8A80),
    onDanger: Color(0xFF0C0B09),
    dangerTint: Color(0xFF3B1614),
    info: Color(0xFF9DB8FF),
    onInfo: Color(0xFF0C0B09),
    infoTint: Color(0xFF172444),
    scrim: Color(0x99000000),
  );

  /// Solid, tint and text colours for one status tone.
  PmToneColors tone(PmTone tone) => switch (tone) {
        PmTone.success => PmToneColors(success, successTint, onSuccess),
        PmTone.attention => PmToneColors(actionStrong, actionTint, onAction),
        PmTone.danger => PmToneColors(danger, dangerTint, onDanger),
        PmTone.info => PmToneColors(info, infoTint, onInfo),
        PmTone.neutral => PmToneColors(ink, surfaceSunken, surface),
      };

  @override
  PmColors copyWith({
    Color? bg,
    Color? surface,
    Color? surfaceSunken,
    Color? surfaceInverse,
    Color? onInverse,
    Color? onInverseMuted,
    Color? border,
    Color? borderStrong,
    Color? ink,
    Color? inkMuted,
    Color? action,
    Color? onAction,
    Color? actionStrong,
    Color? actionTint,
    Color? success,
    Color? onSuccess,
    Color? successTint,
    Color? danger,
    Color? onDanger,
    Color? dangerTint,
    Color? info,
    Color? onInfo,
    Color? infoTint,
    Color? scrim,
  }) =>
      PmColors(
        bg: bg ?? this.bg,
        surface: surface ?? this.surface,
        surfaceSunken: surfaceSunken ?? this.surfaceSunken,
        surfaceInverse: surfaceInverse ?? this.surfaceInverse,
        onInverse: onInverse ?? this.onInverse,
        onInverseMuted: onInverseMuted ?? this.onInverseMuted,
        border: border ?? this.border,
        borderStrong: borderStrong ?? this.borderStrong,
        ink: ink ?? this.ink,
        inkMuted: inkMuted ?? this.inkMuted,
        action: action ?? this.action,
        onAction: onAction ?? this.onAction,
        actionStrong: actionStrong ?? this.actionStrong,
        actionTint: actionTint ?? this.actionTint,
        success: success ?? this.success,
        onSuccess: onSuccess ?? this.onSuccess,
        successTint: successTint ?? this.successTint,
        danger: danger ?? this.danger,
        onDanger: onDanger ?? this.onDanger,
        dangerTint: dangerTint ?? this.dangerTint,
        info: info ?? this.info,
        onInfo: onInfo ?? this.onInfo,
        infoTint: infoTint ?? this.infoTint,
        scrim: scrim ?? this.scrim,
      );

  @override
  PmColors lerp(ThemeExtension<PmColors>? other, double t) {
    if (other is! PmColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return PmColors(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surfaceSunken: l(surfaceSunken, other.surfaceSunken),
      surfaceInverse: l(surfaceInverse, other.surfaceInverse),
      onInverse: l(onInverse, other.onInverse),
      onInverseMuted: l(onInverseMuted, other.onInverseMuted),
      border: l(border, other.border),
      borderStrong: l(borderStrong, other.borderStrong),
      ink: l(ink, other.ink),
      inkMuted: l(inkMuted, other.inkMuted),
      action: l(action, other.action),
      onAction: l(onAction, other.onAction),
      actionStrong: l(actionStrong, other.actionStrong),
      actionTint: l(actionTint, other.actionTint),
      success: l(success, other.success),
      onSuccess: l(onSuccess, other.onSuccess),
      successTint: l(successTint, other.successTint),
      danger: l(danger, other.danger),
      onDanger: l(onDanger, other.onDanger),
      dangerTint: l(dangerTint, other.dangerTint),
      info: l(info, other.info),
      onInfo: l(onInfo, other.onInfo),
      infoTint: l(infoTint, other.infoTint),
      scrim: l(scrim, other.scrim),
    );
  }
}

/// The four status meanings, plus neutral.
enum PmTone { success, attention, danger, info, neutral }

@immutable
class PmToneColors {
  const PmToneColors(this.strong, this.tint, this.onStrong);

  /// Icon and chip text colour, or a solid fill.
  final Color strong;

  /// Fill behind chips and banners.
  final Color tint;

  /// Text on a solid [strong] fill.
  final Color onStrong;
}

extension PmThemeContext on BuildContext {
  /// The current theme's PourMetrics colours.
  PmColors get pm =>
      Theme.of(this).extension<PmColors>() ?? PmColors.light;
}
