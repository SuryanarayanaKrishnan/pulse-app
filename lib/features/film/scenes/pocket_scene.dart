import 'package:material_ui/material_ui.dart';

import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/forest_card.dart';
import '../../home/home_pocket.dart';
import '../film_kit.dart';
import 'film_demo.dart';
import 'scene_frame.dart';

/// Chapter 3 (#674): Home's own "Green pocket" (design B). The real
/// [HomePocket] with the real [ForestCard] and [SplitAmount] in it: bills,
/// card dues and goals come off one after another, the free amount and the
/// safe pace per day count down with them, and the number lands.
///
/// Home's hero and its footer read live providers, so the scene fills the
/// same widgets with [filmBalance] and friends instead; the type, sizes and
/// colours are the ones `_SafeHero` and `_HeroFooter` use.
class PocketScene extends StatelessWidget {
  const PocketScene({super.key, required this.progress, required this.settled});

  final Animation<double> progress;
  final bool settled;

  /// When each part comes off: bills, card dues, goals.
  static const takes = [(.10, .26), (.28, .44), (.46, .62)];

  @override
  Widget build(BuildContext context) =>
      SceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final on = c.onBand;
    final mint = on.accent;
    final parts = [
      ('Bills', filmBills),
      ('Card dues', filmCardDues),
      ('Goals', filmGoals),
    ];
    var free = filmBalance;
    final shown = <double>[];
    for (var i = 0; i < parts.length; i++) {
      final p = seg(t, takes[i].$1, takes[i].$2);
      shown.add(p);
      free -= parts[i].$2 * p;
    }
    final perDay = safePerDay(free).roundToDouble();
    final style = context.tt.bodySmall?.copyWith(color: c.textSecondary);
    final strong = TextStyle(
      color: c.textPrimary,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final card = ForestCard(
      radius: HomePocket.radius,
      margin: EdgeInsets.zero,
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.gutter,
          Space.lg,
          Space.gutter,
          Space.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Safe pace per day',
              style: context.tt.labelLarge?.copyWith(
                color: mint,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: SplitAmount(
                perDay,
                key: const Key('film_pocket_amount'),
                color: on.textPrimary,
                currencyColor: mint,
              ),
            ),
            const SizedBox(height: Space.xs),
            Text(
              'Nothing spent yet today — the full amount is yours.',
              style: context.tt.bodyMedium?.copyWith(
                color: on.textSecondary,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );

    final footer = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: aedWhole(free), style: strong),
              const TextSpan(
                text: ' free until payday ($filmDaysLeft\u00A0days), after',
              ),
            ],
          ),
          key: const Key('film_pocket_free'),
          style: style,
        ),
        const SizedBox(height: Space.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < parts.length; i++)
              Expanded(
                child: FilmAppear(
                  shown[i],
                  dy: 6,
                  child: _Figure(parts[i].$1, parts[i].$2),
                ),
              ),
          ],
        ),
      ],
    );

    // The pocket takes its own height, centred on the stage, and shrinks
    // as a whole if a fallback font ever makes it taller than the stage.
    return FilmStage(
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: FilmStage.defaultWidth,
            child: HomePocket(card: card, child: footer),
          ),
        ),
      ),
    );
  }
}

/// A label over an amount, as Home's pocket shows bills, card dues and
/// goals.
class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);
  final String label;
  final double value;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.only(right: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.tt.bodySmall, maxLines: 1),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              aedWhole(value),
              style: PulseTheme.amount(c.textPrimary, size: 15),
            ),
          ),
        ],
      ),
    );
  }
}
