import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Product imagery stays uncluttered. Required notices are available from the
/// image's information panel; the API is authoritative about any rights waiver.
class CatalogueImage extends StatelessWidget {
  const CatalogueImage({super.key, required this.data, this.height = 120});
  final Map<String, dynamic> data;
  final double height;

  Uri? _https(String? value) {
    final uri = value == null ? null : Uri.tryParse(value);
    return uri?.scheme == 'https' && uri!.userInfo.isEmpty ? uri : null;
  }

  Future<void> _open(BuildContext context, Uri uri) async {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: SelectableText(uri.toString())));
    }
  }

  void _information(BuildContext context) {
    final credit = data['imageAttribution'] as String?;
    final licence = data['imageLicence'] as String?;
    final source = _https(data['imageSourceUrl'] as String?);
    final licenceUri = switch (licence?.toUpperCase()) {
      'CC-BY-SA-3.0' =>
        Uri.parse('https://creativecommons.org/licenses/by-sa/3.0/'),
      'CC-BY-SA-4.0' =>
        Uri.parse('https://creativecommons.org/licenses/by-sa/4.0/'),
      'CC-BY-4.0' => Uri.parse('https://creativecommons.org/licenses/by/4.0/'),
      _ => null,
    };
    showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
            child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: SingleChildScrollView(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('Image sources & licence',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 12),
                      if (credit != null && credit.isNotEmpty)
                        SelectableText(credit),
                      if (licence != null && licence.isNotEmpty)
                        Text('Licence: $licence'),
                      if (data['imageKind'] == 'AIEnhanced')
                        const Text(
                            'AI-assisted cleanup. This image has been modified from its original photograph.'),
                      if (source != null)
                        TextButton(
                            onPressed: () => _open(sheetContext, source),
                            child: const Text('Original source')),
                      if (licenceUri != null)
                        TextButton(
                            onPressed: () => _open(sheetContext, licenceUri),
                            child: const Text('Licence terms')),
                    ])))));
  }

  @override
  Widget build(BuildContext context) {
    final url = _https(data['imageUrl'] as String?);
    // Missing flags from older APIs remain conservative. A rights waiver is explicit.
    final required = data['imageAttributionRequired'] != false;
    final hasNotice = [
      data['imageAttribution'],
      data['imageLicence'],
      data['imageSourceUrl']
    ].any((value) => value is String && value.isNotEmpty);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (url != null)
        Image.network(url.toString(),
            height: height,
            fit: BoxFit.contain,
            semanticLabel: '${data['name'] ?? 'Bottle'} product image',
            errorBuilder: (_, error, stack) => SizedBox(
                height: height, child: const Icon(Icons.liquor, size: 48)))
      else
        SizedBox(height: height, child: const Icon(Icons.liquor, size: 48)),
      if (required && hasNotice)
        TextButton.icon(
            onPressed: () => _information(context),
            icon: const Icon(Icons.info_outline, size: 16),
            label: const Text('Image info')),
    ]);
  }
}
