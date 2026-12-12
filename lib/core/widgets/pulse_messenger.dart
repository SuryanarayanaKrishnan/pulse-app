import 'package:material_ui/material_ui.dart';

/// The app's one [ScaffoldMessenger]. It keeps track of whether a snackbar
/// is on screen (or waiting its turn), so the floating "+" can step aside
/// while one is up: otherwise the "+" sits on top of a snackbar's Undo.
class PulseMessenger extends ScaffoldMessenger {
  const PulseMessenger({super.key, required super.child});

  /// True while a snackbar is showing or queued.
  static final ValueNotifier<bool> showing = ValueNotifier<bool>(false);

  @override
  ScaffoldMessengerState createState() => _PulseMessengerState();
}

class _PulseMessengerState extends ScaffoldMessengerState {
  final _live = <ScaffoldFeatureController<SnackBar, SnackBarClosedReason>>[];

  void _sync() => PulseMessenger.showing.value = _live.isNotEmpty;

  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    final shown = super.showSnackBar(
      snackBar,
      snackBarAnimationStyle: snackBarAnimationStyle,
    );
    _live.add(shown);
    _sync();
    shown.closed.whenComplete(() {
      _live.remove(shown);
      if (mounted) _sync();
    });
    return shown;
  }

  @override
  void clearSnackBars() {
    super.clearSnackBars();
    // The queue is dropped without closing its snackbars; only the one on
    // screen is left, and it is on its way out.
    if (_live.length > 1) _live.removeRange(1, _live.length);
    _sync();
  }

  @override
  void dispose() {
    _live.clear();
    PulseMessenger.showing.value = false;
    super.dispose();
  }
}
