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
    final line = Text(
      demoLineFor(widget.path),
      key: const Key('demo_bar_line'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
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
          'Start with my money',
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
          // At large text the button goes under the line, so neither is
          // squeezed off the edge of a phone (#638).
          child: context.largeText
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        badge,
                        const SizedBox(width: Space.sm),
                        Expanded(child: line),
                      ],
                    ),
                    const SizedBox(height: Space.sm),
                    start,
                  ],
                )
              : Row(
                  children: [
                    badge,
                    const SizedBox(width: Space.sm),
                    Expanded(child: line),
                    const SizedBox(width: Space.sm),
                    start,
                  ],
                ),
        ),
      ),
    );
  }
}
