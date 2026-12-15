import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/bank_mark.dart';
import '../../data/card_face_summary.dart';

/// The identity + money header of a stacked card. It OWNS the top band:
/// bank logo, issuer and product on the first row, due pill on the
/// second, best-use only on the fully visible card. The face beneath
/// prints no identity when stacked (CardFace.stackedHeader), so nothing
/// can overlap — the 2026-12-13 screenshot had the due pill drawn over
/// the printed issuer name and the best-use pill over the product.
class CardFaceStrip extends StatelessWidget {
  const CardFaceStrip({
    super.key,
    required this.summary,
    this.issuer,
    this.product,
    this.expanded = false,
  });
  final CardFaceSummary summary;
  final String? issuer;
  final String? product;

  /// The fully visible card also carries best-use + utilisation.
  final bool expanded;

  /// Status inks from #425: dark-surface tokens keep >=4.5:1 on the pill.
  static const _ink = PulseColors.sageDark;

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
    Widget pill(String text, Color color, {Key? key, bool dot = false}) =>
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dot) ...[
                Container(
                  key: const Key('benefit_ready_dot'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _ink.positive,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  text,
                  key: key,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: scaler,
                  style: TextStyle(
                    color: color,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.md, Space.sm + 2, Space.md, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (issuer != null) ...[
                BankMark(issuer: issuer!, size: 34),
                const SizedBox(width: Space.sm),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      issuer ?? '',
                      key: const Key('card_face_issuer'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: scaler,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                        shadows: [Shadow(color: Colors.black45, blurRadius: 3)],
                      ),
                    ),
                    if (product != null && product!.isNotEmpty)
                      Text(
                        product!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: scaler,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          height: 1.15,
                          shadows: const [
                            Shadow(color: Colors.black45, blurRadius: 3),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (s.capRing != null) ...[
                const SizedBox(width: Space.sm),
                Semantics(
                  label: s.capLabel,
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          key: const Key('card_face_cap_ring'),
                          value: s.capRing,
                          strokeWidth: 3.5,
                          backgroundColor: Colors.white.withValues(alpha: 0.35),
                          valueColor: AlwaysStoppedAnimation(
                            s.capRing! >= 1
                                ? _ink.negative
                                : s.capRing! >= 0.8
                                ? _ink.warning
                                : Colors.white,
                          ),
                        ),
                        Center(
                          child: Text(
                            '${(s.capRing! * 100).round()}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              shadows: [
                                Shadow(color: Colors.black54, blurRadius: 3),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: Space.sm),
          pill(
            '${s.dueChip} · ${s.minLabel}',
            dueColor,
            key: const Key('card_face_due_chip'),
            dot: s.benefitReady,
          ),
          if (expanded) ...[
            const SizedBox(height: Space.sm),
            // The fully visible card explains its own shorthand: the cap
            // ring's bare percentage gets its words ("AED 89 cap left")
            // and the benefit dot becomes "Benefit ready". Two pills at
            // most — a third row would sit on the printed card number —
            // in a Wrap, so large text wraps instead of truncating.
            Wrap(
              key: const Key('card_face_expanded'),
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                if (s.bestFor.isNotEmpty || s.benefitReady)
                  pill(
                    [
                      if (s.bestFor.isNotEmpty)
                        'Best for ${s.bestFor.take(2).join(', ')}',
                      if (s.benefitReady) 'Benefit ready',
                    ].join(' · '),
                    Colors.white,
                    key: s.benefitReady
                        ? const Key('card_face_benefit_ready')
                        : null,
                    dot: s.benefitReady,
                  ),
                pill(
                  '${s.capLabel} · Utilisation '
                  '${(s.utilisation * 100).round()}%',
                  s.capRing != null && s.capRing! >= 1
                      ? _ink.negative
                      : Colors.white,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
