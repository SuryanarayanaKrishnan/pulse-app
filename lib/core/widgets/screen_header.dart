import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../router/router.dart';
import '../theme/tokens.dart';
import '../utils/text_scale.dart';
import '../../features/coach/coach.dart';
import '../../features/discover/all_features_sheet.dart';
import 'pressable.dart';

/// Large title with an optional quiet line above it and trailing actions.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
    this.showSettings = false,
  });
  final String title;
  final String? subtitle;
  final List<Widget>? trailing;

  /// Search and a gear that opens Settings. On every root tab, in the same two
  /// corners, so Search and Settings are one tap away from anywhere.
  final bool showSettings;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Space.gutter,
      Space.sm,
      Space.sm,
      Space.lg,
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (subtitle != null)
                Text(
                  subtitle!.toUpperCase(),
                  style: context.tt.labelMedium!.copyWith(
                    color: context.tabAccent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.9,
                  ),
                  // Large text: the whole line, on two lines, not "FRIDAY 20 NO…".
                  maxLines: context.largeText ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                ),
              Semantics(
                header: true,
                // The 32pt title grows with the system text size up to 1.6x
                // (51pt). Past that a short word like "Budget" no longer fits
                // beside the actions and breaks mid-word ("Budg / et"), and
                // a title that big says nothing more.
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.6,
                  child: Text(
                    title,
                    style: context.tt.displayMedium!.copyWith(
                      color: context.tabInk(),
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(height: Space.sm),
              // The friendly underline motif: a short accent pill.
              Container(
                width: 36,
                height: 5,
                decoration: BoxDecoration(
                  color: context.tabAccent,
                  borderRadius: BorderRadius.circular(Radii.pill),
                ),
              ),
            ],
          ),
        ),
        ...?trailing,
        if (showSettings) ...[
          RoundIconButton(
            key: const Key('open_search'),
            icon: Icons.search_rounded,
            label: 'Search',
            onTap: () => showAllFeaturesSheet(context),
          ),
          CoachTarget(
            id: 'settings',
            child: RoundIconButton(
              key: const Key('open_settings'),
              icon: Icons.settings_outlined,
              label: 'Settings',
              onTap: () => context.push(Routes.settings),
            ),
          ),
        ],
      ],
    ),
  );
}

/// Home's calm header: the date small and muted over a short greeting, with
/// Search and Settings in the same corner as on every tab. It stays out of
/// the way so the safe-to-spend figure under it is the one large thing.
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key, required this.greeting, required this.date});
  final String greeting;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.gutter, Space.sm, Space.sm, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DateFormat('EEE d MMM').format(date),
                  style: context.tt.labelMedium!.copyWith(
                    color: c.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.1,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Semantics(
                  header: true,
                  child: Text(
                    greeting,
                    style: context.tt.titleLarge!.copyWith(
                      color: c.ink,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          RoundIconButton(
            key: const Key('open_search'),
            icon: Icons.search_rounded,
            label: 'Search',
            size: 22,
            onTap: () => showAllFeaturesSheet(context),
          ),
          CoachTarget(
            id: 'settings',
            child: RoundIconButton(
              key: const Key('open_settings'),
              icon: Icons.settings_outlined,
              label: 'Settings',
              size: 22,
              onTap: () => context.push(Routes.settings),
            ),
          ),
        ],
      ),
    );
  }
}

/// Header action: a bare accent glyph with a 44pt target. No chrome.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.label,
    this.badge = false,
    this.size = 26,
  });
  final IconData icon;

  /// Glyph size; the tap target stays 44.
  final double size;
  final VoidCallback onTap;
  final String? label;

  /// A small dot for something new here. Quiet: no number, no motion.
  final bool badge;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Pressable(
      onTap: onTap,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(icon, color: context.pc.textSecondary, size: size),
            if (badge)
              Positioned(
                top: 9,
                right: 9,
                child: Container(
                  key: const Key('round_icon_badge'),
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: context.pc.accent,
                    shape: BoxShape.circle,
                    border: Border.all(color: context.pc.bg, width: 1.5),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
