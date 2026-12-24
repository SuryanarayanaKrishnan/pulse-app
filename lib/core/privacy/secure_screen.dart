import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'screen_privacy.dart';

/// Keeps screenshots and screen recordings off [child] on Android while it is
/// on screen (the window's secure flag), and off its picture in recents.
/// Screens that show a recovery phrase, a statement password, the family
/// vault or a saved document wrap themselves in it. iOS ignores it: the app
/// switcher cover handles iOS.
///
/// Counted, so a secure sheet over a secure screen keeps the flag until both
/// have closed.
class SecureScreen extends ConsumerStatefulWidget {
  const SecureScreen({super.key, required this.child});
  final Widget child;

  /// How many secure screens are open now (tests read it).
  @visibleForTesting
  static int get openCount => _open;
  static int _open = 0;

  @override
  ConsumerState<SecureScreen> createState() => _SecureScreenState();
}

class _SecureScreenState extends ConsumerState<SecureScreen> {
  late final PrivacyPlatform _platform;

  @override
  void initState() {
    super.initState();
    _platform = ref.read(privacyPlatformProvider);
    if (SecureScreen._open++ == 0) _platform.setSecure(true);
  }

  @override
  void dispose() {
    if (--SecureScreen._open == 0) _platform.setSecure(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
