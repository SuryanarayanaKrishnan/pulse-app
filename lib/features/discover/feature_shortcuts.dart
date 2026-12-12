import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import 'feature_catalog.dart';

/// One labelled pill: an icon and a word, 44 high. Used for the quick links
/// under a tab title, so every tab offers its extras the same way.
class QuickChip extends StatelessWidget {
  const QuickChip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// A small dot: something new in here.
  final bool badge;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      button: true,
      // Said once ("All payments", not "All payments, All payments"), with
      // the dot as words.
      label: badge ? '$label, something new' : label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: Space.md),
          decoration: BoxDecoration(
            color: c.surface,
            border: Border.all(color: c.border),
            borderRadius: BorderRadius.circular(Radii.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: c.accent),
              const SizedBox(width: Space.xs),
              Flexible(
                child: Text(
                  label,
                  // Like every pill: up to 2x, so "All payments" stays whole.
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 2),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.labelLarge!.copyWith(color: c.textPrimary),
                ),
              ),
              if (badge) ...[
                const SizedBox(width: Space.xs),
                Container(
                  key: const Key('round_icon_badge'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: c.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A calm row of quick links under a tab header: the two or three features
/// that belong to this tab but are easy to miss. Everything else is in Search,
/// the magnifier in every tab's header.
class FeatureShortcuts extends StatelessWidget {
  const FeatureShortcuts({super.key, required this.ids});
  final List<String> ids;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.lg),
    child: Wrap(
      spacing: Space.sm,
      runSpacing: Space.sm,
      children: [
        for (final id in ids)
          QuickChip(
            key: Key('shortcut-$id'),
            icon: featureById(id).icon,
            label: featureById(id).title,
            onTap: () => context.push(featureById(id).route),
          ),
      ],
    ),
  );
}
