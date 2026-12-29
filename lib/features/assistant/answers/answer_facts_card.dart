/// The numbers behind an answer: a verdict ("can I afford it"), or labelled
/// figures with comparison bars (this month against last, what is free
/// today).
library;

import 'package:material_ui/material_ui.dart';

import '../../../core/ai/answer_card.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/widgets.dart';
import 'answer_list_card.dart' show AnswerSurface;
import 'answer_parts.dart' show AnswerAmountBox;

/// "Yes" / "Almost" / "Not yet" as a calm badge, coloured by state.
class AnswerVerdictBadge extends StatelessWidget {
  const AnswerVerdictBadge({super.key, required this.verdict});
  final AnswerVerdict verdict;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final (IconData icon, String word, Color tone) = switch (verdict) {
      AnswerVerdict.yes => (Icons.check_circle_rounded, 'Yes', c.positive),
      AnswerVerdict.almost => (Icons.adjust_rounded, 'Almost', c.warning),
      AnswerVerdict.notYet => (
        Icons.do_not_disturb_on_rounded,
        'Not yet',
        c.negative,
      ),
    };
    return Container(
      key: const Key('answer_verdict'),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.md,
        vertical: Space.xs + 2,
      ),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: c.isDark ? 0.18 : 0.12),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: tone),
          const SizedBox(width: 6),
          Text(
            word,
            style: context.tt.titleSmall?.copyWith(
              color: tone,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Labelled figures; the strong one in ink below a rule, bars scaled to
/// the largest bar on the card.
class AnswerFactsCard extends StatelessWidget {
  const AnswerFactsCard({super.key, required this.card, this.footer});
  final AnswerCard card;

  /// Shown under the figures (the card to pay with, for afford).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final dec = card.needsDecimals;
    final maxBar = card.facts
        .where((f) => f.bar)
        .fold<int>(0, (a, f) => (f.amountMinor ?? 0) > a ? f.amountMinor! : a);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnswerSurface(
      key: const Key('answer_facts_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (card.listTitle != null) ...[
            Text(
              card.listTitle!,
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: Space.sm),
          ],
          for (final f in card.facts) ...[
            if (f.strong && !f.bar)
              Divider(height: Space.md, thickness: 0.5, color: c.border),
            Padding(
              padding: EdgeInsets.symmetric(
                vertical: f.bar ? Space.sm : Space.xs + 2,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          f.label,
                          style: tt.bodyMedium?.copyWith(
                            color: f.strong ? c.textPrimary : c.textSecondary,
                            fontWeight: f.strong
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      if (f.amountMinor != null)
                        AnswerAmountBox(
                          child: AmountText(
                            f.amountMinor! / 100,
                            currency: card.currency,
                            size: f.strong ? 18 : 16,
                            decimals: dec,
                            animate: false,
                            weight: f.strong
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: f.strong ? c.textPrimary : c.textSecondary,
                          ),
                        )
                      else
                        Text(
                          f.text ?? '',
                          style: tt.titleSmall?.copyWith(
                            color: f.strong ? c.textPrimary : c.textSecondary,
                          ),
                        ),
                    ],
                  ),
                  if (f.bar && maxBar > 0) ...[
                    const SizedBox(height: Space.sm),
                    LayoutBuilder(
                      builder: (context, box) {
                        final frac = (f.amountMinor ?? 0) / maxBar;
                        return Stack(
                          children: [
                            Container(
                              height: 8,
                              width: box.maxWidth,
                              decoration: BoxDecoration(
                                color: c.surfaceElevated,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            TweenAnimationBuilder<double>(
                              tween: Tween(
                                begin: reduced ? frac : 0,
                                end: frac,
                              ),
                              duration: reduced ? Duration.zero : Motion.slow,
                              curve: Motion.curve,
                              builder: (_, v, _) => Container(
                                height: 8,
                                width: box.maxWidth * v,
                                decoration: BoxDecoration(
                                  color: f.strong ? c.accent : c.chartMuted,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (footer != null) ...[
            Divider(height: Space.lg, thickness: 0.5, color: c.border),
            footer!,
          ],
          const SizedBox(height: Space.xs),
        ],
      ),
    );
  }
}
