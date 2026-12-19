import 'package:flutter/material.dart';

/// Spacing steps on a 4px grid.
abstract final class PmSpace {
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 20;
  static const double s6 = 24;
  static const double s8 = 32;
  static const double s12 = 48;

  /// Screen gutter and card padding.
  static const gutter = EdgeInsets.all(s4);
}

abstract final class PmRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double full = 999;

  static final smAll = BorderRadius.circular(sm);
  static final mdAll = BorderRadius.circular(md);
  static final lgAll = BorderRadius.circular(lg);
  static final fullAll = BorderRadius.circular(full);
  static const sheetTop = BorderRadius.vertical(top: Radius.circular(xl));
  static const dockTop = BorderRadius.vertical(top: Radius.circular(lg));
}

/// Hit areas and control heights. Staff use the app one-handed.
abstract final class PmSize {
  static const double touch = 48;
  static const double control = 52;
  static const double controlLg = 60;
  static const double icon = 24;
  static const double iconSm = 20;
  static const double nav = 72;
}

abstract final class PmMotion {
  /// Things that respond to a tap.
  static const fast = Duration(milliseconds: 150);

  /// Things that move: sheets, the gauge fill, the dock changing state.
  static const base = Duration(milliseconds: 250);
  static const curve = Curves.easeOut;

  static Duration of(BuildContext context, Duration d) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true ? Duration.zero : d;
}
