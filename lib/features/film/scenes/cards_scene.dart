import 'package:material_ui/material_ui.dart';

import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/money.dart';
import '../film_kit.dart';
import 'film_demo.dart';
import 'scene_frame.dart';

/// Chapter 2 (#673): the demo household's card faces fan out from one stack
/// into a list, and beside each lands what is owed of its limit, when the
/// bill is due and the cashback earned this cycle.
class CardsScene extends StatelessWidget {
  const CardsScene({super.key, required this.progress, required this.settled});

  final Animation<double> progress;
  final bool settled;

  /// Each card face, drawn at this share of a [FilmMiniCard].
  static const faceScale = .6;
  static const _faceW = 208 * faceScale;
  static const _faceH = 124 * faceScale;
  static const _rowH = 96.0;
  static const _rowGap = 16.0;

  /// Where card [i] has fanned out to, and when its row is complete.
  static double rowTop(int i) => i * (_rowH + _rowGap);
  static double landsAt(int i) => .34 + i * .08;

  @override
  Widget build(BuildContext context) =>
      SceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final faces = <Widget>[];
    // Drawn last card first, so the first card sits on top of the stack.
    for (var i = filmCards.length - 1; i >= 0; i--) {
      final card = filmCards[i];
      final fan = seg(t, .06 + i * .08, .26 + i * .08);
      // In the stack each card peeks out a little above the one on top,
      // turned a touch (its chip edge shows, never its name), then it
      // slides down into its own row.
      final stackTop = (_rowH - _faceH) / 2 + 12 - i * 6.0;
      final top =
          stackTop + (rowTop(i) + (_rowH - _faceH) / 2 - stackTop) * fan;
      final turn = (i * .04) * (1 - fan);
      faces.add(
        Positioned(
          left: 0,
          top: top,
          width: _faceW,
          height: _faceH,
          child: Transform.rotate(
            angle: turn,
            child: FittedBox(
              child: FilmMiniCard(
                name: card.name,
                tint: card.tint(c),
                last4: card.last4,
              ),
            ),
          ),
        ),
      );
    }
    return FilmStage(
      child: Stack(
        children: [
          for (var i = 0; i < filmCards.length; i++)
            Positioned(
              left: _faceW + Space.md,
              right: 0,
              top: rowTop(i),
              height: _rowH,
              child: FilmAppear(
                seg(t, landsAt(i) - .12, landsAt(i)),
                dx: -10,
                dy: 0,
                child: _Facts(
                  key: Key('film_cards_row_$i'),
                  card: filmCards[i],
                ),
              ),
            ),
          // The stack fades in as one, so no card shows through another.
          Positioned.fill(
            child: Opacity(
              opacity: seg(t, 0, .08, Curves.linear),
              child: Stack(children: faces),
            ),
          ),
        ],
      ),
    );
  }
}

/// What is owed, when it is due and what it earned, for one card.
class _Facts extends StatelessWidget {
  const _Facts({super.key, required this.card});
  final FilmDemoCard card;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final dueColor = card.dueSoon ? c.warning : c.textSecondary;
    // Shrinks as a whole, never spills, if a fallback font runs wider.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: aedWhole(card.owed),
                  style: PulseTheme.amount(
                    c.textPrimary,
                    size: 17,
                    weight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: ' of ${Money.number(card.limit)}',
                  style: context.tt.bodySmall,
                ),
              ],
            ),
            maxLines: 1,
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.fromLTRB(6, 2, 8, 2),
            decoration: BoxDecoration(
              color: (card.dueSoon ? c.warning : c.textTertiary).withValues(
                alpha: c.isDark ? .18 : .12,
              ),
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.event_outlined, size: 13, color: dueColor),
                const SizedBox(width: 4),
                Text(
                  card.dueLabel,
                  style: context.tt.labelSmall!.copyWith(
                    color: card.dueSoon ? c.ink : c.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '+${aedFils(card.cashback)} cashback',
            maxLines: 1,
            style: context.tt.bodySmall!.copyWith(
              color: c.positive,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
