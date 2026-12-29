/// A structured Ask Pulse answer, top to bottom: the lead sentence, the
/// hero figure, the body (list, verdict or figures), where the numbers came
/// from, "How I worked this out", and 1–3 follow-ups.
///
/// Everything shown comes from the [AnswerCard] the rules built from the
/// person's records; this widget only lays it out.
library;

import 'package:material_ui/material_ui.dart';

import '../../../core/ai/answer_card.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/bank_mark.dart';
import 'answer_facts_card.dart';
import 'answer_list_card.dart';
import 'answer_parts.dart';

class AnswerView extends StatelessWidget {
  const AnswerView({
    super.key,
    required this.card,
    this.checks = const [],
    this.elapsed,
    required this.onPick,
    this.onCorrect,
  });
  final AnswerCard card;

  /// The steps that ran, used when the card lists no workings of its own.
  final List<String> checks;
  final Duration? elapsed;
  final void Function(String) onPick;

  /// Null where a correction could not be acted on (no model).
  final VoidCallback? onCorrect;

  @override
  Widget build(BuildContext context) {
    final steps = card.workings.isNotEmpty ? card.workings : checks;
    return Column(
      key: const Key('assistant_answer_card'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The verdict leads ("Almost"), then the sentence that explains it.
        if (card.verdict != null) ...[
          AnswerVerdictBadge(verdict: card.verdict!),
          const SizedBox(height: Space.md),
        ],
        AnswerLead(parts: card.leadParts),
        if (card.showHero) ...[
          const SizedBox(height: Space.lg),
          AnswerHero(card: card),
        ],
        const SizedBox(height: Space.lg),
        _body(context),
        const SizedBox(height: Space.lg),
        AnswerProvenance(card: card),
        const SizedBox(height: Space.md),
        AnswerHowWorked(
          steps: steps,
          elapsed: elapsed,
          confidence: card.confidence,
        ),
        const SizedBox(height: Space.md),
        Wrap(
          key: const Key('answer_follow_ups'),
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final f in card.followUps.take(3))
              AnswerChip(f, followUp: true, onTap: () => onPick(f)),
            if (onCorrect != null)
              AnswerChip(
                'That’s not right',
                icon: Icons.flag_outlined,
                onTap: onCorrect!,
              ),
          ],
        ),
      ],
    );
  }

  Widget _body(BuildContext context) {
    // One payment and nothing before it: the hero already says it all; an
    // empty list would only read "Nothing here." under it.
    if (card.facts.isEmpty && card.rows.isEmpty) return const SizedBox.shrink();
    if (card.facts.isEmpty) return AnswerListCard(card: card);
    // Afford: the card to pay with sits under the numbers.
    final pick = card.rows
        .where((r) => r.kind == AnswerRowKind.bank)
        .firstOrNull;
    return AnswerFactsCard(
      card: card,
      footer: pick == null ? null : _PayWith(row: pick),
    );
  }
}

class _PayWith extends StatelessWidget {
  const _PayWith({required this.row});
  final AnswerRow row;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xs),
      child: Row(
        children: [
          BankMark(issuer: row.issuer ?? row.name, size: 40),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.detail ?? '',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                Text(
                  row.name,
                  style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
          if (row.trailingLabel != null)
            Flexible(
              child: Text(
                row.trailingLabel!,
                textAlign: TextAlign.end,
                style: tt.titleSmall?.copyWith(color: c.accent),
              ),
            ),
        ],
      ),
    );
  }
}
