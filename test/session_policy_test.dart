import 'dart:async';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/features/auth/domain/session_policy.dart';

void main() {
  final start = DateTime.utc(2026, 12, 1);
  Map<String, dynamic> limits(
    DateTime now, {
    DateTime? idle,
    DateTime? absolute,
  }) => {
    'serverNow': now.toIso8601String(),
    'idleExpiresAt': (idle ?? start.add(const Duration(minutes: 30)))
        .toIso8601String(),
    'absoluteExpiresAt': (absolute ?? start.add(const Duration(hours: 8)))
        .toIso8601String(),
  };
  test(
    'refresh preserves idle deadline and warning precedes local lock',
    () => fakeAsync((clock) {
      var now = start;
      final policy = SessionPolicy(now: () => now);
      policy.apply(limits(now));
      now = start.add(const Duration(minutes: 14));
      policy.apply(limits(now));
      expect(policy.idleAt, start.add(const Duration(minutes: 30)));
      now = start.add(const Duration(minutes: 28));
      clock.elapse(const Duration(seconds: 1));
      expect(policy.warning, true);
      expect(policy.expired, false);
      now = start.add(const Duration(minutes: 30));
      clock.elapse(const Duration(seconds: 1));
      expect(policy.expired, true);
      expect(policy.active, false);
      policy.dispose();
    }),
  );
  test(
    'only explicit confirmation extends a warning; background work cannot',
    () => fakeAsync((clock) {
      var now = start;
      final policy = SessionPolicy(now: () => now);
      var calls = 0;
      policy.apply(limits(now));
      policy.sendActivity = () async {
        calls++;
        final next = limits(now, idle: now.add(const Duration(minutes: 30)));
        policy.apply(next);
        return next;
      };
      policy.foreground = false;
      unawaited(policy.activity());
      clock.flushMicrotasks();
      expect(calls, 0);
      policy.foreground = true;
      now = start.add(const Duration(minutes: 28));
      policy.check();
      unawaited(policy.activity());
      clock.flushMicrotasks();
      expect(calls, 0);
      unawaited(policy.activity(explicit: true));
      clock.flushMicrotasks();
      expect(calls, 1);
      expect(policy.warning, false);
      expect(policy.absoluteAt, start.add(const Duration(hours: 8)));
      policy.dispose();
    }),
  );
  test(
    'restoring secure metadata cannot restart either deadline',
    () => fakeAsync((clock) {
      var now = start;
      final policy = SessionPolicy(now: () => now);
      policy.apply(limits(now));
      final saved = policy.snapshot;
      policy.clear();
      now = start.add(const Duration(hours: 1));
      policy.apply(saved, restored: true);
      expect(policy.expired, true);
      expect(policy.idleAt, start.add(const Duration(minutes: 30)));
      policy.dispose();
    }),
  );
  test(
    'eight-hour limit survives activity and warns before forced reauthentication',
    () => fakeAsync((clock) {
      var now = start.add(const Duration(hours: 7, minutes: 59));
      final policy = SessionPolicy(now: () => now);
      policy.apply(limits(now, idle: now.add(const Duration(minutes: 30))));
      expect(policy.warning, true);
      expect(policy.hardLimit, true);
      now = start.add(const Duration(hours: 8));
      policy.check();
      expect(policy.expired, true);
      policy.dispose();
    }),
  );
  test(
    'active offline counts retain a local idle window without extending server or absolute deadlines',
    () => fakeAsync((clock) {
      var now = start;
      final policy = SessionPolicy(now: () => now);
      policy.apply(limits(now));
      final originalServerIdle = policy.idleAt;
      policy.sendActivity = () async => throw StateError('Offline');
      for (var minute = 10; minute <= 60; minute += 10) {
        now = start.add(Duration(minutes: minute));
        unawaited(policy.activity().catchError((Object _) {}));
        clock.flushMicrotasks();
        policy.check();
        expect(policy.active, true);
      }
      expect(policy.idleAt, originalServerIdle);
      expect(policy.absoluteAt, start.add(const Duration(hours: 8)));
      now = start.add(const Duration(hours: 8));
      policy.check();
      expect(policy.expired, true);
      policy.dispose();
    }),
  );
}
