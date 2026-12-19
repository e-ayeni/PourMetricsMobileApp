/// How full a bottle is, and when it counts as low. The one place this rule
/// lives; Dashboard and Stock both use it.
abstract final class BottleLevelRule {
  static const lowFraction = 0.2;

  /// Fraction of liquid left (0–1) from gross, full and empty weights.
  /// Returns null when the weights cannot give a meaningful answer.
  static double? fraction({
    required double? currentG,
    required double? fullG,
    required double? emptyG,
  }) {
    if (currentG == null || fullG == null || emptyG == null) return null;
    if (fullG <= emptyG) return null;
    return ((currentG - emptyG) / (fullG - emptyG)).clamp(0.0, 1.0);
  }

  static double fractionOf(Map<String, dynamic> bottle) =>
      fraction(
        currentG: (bottle['currentWeightG'] as num?)?.toDouble(),
        fullG: (bottle['fullWeightG'] as num?)?.toDouble(),
        emptyG: (bottle['emptyWeightG'] as num?)?.toDouble(),
      ) ??
      0;

  static bool isLow(double fraction) => fraction <= lowFraction;

  static bool isLowBottle(Map<String, dynamic> bottle) {
    final f = fraction(
      currentG: (bottle['currentWeightG'] as num?)?.toDouble(),
      fullG: (bottle['fullWeightG'] as num?)?.toDouble(),
      emptyG: (bottle['emptyWeightG'] as num?)?.toDouble(),
    );
    return f != null && isLow(f);
  }
}
