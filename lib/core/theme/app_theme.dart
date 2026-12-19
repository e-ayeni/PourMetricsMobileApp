import 'package:flutter/material.dart';
import '../design/pm_colors.dart';
import '../design/pm_text.dart';
import '../design/pm_tokens.dart';

/// Light and dark themes, both built from the same tokens.
class AppTheme {
  AppTheme._();

  static ThemeData get light => build(PmColors.light, Brightness.light);
  static ThemeData get dark => build(PmColors.dark, Brightness.dark);

  static ThemeData build(PmColors c, Brightness brightness) {
    final scheme = ColorScheme(
      brightness: brightness,
      // Material uses `primary` for text in many stock widgets, so it is the
      // amber that holds contrast as text. Filled buttons use `action`.
      primary: c.actionStrong,
      onPrimary: brightness == Brightness.light ? c.onInverse : c.onAction,
      primaryContainer: c.actionTint,
      onPrimaryContainer: c.ink,
      secondary: c.action,
      onSecondary: c.onAction,
      secondaryContainer: c.actionTint,
      onSecondaryContainer: c.ink,
      tertiary: c.info,
      onTertiary: c.onInfo,
      tertiaryContainer: c.infoTint,
      onTertiaryContainer: c.ink,
      error: c.danger,
      onError: c.onDanger,
      errorContainer: c.dangerTint,
      onErrorContainer: c.ink,
      surface: c.surface,
      onSurface: c.ink,
      onSurfaceVariant: c.inkMuted,
      surfaceDim: c.bg,
      surfaceBright: c.surface,
      surfaceContainerLowest: c.surface,
      surfaceContainerLow: c.surface,
      surfaceContainer: c.surface,
      surfaceContainerHigh: c.surface,
      surfaceContainerHighest: c.surfaceSunken,
      outline: c.borderStrong,
      outlineVariant: c.border,
      shadow: Colors.black,
      scrim: c.scrim,
      inverseSurface: c.surfaceInverse,
      onInverseSurface: c.onInverse,
      inversePrimary: c.action,
      surfaceTint: Colors.transparent,
    );
    final text = PmText.textTheme(c.ink);
    final mdShape = RoundedRectangleBorder(borderRadius: PmRadius.mdAll);
    // Amber buttons on a light surface carry an action-strong edge; disabled
    // ones drop to the plain border so they do not look half-active.
    final actionEdge = WidgetStateProperty.resolveWith<BorderSide?>((states) =>
        BorderSide(
            color: states.contains(WidgetState.disabled)
                ? c.border
                : c.actionStrong));
    final primaryStyle = FilledButton.styleFrom(
      backgroundColor: c.action,
      foregroundColor: c.onAction,
      disabledBackgroundColor: c.surfaceSunken,
      disabledForegroundColor: c.inkMuted,
      minimumSize: const Size(64, PmSize.control),
      padding: const EdgeInsets.symmetric(horizontal: PmSpace.s5),
      shape: mdShape,
      textStyle: PmText.button,
      elevation: 0,
    ).copyWith(side: actionEdge);
    OutlineInputBorder field(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: PmRadius.mdAll,
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      fontFamily: PmText.sans,
      brightness: brightness,
      colorScheme: scheme,
      extensions: [c],
      textTheme: text,
      scaffoldBackgroundColor: c.bg,
      canvasColor: c.bg,
      dividerColor: c.border,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: c.bg,
        foregroundColor: c.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: PmText.title.copyWith(color: c.ink),
        iconTheme: IconThemeData(color: c.ink),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: c.action,
        elevation: 0,
        height: PmSize.nav,
        iconTheme: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? IconThemeData(color: c.onAction)
                : IconThemeData(color: c.inkMuted)),
        labelTextStyle:
            WidgetStateProperty.resolveWith((states) => PmText.caption.copyWith(
                  fontWeight: FontWeight.w600,
                  color: states.contains(WidgetState.selected)
                      ? c.ink
                      : c.inkMuted,
                )),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.only(bottom: PmSpace.s3),
        shape: mdShape.copyWith(side: BorderSide(color: c.border)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        contentPadding: const EdgeInsets.symmetric(
            horizontal: PmSpace.s4, vertical: PmSpace.s4),
        border: field(c.borderStrong),
        enabledBorder: field(c.borderStrong),
        disabledBorder: field(c.border),
        focusedBorder: field(c.ink, 2),
        errorBorder: field(c.danger, 2),
        focusedErrorBorder: field(c.danger, 2),
        labelStyle: PmText.label.copyWith(color: c.ink),
        floatingLabelStyle: PmText.label.copyWith(color: c.ink),
        hintStyle: PmText.body.copyWith(color: c.inkMuted),
        helperStyle: PmText.bodySm.copyWith(color: c.inkMuted),
        errorStyle: PmText.bodySm
            .copyWith(color: c.danger, fontWeight: FontWeight.w500),
        prefixIconColor: c.inkMuted,
        suffixIconColor: c.inkMuted,
      ),
      filledButtonTheme: FilledButtonThemeData(style: primaryStyle),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.action,
          foregroundColor: c.onAction,
          disabledBackgroundColor: c.surfaceSunken,
          disabledForegroundColor: c.inkMuted,
          minimumSize: const Size(double.infinity, PmSize.control),
          shape: mdShape,
          textStyle: PmText.button,
          elevation: 0,
        ).copyWith(side: actionEdge),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: c.surface,
          foregroundColor: c.ink,
          disabledForegroundColor: c.inkMuted,
          minimumSize: const Size(64, PmSize.control),
          padding: const EdgeInsets.symmetric(horizontal: PmSpace.s4),
          side: BorderSide(color: c.borderStrong),
          shape: mdShape,
          textStyle: PmText.button,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.actionStrong,
          minimumSize: const Size(PmSize.touch, PmSize.touch),
          textStyle: PmText.label,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.ink,
          minimumSize: const Size(PmSize.touch, PmSize.touch),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.action,
        foregroundColor: c.onAction,
        elevation: 2,
        extendedTextStyle: PmText.button,
        shape: RoundedRectangleBorder(
          borderRadius: PmRadius.mdAll,
          side: BorderSide(color: c.actionStrong),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surface,
        selectedColor: c.ink,
        disabledColor: c.surfaceSunken,
        side: BorderSide(color: c.borderStrong),
        labelStyle: PmText.label.copyWith(color: c.ink),
        secondaryLabelStyle: PmText.label.copyWith(color: c.bg),
        checkmarkColor: c.bg,
        shape: RoundedRectangleBorder(borderRadius: PmRadius.fullAll),
        padding: const EdgeInsets.symmetric(horizontal: PmSpace.s2),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: c.inkMuted,
        textColor: c.ink,
        titleTextStyle: PmText.subtitle.copyWith(color: c.ink),
        subtitleTextStyle: PmText.bodySm.copyWith(color: c.inkMuted),
        minVerticalPadding: PmSpace.s3,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: c.ink,
        unselectedLabelColor: c.inkMuted,
        labelStyle: PmText.label,
        unselectedLabelStyle: PmText.label,
        indicatorColor: c.action,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: c.border,
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: c.surface,
        showDragHandle: true,
        dragHandleColor: c.borderStrong,
        shape: const RoundedRectangleBorder(borderRadius: PmRadius.sheetTop),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: PmRadius.lgAll),
        titleTextStyle: PmText.title.copyWith(color: c.ink),
        contentTextStyle: PmText.body.copyWith(color: c.ink),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        textStyle: PmText.body.copyWith(color: c.ink),
        shape: RoundedRectangleBorder(borderRadius: PmRadius.mdAll),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.surfaceInverse,
        contentTextStyle: PmText.body.copyWith(color: c.onInverse),
        actionTextColor: c.action,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: PmRadius.mdAll),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.action,
        linearTrackColor: c.surfaceSunken,
        circularTrackColor: Colors.transparent,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? c.onAction : c.borderStrong),
        trackColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? c.action : c.surfaceSunken),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? c.action : c.borderStrong),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? c.ink : Colors.transparent),
        checkColor: WidgetStatePropertyAll(c.bg),
        side: BorderSide(color: c.borderStrong, width: 2),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? c.ink : c.borderStrong),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? c.ink : c.surface),
          foregroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? c.bg : c.ink),
          side: WidgetStatePropertyAll(BorderSide(color: c.borderStrong)),
          textStyle: WidgetStatePropertyAll(PmText.label),
        ),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: c.ink,
        collapsedIconColor: c.inkMuted,
        textColor: c.ink,
        collapsedTextColor: c.ink,
        shape: const Border(),
        collapsedShape: const Border(),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
            color: c.surfaceInverse, borderRadius: PmRadius.smAll),
        textStyle: PmText.bodySm.copyWith(color: c.onInverse),
      ),
    );
  }
}
