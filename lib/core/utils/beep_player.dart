import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Plays a short till-style beep by synthesising a WAV sine wave into a cached
/// temporary file so it works on both iOS (where audioplayers BytesSource is
/// unimplemented) and Android. Never throws, so scan flows cannot be blocked.
class BeepPlayer {
  BeepPlayer._();
  static final BeepPlayer instance = BeepPlayer._();

  final AudioPlayer _player = AudioPlayer();
  String? _cachedWavPath;

  Future<String> _ensureWavFile() async {
    final existing = _cachedWavPath;
    if (existing != null && await File(existing).exists()) {
      return existing;
    }
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/pourmetrics_scan_beep.wav');
    if (!await file.exists()) {
      final wav = _buildWav(
        frequency: 880, // A5 — sharp, attention-grabbing
        durationMs: 110,
        sampleRate: 44100,
      );
      await file.writeAsBytes(wav, flush: true);
    }
    _cachedWavPath = file.path;
    return file.path;
  }

  /// Plays a single scan beep — 880 Hz for 110 ms, with a short fade-out.
  Future<void> playBeep() async {
    try {
      if (kIsWeb) return;
      final path = await _ensureWavFile().timeout(
        const Duration(milliseconds: 500),
      );
      await _player
          .play(DeviceFileSource(path, mimeType: 'audio/wav'), volume: 0.9)
          .timeout(const Duration(milliseconds: 600));
    } catch (_) {
      // Never block barcode scanning or manual entry if audio fails.
      unawaited(HapticFeedback.lightImpact());
    }
  }

  /// Builds a mono 16-bit PCM WAV in memory.
  Uint8List _buildWav({
    required double frequency,
    required int durationMs,
    required int sampleRate,
  }) {
    final numSamples = (sampleRate * durationMs / 1000).round();
    final dataBytes = numSamples * 2; // 16-bit = 2 bytes per sample

    final buf = ByteData(44 + dataBytes);

    // ── RIFF header ────────────────────────────────────────────────────────
    _setAscii(buf, 0, 'RIFF');
    buf.setUint32(4, 36 + dataBytes, Endian.little);
    _setAscii(buf, 8, 'WAVE');

    // ── fmt chunk ──────────────────────────────────────────────────────────
    _setAscii(buf, 12, 'fmt ');
    buf.setUint32(16, 16, Endian.little);           // chunk size
    buf.setUint16(20, 1, Endian.little);            // PCM = 1
    buf.setUint16(22, 1, Endian.little);            // mono
    buf.setUint32(24, sampleRate, Endian.little);
    buf.setUint32(28, sampleRate * 2, Endian.little); // byte rate
    buf.setUint16(32, 2, Endian.little);            // block align
    buf.setUint16(34, 16, Endian.little);           // bits per sample

    // ── data chunk ─────────────────────────────────────────────────────────
    _setAscii(buf, 36, 'data');
    buf.setUint32(40, dataBytes, Endian.little);

    // ── PCM samples — sine wave with 25% fade-out tail ────────────────────
    final fadeStart = (numSamples * 0.75).round();
    for (int i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      final envelope = i < fadeStart
          ? 1.0
          : 1.0 - (i - fadeStart) / (numSamples - fadeStart);
      final raw = (32767 * envelope * sin(2 * pi * frequency * t)).round();
      buf.setInt16(44 + i * 2, raw.clamp(-32768, 32767), Endian.little);
    }

    return buf.buffer.asUint8List();
  }

  void _setAscii(ByteData buf, int offset, String text) {
    for (int i = 0; i < text.length; i++) {
      buf.setUint8(offset + i, text.codeUnitAt(i));
    }
  }
}
