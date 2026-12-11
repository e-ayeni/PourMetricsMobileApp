import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/beep_player.dart';

/// Full-screen barcode scanner. Pops with the scanned barcode string,
/// or null if the user cancels. Includes a manual-entry fallback.
class BarcodeScannerScreen extends StatefulWidget {
  const BarcodeScannerScreen({
    super.key,
    this.qrOnly = false,
    this.title = 'Scan Barcode',
    this.returnMethod = false,
  });
  final bool qrOnly;
  final bool returnMethod;
  final String title;

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  late final MobileScannerController _controller = MobileScannerController(
    formats: widget.qrOnly
        ? [BarcodeFormat.qrCode]
        : [
            BarcodeFormat.ean13,
            BarcodeFormat.ean8,
            BarcodeFormat.upcA,
            BarcodeFormat.upcE,
            BarcodeFormat.code128,
            BarcodeFormat.itf14,
          ],
  );
  bool _detected = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_detected) return;
    final barcode = capture.barcodes.firstOrNull?.rawValue;
    if (barcode == null || barcode.isEmpty) return;

    _detected = true;

    // Play till beep before dismissing so it fires while the screen is still visible
    await BeepPlayer.instance.playBeep();

    if (mounted) {
      Navigator.of(context).pop(
        widget.returnMethod ? {'value': barcode, 'method': 'QrScan'} : barcode,
      );
    }
  }

  Future<void> _enterManually() async {
    _detected = true;
    try {
      await _controller.stop();
    } catch (_) {}
    if (!mounted) return;
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(widget.qrOnly ? 'Enter QR identifier' : 'Enter Barcode'),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(
            hintText: widget.qrOnly ? 'PM-…' : 'e.g. 5012345678901',
          ),
          keyboardType: widget.qrOnly
              ? TextInputType.text
              : TextInputType.number,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (!mounted) return;
    if (result == null || result.isEmpty) {
      _detected = false;
      try {
        await _controller.start();
      } catch (_) {}
      return;
    }

    // Also beep for manual entry confirmation
    await BeepPlayer.instance.playBeep();
    if (mounted) {
      Navigator.of(context).pop(
        widget.returnMethod ? {'value': result, 'method': 'ManualQr'} : result,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.flash_on),
            onPressed: () => _controller.toggleTorch(),
            tooltip: 'Toggle torch',
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          // Viewfinder overlay
          Center(
            child: Container(
              width: 260,
              height: 160,
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.primary, width: 2.5),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          // Instructions
          Positioned(
            bottom: 60,
            left: 0,
            right: 0,
            child: Column(
              children: [
                Text(
                  widget.qrOnly ? 'Scan bottle QR' : 'Scan bottle barcode',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
                const SizedBox(height: 16),
                TextButton.icon(
                  onPressed: _enterManually,
                  icon: const Icon(Icons.keyboard, color: AppColors.gold),
                  label: const Text(
                    'Enter manually',
                    style: TextStyle(color: AppColors.gold),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
