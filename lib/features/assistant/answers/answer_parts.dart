/// The small pieces of a structured Ask Pulse answer: the lead sentence,
/// the hero figure, chips, the provenance line and "How I worked this out".
/// Pulse palette only (context.pc); amounts use tabular figures.
library;

import 'package:material_ui/material_ui.dart';

import '../../../core/ai/answer_builders.dart' show dateRange;
import '../../../core/ai/answer_card.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/widgets.dart';

/// One sentence, key facts in bold: "**2 payments**, both on **17 Dec**."
class AnswerLead extends StatelessWidget {
  const AnswerLead({super.key, required this.parts});
  final List<LeadPart> parts;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final base = context.tt.titleMedium?.copyWith(
      color: c.textPrimary,
      fontWeight: FontWeight.w400,
      height: 1.35,
    );
    return Text.rich(
      key: const Key('answer_lead'),
      TextSpan(
        style: base,
        children: [
          for (final p in parts)
            TextSpan(
              text: p.text,
              style: p.bold
                  ? const TextStyle(fontWeight: FontWeight.w700)
                  : null,
            ),
        ],
      ),
    );
  }
}

/// Small-caps label with its range, the big figure, one line of context.
class AnswerHero extends StatelessWidget {
  const AnswerHero({super.key, required this.card});
  final AnswerCard card;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final ctx = card.heroContext;
    final setAside = ctx != null && ctx.startsWith('Already set aside');
    return Semantics(
      container: true,
      child: Column(
        key: const Key('answer_hero'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            card.eyebrow,
            style: tt.labelSmall?.copyWith(
              color: c.textSecondary,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: Space.xs),
          AmountText(
            card.heroMinor / 100,
            key: const Key('answer_hero_amount'),
            currency: card.currency,
            size: 44,
            decimals: card.needsDecimals,
            animate: false,
          ),
          if (ctx != null) ...[
            const SizedBox(height: Space.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (setAside) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: c.positive,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    ctx,
                    style: tt.bodyMedium?.copyWith(color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A rounded chip: a filter ("All 2", selected tint) or a follow-up
/// (mint tint). 44pt tall tap target, label never cut at large text.
class AnswerChip extends StatelessWidget {
  const AnswerChip(
    this.label, {
    super.key,
    this.selected = false,
    this.followUp = false,
    this.icon,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final bool followUp;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tinted = selected || followUp;
    final fg = tinted ? c.ink : c.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      child: Pressable(
        onTap: () {
          Haptics.tap();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.md,
              vertical: Space.sm,
            ),
            decoration: BoxDecoration(
              color: selected
                  ? c.accent.withValues(alpha: c.isDark ? 0.30 : 0.20)
                  : followUp
                  ? c.accent.withValues(alpha: c.isDark ? 0.18 : 0.12)
                  : null,
              borderRadius: BorderRadius.circular(Radii.pill),
              border: tinted ? null : Border.all(color: c.border, width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    style: context.tt.bodyMedium?.copyWith(
                      color: fg,
                      fontWeight: tinted ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "FROM YOUR CARD BILLS + SUBSCRIPTIONS · 16–30 DEC".
class AnswerProvenance extends StatelessWidget {
  const AnswerProvenance({super.key, required this.card});
  final AnswerCard card;

  @override
  Widget build(BuildContext context) {
    final range = card.from != null && card.to != null
        ? ' · ${dateRange(card.from!, card.to!)}'
        : '';
    return Text(
      '${card.provenance}$range'.toUpperCase(),
      key: const Key('answer_provenance'),
      style: context.tt.labelSmall?.copyWith(
        color: context.pc.textSecondary,
        letterSpacing: 1.2,
        height: 1.5,
      ),
    );
  }
}

/// "How I worked this out · N checks · 0.9s", folded. Open, it lists what
/// was checked (the card's own workings, with real counts, else the steps
/// that ran) and how sure the numbers are.
class AnswerHowWorked extends StatefulWidget {
  const AnswerHowWorked({
    super.key,
    required this.steps,
    this.elapsed,
    this.confidence,
  });
  final List<String> steps;
  final Duration? elapsed;
  final String? confidence;

  @override
  State<AnswerHowWorked> createState() => _AnswerHowWorkedState();
}

class _AnswerHowWorkedState extends State<AnswerHowWorked> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    if (widget.steps.isEmpty) return const SizedBox.shrink();
    final c = context.pc;
    final tt = context.tt;
    final e = widget.elapsed;
    final secs = e == null
        ? ''
        : ' · ${(e.inMilliseconds / 1000).toStringAsFixed(e.inMilliseconds < 10000 ? 1 : 0)}s';
    final n = widget.steps.length;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: Pressable(
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              key: const Key('answer_how_worked'),
              constraints: const BoxConstraints(minHeight: 44),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.md + 2,
                  vertical: Space.sm,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.pill),
                  border: Border.all(color: c.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_rounded, size: 18, color: c.positive),
                    const SizedBox(width: Space.sm),
                    Flexible(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: 'How I worked this out',
                              style: tt.bodyMedium,
                            ),
                            TextSpan(
                              text: '   $n check${n == 1 ? '' : 's'}$secs',
                              style: tt.bodySmall?.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.xs),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: reduced ? Duration.zero : Motion.fast,
                      child: Icon(
                        Icons.expand_more_rounded,
                        size: 20,
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: reduced ? Duration.zero : Motion.base,
          curve: Motion.curve,
          alignment: Alignment.topLeft,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  key: const Key('answer_how_worked_steps'),
                  padding: const EdgeInsets.fromLTRB(
                    Space.sm,
                    Space.md,
                    Space.sm,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, s) in widget.steps.indexed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: Space.sm),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 22,
                                child: Text(
                                  '${i + 1}',
                                  style: tt.labelMedium?.copyWith(
                                    color: c.accent,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Expanded(child: Text(s, style: tt.bodySmall)),
                            ],
                          ),
                        ),
                      Text(
                        '${widget.confidence == null ? '' : '${widget.confidence}. '}'
                        'Worked out on this phone from your records, not by '
                        'the model.',
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// Caps an amount at about 40% of the screen width: it keeps its natural
/// size when there is room and shrinks (AmountText scales down) rather than
/// overflow next to a long name at large text.
class AnswerAmountBox extends StatelessWidget {
  const AnswerAmountBox({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.sizeOf(context).width * 0.42,
    ),
    child: child,
  );
}
