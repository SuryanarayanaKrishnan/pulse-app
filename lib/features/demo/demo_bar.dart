import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import 'demo_mode.dart';

/// One line for each tab, saying what the person is looking at and what it
/// does with their own money. This is the demo of each feature: no tour.
String demoLineFor(String path) {
  if (path.startsWith(Routes.budget)) {
    return 'A sample budget. Yours builds itself.';
  }
  if (path.startsWith(Routes.cards) || path.startsWith(Routes.whichCard)) {
    return 'Sample cards. Add yours for best picks.';
  }
  if (path.startsWith(Routes.splits) || path.startsWith(Routes.group)) {
    return 'Sample splits with made-up friends.';
  }
  if (path.startsWith(Routes.wealth) ||
      path.startsWith(Routes.wealthSection) ||
      path.startsWith(Routes.jewellery) ||
      path.startsWith(Routes.fund)) {
    return 'Sample savings. Yours add up the same.';
  }
  return 'Sample money. Yours fills in by itself.';
}

/// A slim bar on top of every screen while the demo shows: it says this is
/// sample money and holds the one way out, "Start with my money".
class DemoBar extends ConsumerStatefulWidget {
  const DemoBar({super.key, required this.path});
  final String path;

  @override
  ConsumerState<DemoBar> createState() => _DemoBarState();
}

class _DemoBarState extends ConsumerState<DemoBar> {
  bool _busy = false;

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    await leaveDemo(ref, DemoAction.start);
    if (mounted) setState(() => _busy = false);
  }

  static const _pillLabel = 'Demo';
  static const _buttonLabel = 'Start with my money';

  /// The least room the line needs beside the pill and the button.
  static const _minLineWidth = 96.0;

  double _textWidth(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final w = painter.width;
    painter.dispose();
    return w;
  }

  /// Whether the button goes under the line: the pill, the button and a
  /// readable line do not fit in one row of [width].
  bool _stacked(BuildContext context, double width) {
    final label = context.tt.labelMedium!;
    final row =
        _textWidth(context, _pillLabel, label) +
        2 * Space.sm +
        Space.sm +
        _minLineWidth +
        Space.sm +
        _textWidth(context, _buttonLabel, label) +
        2 * Space.md;
    return row > width;
  }

  Widget _pill(BuildContext context) {
    final c = context.pc;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Text(
        _pillLabel,
        style: context.tt.labelMedium!.copyWith(color: c.accent),
      ),
    );
  }

  Widget _button(BuildContext context) {
    final c = context.pc;
    return Pressable(
      key: const Key('demo_start'),
      onTap: _busy ? null : _start,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: Space.md),
        // Big enough for a thumb: the hit area is the whole pill.
        decoration: BoxDecoration(
          color: c.accent,
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: Text(
          _buttonLabel,
          style: context.tt.labelMedium!.copyWith(color: c.onAccent),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Material(
      color: c.surface,
      child: SafeArea(
        bottom: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.sm,
            Space.md,
            Space.sm,
          ),
          // At large text the pill and the button no longer fit beside
          // the line: the button moves under it instead of overflowing.
          child: LayoutBuilder(
            builder: (context, box) {
              final pill = _pill(context);
              final line = Text(
                demoLineFor(widget.path),
                key: const Key('demo_bar_line'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
              );
              final button = _button(context);
              if (!_stacked(context, box.maxWidth)) {
                return Row(
                  children: [
                    pill,
                    const SizedBox(width: Space.sm),
                    Expanded(child: line),
                    const SizedBox(width: Space.sm),
                    button,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      pill,
                      const SizedBox(width: Space.sm),
                      Expanded(child: line),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: button,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
