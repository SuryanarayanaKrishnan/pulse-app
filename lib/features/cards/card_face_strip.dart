import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../data/card_face_summary.dart';

/// The glance overlaid on a stacked card (#397). Every card shows a short
/// due pill on the right of its visible band, beside the product line and
/// clear of the card's name, so nothing is covered on a peeking card. The
/// card in front also carries the minimum, best use and utilisation, with
/// the cashback cap ring beside them.
///
/// Calm translucent ink keeps any card art readable; colour is only signal,
/// from the status tokens (docs/COLOUR.md): overdue or due today in the
/// negative ink, due soon in warning, paid up in positive. The card's own
/// art already names the bank, so no logo is drawn over it.
class CardFaceStrip extends StatelessWidget {
  const CardFaceStrip({
    super.key,
    required this.summary,
    this.expanded = false,
  });
  final CardFaceSummary summary;

  /// The fully visible card also carries the minimum, best use, utilisation
  /// and cap ring; peeking cards keep only the due pill.
  final bool expanded;

  /// Status inks for text on the dark translucent pill: the dark-surface
  /// tokens, which keep at least 4.5:1 on it in light and dark mode.
  static const _ink = PulseColors.sageDark;

  /// Where the product line sits on a card face: the pill shares its row.
  static const double bandTop = 31;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final dueColor = switch (s.state) {
      CardDueState.overdue || CardDueState.dueToday => _ink.negative,
      CardDueState.dueSoon => _ink.warning,
      CardDueState.nothingDue => _ink.positive,
      _ => Colors.white,
    };
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.md, bandTop, Space.md, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 190),
            child: _Pill(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (s.benefitReady) ...[
                    Container(
                      key: const Key('benefit_ready_dot'),
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: _ink.positive,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: Text(
                      s.dueChip,
                      key: const Key('card_face_due_chip'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: scaler,
                      style: TextStyle(
                        color: dueColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            const SizedBox(height: Space.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 250),
                    child: _Pill(
                      key: const Key('card_face_expanded'),
                      round: false,
                      child: Text(
                        [
                          if (s.state != CardDueState.nothingDue &&
                              s.minLabel != 'Min on statement')
                            s.minLabel,
                          if (s.bestFor.isNotEmpty)
                            'Best for ${s.bestFor.take(2).join(', ')}',
                          'Utilisation\u00A0${(s.utilisation * 100).round()}%',
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        textScaler: scaler,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ),
                ),
                if (s.capRing != null) ...[
                  const SizedBox(width: Space.sm),
                  _CapRing(value: s.capRing!, label: s.capLabel),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.child, this.round = true});
  final Widget child;
  final bool round;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: Space.sm + 1, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(round ? 999 : 10),
    ),
    child: child,
  );
}

/// How much of the cashback cap is used, on the card in front.
class _CapRing extends StatelessWidget {
  const _CapRing({required this.value, required this.label});
  final double value;
  final String label;

  @override
  Widget build(BuildContext context) {
    const ink = CardFaceStrip._ink;
    final colour = value >= 1
        ? ink.negative
        : value >= 0.8
        ? ink.warning
        : Colors.white;
    return Semantics(
      label: label,
      child: Container(
        width: 34,
        height: 34,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          shape: BoxShape.circle,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CircularProgressIndicator(
              key: const Key('card_face_cap_ring'),
              value: value.clamp(0.0, 1.0).toDouble(),
              strokeWidth: 3,
              backgroundColor: Colors.white.withValues(alpha: 0.3),
              valueColor: AlwaysStoppedAnimation(colour),
            ),
            Center(
              child: ExcludeSemantics(
                child: Text(
                  '${(value.clamp(0.0, 1.0) * 100).round()}',
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
