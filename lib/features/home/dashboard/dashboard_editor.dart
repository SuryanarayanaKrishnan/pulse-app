import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/widgets/widgets.dart';
import 'dashboard_controller.dart';
import 'dashboard_layout.dart';

/// Customise mode: reorder, resize, remove and add the active dashboard's
/// widgets. Changes apply and save as you make them.
class DashboardEditor extends ConsumerWidget {
  const DashboardEditor({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final s = ref.watch(dashboardProvider);
    final ctl = ref.read(dashboardProvider.notifier);
    final d = s.layout.active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.lg,
            Space.gutter,
            Space.md,
          ),
          child: Text(
            'Hold and drag to reorder. Tap a size to switch it.',
            style: context.tt.bodyMedium,
          ),
        ),
        if (d.widgets.isEmpty)
          Padding(
            padding: screenPad,
            child: SurfaceCard(
              child: Text(
                'Nothing here yet. Add a widget below.',
                style: context.tt.bodyMedium,
              ),
            ),
          )
        else
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: screenPad,
            buildDefaultDragHandles: false,
            itemCount: d.widgets.length,
            onReorderStart: (_) => Haptics.tap(),
            onReorderEnd: (_) => Haptics.light(),
            onReorderItem: ctl.reorder,
            proxyDecorator: (child, _, animation) => AnimatedBuilder(
              animation: animation,
              builder: (_, _) => Material(
                color: Colors.transparent,
                elevation: 6 * Curves.easeOut.transform(animation.value),
                shadowColor: Colors.black.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(Radii.lg),
                child: child,
              ),
            ),
            itemBuilder: (context, i) {
              final w = d.widgets[i];
              return Padding(
                key: ValueKey(w.kind),
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: _EditTile(
                  index: i,
                  widget: w,
                  onResize: () {
                    Haptics.tap();
                    ctl.resize(
                      w.kind,
                      w.size == WidgetSize.regular
                          ? WidgetSize.compact
                          : WidgetSize.regular,
                    );
                  },
                  onRemove: () {
                    Haptics.light();
                    ctl.remove(w.kind);
                  },
                ),
              );
            },
          ),
        if (d.available.isNotEmpty) ...[
          const SectionHeader('Add a widget'),
          RowGroup(
            children: [
              for (final k in d.available)
                ListRow(
                  dense: true,
                  title: k.label,
                  trailing: Icon(
                    Icons.add_circle_outline_rounded,
                    color: c.accent,
                    size: 22,
                  ),
                  onTap: () {
                    Haptics.tap();
                    ctl.add(k);
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: Space.lg),
      ],
    );
  }
}

class _EditTile extends StatelessWidget {
  const _EditTile({
    required this.index,
    required this.widget,
    required this.onResize,
    required this.onRemove,
  });
  final int index;
  final DashWidget widget;
  final VoidCallback onResize, onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final compact = widget.size == WidgetSize.compact;
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.only(left: Space.xs, right: Space.xs),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: Semantics(
              label: 'Reorder ${widget.kind.label}',
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(
                  Icons.drag_indicator_rounded,
                  color: c.textTertiary,
                  size: 22,
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              widget.kind.label,
              style: context.tt.bodyLarge,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Semantics(
            button: true,
            label:
                '${widget.kind.label} size, ${widget.size.name}. Tap to change',
            child: Pressable(
              onTap: onResize,
              child: Container(
                // 44pt minimum target (HIG), like Pill and Segmented.
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: Space.md),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: BorderRadius.circular(Radii.pill),
                ),
                child: Text(
                  compact ? 'Compact' : 'Regular',
                  style: context.tt.labelMedium,
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: 'Remove ${widget.kind.label}',
            child: Pressable(
              onTap: onRemove,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(
                  Icons.remove_circle_outline_rounded,
                  color: c.textSecondary,
                  size: 22,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
