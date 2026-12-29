import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../film_kit.dart';

/// Shared pieces for the Pulse Plus film's scenes (#675). Every scene plays
/// once over its chapter's 0..1 progress, is complete by about 0.8 and holds
/// there, and draws its finished frame when settled (reduced motion).
///
/// Nothing in these scenes shows a price or an amount of money: the film
/// explains what the paid tier does, never what it costs.

/// Rebuilds [builder] as [progress] moves, or once on the finished frame
/// when [settled].
class PlusSceneFrame extends StatelessWidget {
  const PlusSceneFrame({
    super.key,
    required this.progress,
    required this.settled,
    required this.builder,
  });

  final Animation<double> progress;
  final bool settled;
  final Widget Function(BuildContext context, double t) builder;

  @override
  Widget build(BuildContext context) {
    if (settled) return FilmStage(child: builder(context, 1));
    return FilmStage(
      child: AnimatedBuilder(
        animation: progress,
        builder: (context, _) => builder(context, progress.value),
      ),
    );
  }
}

/// The small "PLUS" pill, as on locked rows in the app.
class PlusScenePill extends StatelessWidget {
  const PlusScenePill(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: c.isDark ? 0.18 : 0.12),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Text(
        label.toUpperCase(),
        style: context.tt.labelSmall!.copyWith(
          color: c.accent,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

/// An icon in a soft round well.
class PlusSceneWell extends StatelessWidget {
  const PlusSceneWell(
    this.icon, {
    super.key,
    required this.color,
    this.size = 36,
  });
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color.withValues(alpha: context.pc.isDark ? .2 : .13),
      shape: BoxShape.circle,
    ),
    child: Icon(icon, size: size * .55, color: color),
  );
}

/// One line of a scene's list: an icon well, a title and an optional
/// second line, arriving as [p] goes from 0 to 1.
class PlusSceneRow extends StatelessWidget {
  const PlusSceneRow({
    super.key,
    required this.p,
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final double p;
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return FilmAppear(
      p,
      dy: 8,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xs),
        child: Row(
          children: [
            PlusSceneWell(icon, color: color, size: 32),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.tt.titleSmall,
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.bodySmall!.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: Space.sm),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

/// A one-line note with a small icon, such as "Worked out on this phone".
class PlusSceneNote extends StatelessWidget {
  const PlusSceneNote({
    super.key,
    required this.icon,
    required this.text,
    this.color,
  });
  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Row(
      children: [
        Icon(icon, size: 14, color: color ?? c.positive),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
          ),
        ),
      ],
    );
  }
}
