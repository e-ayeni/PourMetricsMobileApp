/// Use a measured full/empty pair when no verified density override is supplied.
double? bottleDensity(
  String override,
  String empty,
  String full,
  String volume,
) {
  if (override.trim().isNotEmpty) {
    final value = double.tryParse(override);
    return value != null && value.isFinite && value > 0 ? value : null;
  }
  final e = double.tryParse(empty),
      f = double.tryParse(full),
      v = double.tryParse(volume);
  if (e == null ||
      f == null ||
      v == null ||
      !e.isFinite ||
      !f.isFinite ||
      !v.isFinite ||
      e < 0 ||
      f <= e ||
      v <= 0)
    return null;
  return (f - e) / v;
}
