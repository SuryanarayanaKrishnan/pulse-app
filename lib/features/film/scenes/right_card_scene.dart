import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'film_demo.dart';
import 'scene_frame.dart';

/// Chapter 4 (#674): at the supermarket Pulse names the card that earns
/// most, shows what it earns against another card, and then reminds you
/// that the same card's bill is due soon.
///
/// The tour's right-card moment shows only the first half and on cards of
/// its own, so this scene is drawn from the same parts (its alert panel,
/// [FilmMiniCard], [FilmFigure]) with the demo household's cards.
class RightCardScene extends StatelessWidget {
  const RightCardScene({
    super.key,
    required this.progress,
    required this.settled,
  });

  final Animation<double> progress;
  final bool settled;

  static const _cardTop = 68.0;
  static const _figuresTop = 198.0;

  @override
  Widget build(BuildContext context) =>
      SceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final best = filmCards[filmBestCard];
    final ask = seg(t, .04, .16);
    final card = seg(t, .18, .32);
    final money = seg(t, .34, .46);
    final remind = seg(t, .58, .72);
    // A soft lift as the card arrives, like a tap at the till.
    final lift = seg(t, .24, .40, Curves.easeOut);

    return FilmStage(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: FilmAppear(
              ask,
              dy: -12,
              child: _Note(
                key: const Key('film_right_card_pick'),
                icon: Icons.bolt_rounded,
                tone: c.accent,
                title: 'Supermarket · ${aedWhole(filmShopAmount)}',
                subtitle: 'Pay with ${best.name} ••${best.last4}',
              ),
            ),
          ),
          Positioned(
            left: (300 - 208) / 2,
            top: _cardTop + 4 * (1 - lift),
            child: Opacity(
              opacity: card,
              child: Transform.translate(
                offset: Offset(48 * (1 - card), 0),
                child: FilmMiniCard(
                  name: best.name,
                  tint: best.tint(c),
                  last4: best.last4,
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: _figuresTop,
            child: FilmAppear(
              money,
              dy: 8,
              child: Row(
                key: const Key('film_right_card_figures'),
                children: [
                  Expanded(
                    child: FilmFigure(
                      label: 'This card earns',
                      value: '+${aedFils(filmBestEarn)}',
                      color: c.positive,
                    ),
                  ),
                  Expanded(
                    child: FilmFigure(
                      label: 'Another card',
                      value: aedFils(filmOtherEarn),
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: FilmAppear(
              remind,
              dy: 12,
              child: _Note(
                key: const Key('film_right_card_reminder'),
                icon: Icons.notifications_active_outlined,
                tone: c.warning,
                title: '${best.name} bill ${best.dueLabel.toLowerCase()}',
                subtitle: '${aedWhole(best.owed)} · ••${best.last4}',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A quiet notification-style panel: a tinted icon, a title and a line.
class _Note extends StatelessWidget {
  const _Note({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    required this.subtitle,
  });
  final IconData icon;
  final Color tone;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.md,
        vertical: Space.sm + 2,
      ),
      decoration: filmPanel(c)
          .copyWith(borderRadius: BorderRadius.circular(Radii.md + 2)),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: tone.withValues(alpha: .14),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: tone),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.titleSmall,
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.tt.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
