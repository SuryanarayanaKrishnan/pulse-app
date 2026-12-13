import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/bank_mark.dart';
import '../../data/card_face_summary.dart';

/// Reserved header zone on a stacked card face — NOT an overlay. The face
/// suppresses its printed bank/product/tier text (`reservedHeader`), and
/// this row owns the top zone: real bank logo, issuer + product, due
/// amount/countdown, cap ring. Peeking cards show exactly this row;
/// the expanded card adds one best-use line below it, still clear of the
/// chip (which moves down in reserved mode). Nothing overlaps, ever.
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
    const shadow = [Shadow(color: Colors.black54, blurRadius: 4)];
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.md, 10, Space.md, 0),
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                        shadows: shadow,
                      ),
                    ),
                    if (product != null && product!.isNotEmpty)
                      Text(
                        product!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          height: 1.15,
                          shadows: shadow,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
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
                            const SizedBox(width: 5),
                          ],
                          Text(
                            s.dueChip,
                            key: const Key('card_face_due_chip'),
                            maxLines: 1,
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              color: dueColor,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                              shadows: shadow,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        s.minLabel,
                        maxLines: 1,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          height: 1.15,
                          shadows: shadow,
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
                              shadows: shadow,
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
            const SizedBox(height: 6),
            Text(
              key: const Key('card_face_expanded'),
              [
                if (s.bestFor.isNotEmpty)
                  'Best for ${s.bestFor.take(3).join(', ')}',
                'Utilisation ${(s.utilisation * 100).round()}%',
                s.capLabel,
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.88),
                fontSize: 12,
                fontWeight: FontWeight.w600,
                shadows: shadow,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
