import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/env/env.dart';
import '../../core/privacy/app_lock.dart';
import '../../core/privacy/screen_privacy.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

/// Sits above the whole app. While the lock is on it hides everything behind a
/// plain screen when the app is locked. Whenever Pulse is not the active app
/// (the phone's app switcher, Control Center, the notification shade) it
/// draws a plain cover, so a balance never shows in a thumbnail: always while
/// the lock is on, and otherwise unless the person turned the cover off.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate>
    with WidgetsBindingObserver {
  bool _inactive = false;
  bool _askedThisTime = false;
  bool _wentBackground = false;

  late final AppLockController _lock;

  @override
  void initState() {
    super.initState();
    _lock = ref.read(appLockProvider);
    WidgetsBinding.instance.addObserver(this);
    _lock.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAsk());
  }

  @override
  void dispose() {
    _lock.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    // The lock can finish loading after the first frame (cold start); ask
    // then, not only on the first frame.
    if (_lock.locked && !_askedThisTime && !_lock.busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAsk());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = _lock;
    switch (state) {
      case AppLifecycleState.resumed:
        lock.onReturned();
        setState(() => _inactive = false);
        // Only a real trip to the background asks again. The phone's own
        // prompt can also pause and resume the app, and a cancelled prompt
        // must not open another one straight away.
        if (_wentBackground) {
          _wentBackground = false;
          _askedThisTime = false;
          _maybeAsk();
        }
      case AppLifecycleState.inactive:
        setState(() => _inactive = true);
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (!lock.busy) _wentBackground = true;
        lock.onLeft();
        setState(() => _inactive = true);
      case AppLifecycleState.detached:
        break;
    }
  }

  /// Opens the phone's prompt once per return, so a cancel does not loop.
  Future<void> _maybeAsk() async {
    if (!mounted || _askedThisTime || !_lock.locked || _lock.busy) return;
    // iOS cancels a Face ID prompt shown before the app is active, which
    // looked like "Face ID does nothing" on a cold start. Wait for resumed.
    for (var i = 0; i < 20; i++) {
      final st = WidgetsBinding.instance.lifecycleState;
      if (st == null || st == AppLifecycleState.resumed) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;
    }
    _askedThisTime = true;
    await _lock.unlock();
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    final locked = lock.locked;
    final cover = locked || (lock.enabled && _inactive);
    final plainCover =
        !cover && _inactive && ref.watch(screenPrivacyProvider).coverInSwitcher;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        // Kept alive underneath, so unlocking returns to where you were, but
        // never painted, tapped or read aloud while locked.
        Positioned.fill(
          child: Offstage(offstage: locked, child: widget.child),
        ),
        if (cover)
          Positioned.fill(
            child: _LockScreen(
              showButton: locked,
              busy: lock.busy,
              error: lock.lastError,
              onUnlock: () {
                _askedThisTime = true;
                lock.unlock();
              },
            ),
          ),
        if (plainCover) const Positioned.fill(child: _PrivacyCover()),
      ],
    );
  }
}

/// What the app switcher shows when the lock is off: the app's name on a
/// plain background, nothing from the screen underneath.
class _PrivacyCover extends StatelessWidget {
  const _PrivacyCover();

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Material(
      key: const Key('privacy-cover'),
      color: c.bg,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.shield_outlined, size: 40, color: c.textSecondary),
            const SizedBox(height: Space.md),
            Text(Env.appName, style: context.tt.titleLarge),
          ],
        ),
      ),
    );
  }
}

class _LockScreen extends StatelessWidget {
  const _LockScreen({
    required this.showButton,
    required this.busy,
    required this.onUnlock,
    this.error,
  });
  final String? error;
  final bool showButton;
  final bool busy;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Material(
      key: const Key('lock-screen'),
      color: c.bg,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(Space.gutter),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 40,
                  color: c.textSecondary,
                ),
                const SizedBox(height: Space.md),
                Text('${Env.appName} is locked', style: context.tt.titleLarge),
                const SizedBox(height: Space.xs),
                Text(
                  'Your money stays on this phone.',
                  style: context.tt.bodyMedium!.copyWith(
                    color: c.textSecondary,
                  ),
                ),
                if (showButton && error != null) ...[
                  const SizedBox(height: Space.md),
                  Text(
                    'Face ID did not finish ($error). Tap Unlock to try again.',
                    key: const Key('lock-error'),
                    textAlign: TextAlign.center,
                    style: context.tt.bodySmall!.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
                if (showButton) ...[
                  const SizedBox(height: Space.xl),
                  PrimaryButton(
                    label: 'Unlock',
                    icon: Icons.lock_open_rounded,
                    loading: busy,
                    expand: false,
                    onPressed: busy ? null : onUnlock,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
