import 'dart:async';
import 'package:flutter/foundation.dart';

// Backend deadlines remain server-owned. Foreground interaction also governs the
// local offline lock; it cannot extend the original absolute deadline.
class SessionPolicy extends ChangeNotifier {
  SessionPolicy({DateTime Function()? now}) : _now = now ?? DateTime.now;
  static final instance = SessionPolicy();
  final DateTime Function() _now;
  DateTime? idleAt, absoluteAt, localIdleAt;
  String? id;
  Duration offset = Duration.zero;
  DateTime? _lastSent;
  Timer? _timer;
  bool expired = false;
  bool foreground = true;
  Future<Map<String, dynamic>> Function()? sendActivity;
  Future<void> Function()? persistLocalActivity;
  bool get active => idleAt != null && absoluteAt != null && !expired;
  Duration get remaining {
    if (idleAt == null || absoluteAt == null) return Duration.zero;
    final idle = localIdleAt ?? idleAt!;
    final deadline = idle.isBefore(absoluteAt!) ? idle : absoluteAt!;
    return deadline.difference(_now().toUtc().add(offset));
  }

  bool get hardLimit =>
      absoluteAt != null &&
      idleAt != null &&
      !absoluteAt!.isAfter(localIdleAt ?? idleAt!);
  bool get warning => active && remaining <= const Duration(minutes: 2);
  Map<String, dynamic> get snapshot => {
    'sessionId': id,
    'localIdleExpiresAt': localIdleAt?.toIso8601String(),
    'idleExpiresAt': idleAt?.toIso8601String(),
    'absoluteExpiresAt': absoluteAt?.toIso8601String(),
    'offsetMs': offset.inMilliseconds,
  };
  void apply(Map<String, dynamic> data, {bool restored = false}) {
    final previousId = id;
    id = data['sessionId'] as String?;
    idleAt = DateTime.parse(data['idleExpiresAt'] as String).toUtc();
    absoluteAt = DateTime.parse(data['absoluteExpiresAt'] as String).toUtc();
    if (restored && data['localIdleExpiresAt'] is String) {
      localIdleAt = DateTime.parse(
        data['localIdleExpiresAt'] as String,
      ).toUtc();
    } else if (id != previousId ||
        localIdleAt == null ||
        localIdleAt!.isBefore(idleAt!)) {
      localIdleAt = idleAt;
    }
    offset = restored
        ? Duration(milliseconds: data['offsetMs'] as int? ?? 0)
        : DateTime.parse(
            data['serverNow'] as String,
          ).toUtc().difference(_now().toUtc());
    expired = false;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => check());
    check();
  }

  void check() {
    if (idleAt == null) return;
    if (remaining <= Duration.zero) {
      expired = true;
      _timer?.cancel();
    }
    notifyListeners();
  }

  Future<void> activity({bool explicit = false}) async {
    if (!active ||
        !foreground ||
        (warning && !explicit) ||
        sendActivity == null) {
      return;
    }
    final now = _now();
    // Real foreground interaction can keep an offline count usable. It never
    // updates the API session or permits upload after server-side expiry.
    localIdleAt = now.toUtc().add(offset).add(const Duration(minutes: 30));
    notifyListeners();
    if (!explicit &&
        _lastSent != null &&
        now.difference(_lastSent!) < const Duration(seconds: 30)) {
      return;
    }
    _lastSent = now;
    if (persistLocalActivity != null) await persistLocalActivity!();
    // The caller persists and applies the returned server limits.
    await sendActivity!();
  }

  void expire() {
    expired = true;
    _timer?.cancel();
    notifyListeners();
  }

  void clear() {
    _timer?.cancel();
    id = null;
    idleAt = null;
    localIdleAt = null;
    absoluteAt = null;
    expired = false;
    _lastSent = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
