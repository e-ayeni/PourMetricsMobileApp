import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/pm_colors.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/storage/secure_storage.dart';
import '../domain/session_policy.dart';
import '../providers/auth_provider.dart';

class SessionGuard extends ConsumerStatefulWidget {
  const SessionGuard({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<SessionGuard> createState() => _SessionGuardState();
}

class _SessionGuardState extends ConsumerState<SessionGuard>
    with WidgetsBindingObserver {
  final policy = SessionPolicy.instance;
  bool busy = false, failed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_key);
    policy.persistLocalActivity = () =>
        SecureStorage.instance.persistSessionActivity();
    policy.sendActivity = () async {
      final id = policy.id;
      final response = await ref.read(dioProvider).post('/auth/activity');
      if (id != policy.id ||
          ref.read(authProvider).valueOrNull?.isAuthenticated != true) {
        throw StateError('Session changed.');
      }
      final data = Map<String, dynamic>.from(response.data as Map);
      await SecureStorage.instance.saveSession(data);
      return data;
    };
  }

  void _activity() {
    if (ref.read(authProvider).valueOrNull?.isAuthenticated == true) {
      unawaited(policy.activity().catchError((Object _) {}));
    }
  }

  bool _key(KeyEvent event) {
    if (event is KeyDownEvent) _activity();
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    policy.foreground = state == AppLifecycleState.resumed;
    if (policy.foreground) policy.check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_key);
    policy.sendActivity = null;
    policy.persistLocalActivity = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final signedIn =
        ref.watch(authProvider).valueOrNull?.isAuthenticated == true;
    return Listener(
      onPointerDown: (_) => _activity(),
      child: AnimatedBuilder(
        animation: policy,
        builder: (context, _) => Stack(
          children: [
            widget.child,
            if (signedIn && policy.warning) ...[
              ModalBarrier(dismissible: false, color: context.pm.scrim),
              Center(
                child: Semantics(
                  liveRegion: true,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              policy.hardLimit
                                  ? 'Sign-in expires soon'
                                  : 'Are you still there?',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            Text(
                              policy.hardLimit
                                  ? 'Your eight-hour session is ending. Sign in again to continue.'
                                  : 'You will be signed out after 30 minutes without activity.',
                            ),
                            Text(
                              'Signing out in ${policy.remaining.inSeconds.clamp(0, 120)} seconds.',
                            ),
                            if (failed)
                              const Text(
                                'Could not extend your session. Check your connection and try again.',
                              ),
                            if (!policy.hardLimit)
                              FilledButton(
                                onPressed: busy
                                    ? null
                                    : () async {
                                        setState(() {
                                          busy = true;
                                          failed = false;
                                        });
                                        try {
                                          await policy.activity(explicit: true);
                                        } catch (_) {
                                          if (mounted) {
                                            setState(() => failed = true);
                                          }
                                        } finally {
                                          if (mounted) {
                                            setState(() => busy = false);
                                          }
                                        }
                                      },
                                child: const Text('Stay signed in'),
                              ),
                            TextButton(
                              onPressed: () =>
                                  ref.read(authProvider.notifier).logout(),
                              child: const Text('Sign out'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
