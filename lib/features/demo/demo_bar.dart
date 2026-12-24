import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/text_scale.dart';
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

/// The way out of the demo, on the bar's button.
const _startLabel = 'Start with my money';

class _DemoBarState extends ConsumerState<DemoBar> {
  bool _busy = false;

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    await leaveDemo(ref, DemoAction.start);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Text(
        'Demo',
        style: context.tt.labelMedium!.copyWith(color: c.accent),
      ),
    );
    final text = demoLineFor(widget.path);
    final lineStyle = context.tt.bodySmall!.copyWith(color: c.textSecondary);
    Widget line({required bool beside}) => Text(
      text,
      key: const Key('demo_bar_line'),
      // Beside the button it shares a row, so two lines at most; on a row
      // of its own it wraps in full (#695).
      maxLines: beside ? 2 : null,
      overflow: beside ? TextOverflow.ellipsis : null,
      style: lineStyle,
    );
    final start = Pressable(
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
          _startLabel,
          style: context.tt.labelMedium!.copyWith(color: c.onAccent),
        ),
      ),
    );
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
          // The button sits beside the line only where the whole line still
          // fits in two lines next to it (a wide screen at ordinary text
          // size). Otherwise it goes under the line, so neither is squeezed
          // off the edge (#638) and the line is never cut short (#695).
          child: LayoutBuilder(
            builder: (context, box) {
              final beside =
                  !context.largeText &&
                  _fitsBeside(context, box.maxWidth, text, lineStyle);
              return beside
                  ? Row(
                      children: [
                        badge,
                        const SizedBox(width: Space.sm),
                        Expanded(child: line(beside: true)),
                        const SizedBox(width: Space.sm),
                        start,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            badge,
                            const SizedBox(width: Space.sm),
                            Expanded(child: line(beside: false)),
                          ],
                        ),
                        const SizedBox(height: Space.sm),
                        start,
                      ],
                    );
            },
          ),
        ),
      ),
    );
  }

  /// Whether [text] fits in two lines between the badge and the button on
  /// a row [width] wide, measured with the same type the bar draws.
  bool _fitsBeside(
    BuildContext context,
    double width,
    String text,
    TextStyle style,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    double widthOf(String s, TextStyle st) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: st),
        textDirection: dir,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = tp.width;
      tp.dispose();
      return w;
    }

    final label = context.tt.labelMedium!;
    final badge = widthOf('Demo', label) + 2 * Space.sm;
    final button = widthOf(_startLabel, label) + 2 * Space.md;
    final room = width - badge - button - 2 * Space.sm;
    if (room <= 0) return false;
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: dir,
      textScaler: scaler,
      maxLines: 2,
    )..layout(maxWidth: room);
    final fits = !tp.didExceedMaxLines;
    tp.dispose();
    return fits;
  }
}
