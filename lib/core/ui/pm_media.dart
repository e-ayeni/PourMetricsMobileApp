import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../design/pm_colors.dart';
import '../design/pm_tokens.dart';

/// A product photo thumbnail for the leading slot of a row. Falls back to a
/// bottle icon when there is no image or it fails to load. Only https images
/// without credentials are loaded.
class PmProductImage extends StatelessWidget {
  const PmProductImage({
    super.key,
    required this.url,
    this.name,
    this.size = 44,
  });

  /// Reads `imageUrl` and `name` from an API product map.
  factory PmProductImage.of(Map<String, dynamic> product,
          {Key? key, double size = 44}) =>
      PmProductImage(
        key: key,
        url: product['imageUrl'] as String?,
        name: (product['name'] ?? product['productName']) as String?,
        size: size,
      );

  final String? url;
  final String? name;
  final double size;

  Uri? get _uri {
    final value = url?.trim();
    if (value == null || value.isEmpty) return null;
    final uri = Uri.tryParse(value);
    return uri?.scheme == 'https' && uri!.userInfo.isEmpty ? uri : null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    final fallback = Icon(Icons.liquor_outlined,
        size: size * 0.5, color: c.inkMuted);
    final uri = _uri;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: uri == null ? c.surfaceSunken : c.surface,
        borderRadius: PmRadius.smAll,
        border: uri == null ? null : Border.all(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: uri == null
          ? fallback
          : Padding(
              padding: const EdgeInsets.all(2),
              child: Image.network(
                uri.toString(),
                fit: BoxFit.contain,
                semanticLabel:
                    name == null ? 'Product image' : '$name product image',
                errorBuilder: (_, __, ___) => fallback,
                loadingBuilder: (_, child, progress) =>
                    progress == null ? child : fallback,
              ),
            ),
    );
  }
}

/// Haptics are part of the interface: staff are looking at the bottle, not
/// the phone. Nothing else in the app vibrates.
abstract final class PmHaptics {
  /// A barcode or QR code was read.
  static Future<void> scanned() => HapticFeedback.lightImpact();

  /// The scale is stable: ready to accept.
  static Future<void> stable() => HapticFeedback.mediumImpact();

  /// Something is wrong (scale lost, rejected scan).
  static Future<void> problem() async {
    await HapticFeedback.heavyImpact();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await HapticFeedback.heavyImpact();
  }
}
