import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/bank_mark.dart';
import '../../data/card_face_summary.dart';

/// The glance strip overlaid on a stacked card's visible top edge: due pill
/// (countdown + total, or Paid up / Overdue), minimum due, cashback cap
/// ring, and a benefit-ready dot. Calm translucent ink so any card art
/// stays readable in light and dark; colour only as signal (overdue red,
/// due-soon amber, cap ring accent, benefit dot positive).
class CardFaceStrip extends StatelessWidget {
  const CardFaceStrip({
    super.key,
    required this.summary,
    this.issuer,
    this.expanded = false,
  });
  final CardFaceSummary summary;

  /// Issuer for the bank logo on the face (Logo.dev, monogram fallback).
  final String? issuer;

  /// The fully visible card also carries best-use + utilisation; peeking
  /// cards keep only the top-edge pill so nothing is clipped (#397).
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final dueColor = switch (s.state) {
      CardDueState.overdue || CardDueState.dueToday => const Color(0xFFFF8A80),
      CardDueState.dueSoon => const Color(0xFFFFD180),
      CardDueState.nothingDue => const Color(0xFFA5D6A7),
      _ => Colors.white,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (issuer != null) ...[
                BankPlate(issuer: issuer!, height: 26),
                const SizedBox(width: Space.sm),
              ],
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.sm + 2,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (s.benefitReady) ...[
                        Container(
                          key: const Key('benefit_ready_dot'),
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Color(0xFF69F0AE),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          '${s.dueChip} · ${s.minLabel}',
                          key: const Key('card_face_due_chip'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textScaler: MediaQuery.textScalerOf(context)
                              .clamp(maxScaleFactor: 1.3),
                          style: TextStyle(
                            color: dueColor,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (s.capRing != null) ...[
                const SizedBox(width: Space.sm),
                Semantics(
                  label: s.capLabel,
                  child: SizedBox(
                    width: 30,
                    height: 30,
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
                                ? const Color(0xFFFF8A80)
                                : s.capRing! >= 0.8
                                ? const Color(0xFFFFD180)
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
          if (expanded) ...[
            const SizedBox(height: Space.sm),
            Container(
              key: const Key('card_face_expanded'),
              padding: const EdgeInsets.symmetric(
                horizontal: Space.sm + 2,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                [
                  if (s.bestFor.isNotEmpty)
                    'Best for ${s.bestFor.take(3).join(', ')}',
                  'Utilisation ${(s.utilisation * 100).round()}%',
                  s.capLabel,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.3),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
