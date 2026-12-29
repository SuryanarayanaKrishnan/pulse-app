import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

/// Opens a themed modal bottom sheet.
///
/// Every sheet in the app opens through here, so the rules that make a sheet
/// usable on a small phone live in one place ([PulseSheetFrame]): the sheet
/// rises above the keyboard, never runs under the status bar, and its content
/// is told the keyboard is already handled so nothing pads for it twice.
/// Content that can be taller than the screen scrolls: use [SheetScaffold]
/// (or a ListView that fills the sheet).
Future<T?> showPulseSheet<T>(
  BuildContext context, {
  required Widget Function(BuildContext) builder,
  bool full = false,

  /// Open above the whole app, tab bar included. On by default: a sheet on
  /// the tab's own navigator sits under the floating tab bar, which then
  /// hides its bottom buttons. Pass false only for something meant to stay
  /// inside a tab.
  bool useRootNavigator = true,

  /// The sheet opens by itself, not because of a tap. It then ignores taps
  /// for [unpromptedTapGuard], so one meant for the page it just covered
  /// does not press something on it (#731).
  bool unprompted = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.4),
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 380),
      curve: Curves.easeOutQuart,
      reverseDuration: Duration(milliseconds: 240),
    ),
    // Height is the frame's job: it changes with the keyboard.
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) {
      final sheet = PulseSheetFrame(full: full, child: builder(ctx));
      return unprompted ? _FirstTapsIgnored(child: sheet) : sheet;
    },
  );
}

/// How long a sheet that opened by itself ignores taps.
const unpromptedTapGuard = Duration(milliseconds: 500);

/// Ignores taps on the sheet, the tap outside it and Back for
/// [unpromptedTapGuard]. Not with a screen reader or switch control: there a
/// press is always on the control that has the focus.
class _FirstTapsIgnored extends StatefulWidget {
  const _FirstTapsIgnored({required this.child});
  final Widget child;

  @override
  State<_FirstTapsIgnored> createState() => _FirstTapsIgnoredState();
}

class _FirstTapsIgnoredState extends State<_FirstTapsIgnored> {
  bool _ready = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(unpromptedTapGuard, () => setState(() => _ready = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _ready || MediaQuery.accessibleNavigationOf(context);
    return PopScope(
      canPop: ready,
      child: AbsorbPointer(absorbing: !ready, child: widget.child),
    );
  }
}

/// The one place a sheet's size, keyboard and safe-area rules are decided.
///
/// * No keyboard: at most 88% of the screen (94% for [full]), so the page
///   behind still shows at the top and the sheet reads as a sheet.
/// * Keyboard up: the sheet sits on top of the keyboard and may grow to just
///   under the status bar, so a small phone (iPhone SE) still shows the field
///   and the button under it. The rounded surface runs on behind the keyboard,
///   so no gap flashes while the keyboard slides.
/// * The content sees no keyboard inset (it is already below the sheet) and,
///   while the keyboard is up, no home-indicator padding (the keyboard covers
///   it). That stops the double padding that left fields and buttons hidden.
class PulseSheetFrame extends StatelessWidget {
  const PulseSheetFrame({super.key, required this.child, this.full = false});
  final Widget child;
  final bool full;

  /// Gap kept between a keyboard-raised sheet and the top of the screen.
  static const topGap = Space.sm;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // iOS can report a negative or not-a-number inset for a frame while the
    // keyboard slides; a padding below zero is an error, so treat it as none.
    final raw = mq.viewInsets.bottom;
    final kb = raw.isFinite && raw > 0 ? raw : 0.0;
    return LayoutBuilder(
      builder: (context, box) {
        // What the route offers: the screen minus the status bar.
        final room = box.maxHeight.isFinite ? box.maxHeight : mq.size.height;
        final rest = mq.size.height * (full ? 0.94 : 0.88);
        final cap = kb > 0
            ? (room - kb - topGap).clamp(0.0, double.infinity)
            : (rest < room ? rest : room);
        final inner = mq.copyWith(
          viewInsets: mq.viewInsets.copyWith(bottom: 0),
          padding: kb > 0 ? mq.padding.copyWith(bottom: 0) : null,
          viewPadding: kb > 0 ? mq.viewPadding.copyWith(bottom: 0) : null,
        );
        return PulseSheetSurface(
          child: Padding(
            padding: EdgeInsets.only(bottom: kb),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: cap.toDouble()),
              child: MediaQuery(data: inner, child: child),
            ),
          ),
        );
      },
    );
  }
}

/// The solid, rounded background behind every sheet's content.
class PulseSheetSurface extends StatelessWidget {
  const PulseSheetSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.isDark ? c.surface : c.bg,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Radii.lg),
        ),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Radii.lg),
        ),
        child: child,
      ),
    );
  }
}

/// Standard bottom sheet chrome: grabber, title, keyboard-aware padding.
class SheetScaffold extends StatelessWidget {
  const SheetScaffold({
    super.key,
    this.title,
    required this.child,
    this.subtitle,
    this.footer,
  });

  /// Null for a sheet that draws its own heading (the voice sheet).
  final String? title;
  final String? subtitle;
  final Widget child;

  /// Pinned under the scrolling content, so the main action is always in
  /// reach whatever the content height or keyboard.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    // The home indicator, plus breathing room. The keyboard is already below
    // the sheet: [PulseSheetFrame] lifts it.
    final bottom = MediaQuery.viewPaddingOf(context).bottom + Space.xl;
    // The margins are padding INSIDE the scroll view, so a thumb anywhere on
    // the sheet (side edges and bottom included) scrolls it. As outer padding
    // they were dead strips where a drag did nothing.
    return Container(
      decoration: BoxDecoration(
        color: c.isDark ? c.surface : c.bg,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Radii.lg),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              key: const Key('sheet_scroll'),
              padding: EdgeInsets.fromLTRB(
                Space.gutter,
                Space.sm,
                Space.gutter,
                footer == null ? bottom : 0,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 5,
                      margin: const EdgeInsets.only(bottom: Space.lg),
                      decoration: BoxDecoration(
                        color: c.border,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  if (title != null) ...[
                    Text(title!, style: context.tt.headlineMedium),
                    if (subtitle != null) ...[
                      const SizedBox(height: Space.xs),
                      Text(subtitle!, style: context.tt.bodyMedium),
                    ],
                    const SizedBox(height: Space.xl),
                  ],
                  child,
                ],
              ),
            ),
          ),
          if (footer != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                Space.gutter,
                Space.lg,
                Space.gutter,
                bottom,
              ),
              child: footer,
            ),
        ],
      ),
    );
  }
}
