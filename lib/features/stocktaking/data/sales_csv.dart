List<Map<String, dynamic>> parseMappedSalesCsv(String text) {
  final rows = <List<String>>[], row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (char == '"') {
      if (quoted && i + 1 < text.length && text[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (!quoted && [',', '\r', '\n'].contains(char)) {
      row.add(field.toString());
      field.clear();
      if (char != ',') {
        rows.add(List.of(row));
        row.clear();
        if (char == '\r' && i + 1 < text.length && text[i + 1] == '\n') {
          i++;
        }
      }
    } else {
      field.write(char);
    }
  }
  if (quoted) {
    throw const FormatException('CSV contains an unterminated quoted field.');
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(List.of(row));
  }
  if (rows.isEmpty ||
      rows.first.join(',').replaceFirst('\uFEFF', '').toLowerCase() !=
          'reference,productid,quantity,servingml') {
    throw const FormatException(
      'Expected CSV columns: reference,productId,quantity,servingMl.',
    );
  }
  final output = <Map<String, dynamic>>[], references = <String>{};
  final guid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  for (final cells
      in rows.skip(1).where((r) => r.any((c) => c.trim().isNotEmpty))) {
    if (cells.length != 4) {
      throw const FormatException('Each sale needs four CSV fields.');
    }
    final qty = double.tryParse(cells[2]),
        serving = double.tryParse(cells[3]),
        reference = cells[0].trim();
    if (reference.isEmpty ||
        !references.add(reference) ||
        !guid.hasMatch(cells[1].trim()) ||
        qty == null ||
        !qty.isFinite ||
        qty == 0 ||
        serving == null ||
        !serving.isFinite ||
        serving <= 0) {
      throw FormatException(
        'Invalid or duplicate sale at row ${output.length + 2}.',
      );
    }
    output.add({
      'reference': reference,
      'productId': cells[1].trim(),
      'quantity': qty,
      'servingMl': serving,
    });
  }
  if (output.isEmpty || output.length > 500) {
    throw const FormatException('Import between 1 and 500 mapped sales lines.');
  }
  return output;
}
