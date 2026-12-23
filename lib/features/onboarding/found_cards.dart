import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/everything_found.dart';
import '../../core/engine/habit_model.dart' show dubaiHour;
import '../../core/engine/recurring_plan.dart' show RecChoice;
import '../../core/engine/subscriptions.dart';
import '../../core/engine/superapps.dart';
import '../../core/learning/learning_controller.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/utils/text_scale.dart';
import '../../core/widgets/widgets.dart';
import '../../data/everything_found_providers.dart';
import '../../data/learning_hooks.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/recurring_providers.dart';
import '../categories/category_picker.dart';
import '../recurring/recurring_screen.dart' show cadenceLabel;
import '../recurring/stop_hint.dart';
import '../transactions/payment_amount.dart';
import '../transactions/recategorise_sheet.dart';

/// "Mon 7 Dec".
String foundDay(CalDate d) =>
    DateFormat('EEE d MMM').format(DateTime(d.year, d.month, d.day));

/// The categories offered on an answer card when the merchant is not a
/// super-app with its own candidates: the everyday ones people mean most.
const answerDefaults = ['groceries', 'dining', 'shopping', 'transport'];

/// Category slugs offered for [tx]: a super-app's own candidates, ranked by
/// this person's habits, else the everyday set. The current category is
/// left out (it has its own "Looks right").
List<String> answerChoicesFor(WidgetRef ref, Transaction tx) {
  final sa = superAppFor(tx.merchant);
  final chips = sa == null
      ? const <String>[]
      : chipsFor(
          tx.merchant,
          ranked: [
            for (final g
                in ref
                    .read(merchantMemoryProvider)
                    .habits
                    .rank(
                      sa.key,
                      (tx.amount * 100).round(),
                      dubaiHour(tx.date),
                    ))
              g.category,
          ],
        );
  return [
    for (final s in chips.isEmpty ? answerDefaults : chips)
      if (s != tx.category.id) s,
  ].take(4).toList();
}

SpendCategory _cat(String slug) =>
    SpendCategory.byId(slug) ?? SpendCategory.other;

/// Applies the person's answer: the same recategorise flow as the payment's
/// own sheet (which asks "just this one, or remember for this merchant"
/// and teaches on-device learning), then marks it looked at.
Future<void> answerWhatItWas(
  BuildContext context,
  WidgetRef ref,
  Transaction tx,
  SpendCategory picked,
) async {
  final repo = ref.read(repositoryProvider);
  if (picked != tx.category) {
    final scoped = await recategoriseWithScope(
      context,
      ref,
      tx: tx,
      to: picked,
    );
    if (!scoped) {
      await repo.recategorise(tx.id, picked);
      unawaited(
        recordConfirmedCategory(
          ref.read(learningControllerProvider),
          tx,
          picked,
        ),
      );
      unawaited(
        rememberCategoryChoice(
          ref.read(merchantMemoryProvider),
          tx,
          picked,
          fix: true,
        ),
      );
    }
  } else {
    // "Looks right": a confirmation is a lesson too.
    unawaited(
      recordConfirmedCategory(ref.read(learningControllerProvider), tx, picked),
    );
  }
  await repo.setReviewed([tx.id], true);
  Haptics.success();
  invalidateLedger(ref);
}

/// "Needs a look": what Pulse was unsure about, biggest first, each with a
/// one-tap answer card. Shows three, then the rest on request.
class NeedsALookSection extends StatefulWidget {
  const NeedsALookSection(this.view, {super.key});
  final FoundView view;

  @override
  State<NeedsALookSection> createState() => _NeedsALookSectionState();
}

class _NeedsALookSectionState extends State<NeedsALookSection> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final items = [
      for (final e in widget.view.model.needsALook)
        if (widget.view.txById[e.id] case final tx?) (e, tx),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    final shown = _all ? items : items.take(3).toList();
    return Column(
      key: const Key('found-needs-a-look'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader('Needs a look · ${items.length}'),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            0,
            Space.gutter,
            Space.md,
          ),
          child: Text(
            'Pulse was not sure about these. One tap each, and it '
            'remembers next time.',
            style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
          ),
        ),
        for (final (e, tx) in shown)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              0,
              Space.gutter,
              Space.md,
            ),
            child: AnswerCard(entry: e, tx: tx),
          ),
        if (items.length > 3)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Align(
              alignment: Alignment.centerLeft,
              // Disclosure goes both ways: expanding a long queue must
              // not trap the rest of the screen below it.
              child: TextAction(
                _all ? 'Show fewer' : 'Show all ${items.length}',
                key: const Key('found-needs-all'),
                onTap: () => setState(() => _all = !_all),
              ),
            ),
          ),
      ],
    );
  }
}

/// "Tell us what it was": one payment Pulse is unsure about, with the
/// likely categories as one-tap answers.
class AnswerCard extends ConsumerWidget {
  const AnswerCard({super.key, required this.entry, required this.tx});
  final FoundEntry entry;
  final Transaction tx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final choices = answerChoicesFor(ref, tx);
    final known = entry.categorised;
    // Large text: the amount goes under the day, so neither is cut short.
    final stacked = context.largeText;
    final amount = Text(
      paymentAmountText(tx, sign: true),
      style: PulseTheme.amount(tx.isIncome ? c.positive : c.textPrimary),
    );
    return SurfaceCard(
      key: Key('answer-${tx.id}'),
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MerchantMark.forTx(tx, size: 36),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tx.merchant,
                      style: context.tt.titleSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${foundDay(entry.date)} · '
                      '${known ? 'Looks like ${tx.category.label}' : 'No category yet'}',
                      style: context.tt.bodySmall,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (stacked) ...[
                      const SizedBox(height: Space.xs),
                      FittedBox(fit: BoxFit.scaleDown, child: amount),
                    ],
                  ],
                ),
              ),
              if (!stacked) ...[
                const SizedBox(width: Space.sm),
                Flexible(
                  flex: 0,
                  child: FittedBox(fit: BoxFit.scaleDown, child: amount),
                ),
              ],
            ],
          ),
          const SizedBox(height: Space.md),
          Text('Tell us what it was', style: context.tt.labelLarge),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (known)
                Pill(
                  'Looks right',
                  key: Key('answer-ok-${tx.id}'),
                  icon: Icons.check_rounded,
                  onTap: () => answerWhatItWas(context, ref, tx, tx.category),
                ),
              for (final slug in choices)
                Pill(
                  _cat(slug).label,
                  key: Key('answer-$slug-${tx.id}'),
                  leading: CategoryIcon(_cat(slug), size: 16),
                  onTap: () => answerWhatItWas(context, ref, tx, _cat(slug)),
                ),
              Pill(
                'Something else',
                key: Key('answer-more-${tx.id}'),
                icon: Icons.more_horiz_rounded,
                onTap: () async {
                  final picked = await pickCategory(
                    context,
                    selected: tx.category,
                    title: 'What was it?',
                  );
                  if (picked == null || !context.mounted) return;
                  await answerWhatItWas(context, ref, tx, picked);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Subscriptions renewing in the next 7 days, each with "Keep it" (confirms
/// it as a subscription) and "How to cancel" (where it is stopped).
class RenewalsCard extends ConsumerWidget {
  const RenewalsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(foundRenewalsProvider).value ?? const <SubItem>[];
    if (items.isEmpty) return const SizedBox.shrink();
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.section,
        Space.gutter,
        0,
      ),
      child: SurfaceCard(
        key: const Key('found-renewals'),
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.event_repeat_rounded, size: 20, color: c.accent),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    'Renewing in the next 7 days',
                    style: context.tt.titleMedium,
                  ),
                ),
              ],
            ),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const Hairline(),
              RenewalRow(items[i]),
            ],
          ],
        ),
      ),
    );
  }
}

class RenewalRow extends ConsumerStatefulWidget {
  const RenewalRow(this.item, {super.key});
  final SubItem item;

  @override
  ConsumerState<RenewalRow> createState() => _RenewalRowState();
}

class _RenewalRowState extends ConsumerState<RenewalRow> {
  bool _hint = false;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final i = widget.item;
    final today = ref.watch(recurringTodayProvider);
    final days = i.nextOn.daysSince(today);
    final stacked = context.largeText;
    final amount = Text(
      Money.aed(i.amountMinor / 100),
      style: PulseTheme.amount(c.textPrimary, size: 15),
    );
    final when = switch (days) {
      0 => 'Renews today',
      1 => 'Renews tomorrow',
      _ => 'Renews ${foundDay(i.nextOn)}',
    };
    return Padding(
      key: Key('renewal-${i.key}'),
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MerchantMark(
                merchant: i.merchant,
                category:
                    SpendCategory.byId(i.series?.categorySlug) ??
                    SpendCategory.entertainment,
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      i.merchant,
                      style: context.tt.bodyLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$when · ${cadenceLabel(i.cadence)}',
                      style: context.tt.bodySmall,
                    ),
                    if (stacked) ...[const SizedBox(height: Space.xs), amount],
                  ],
                ),
              ),
              if (!stacked) ...[const SizedBox(width: Space.sm), amount],
            ],
          ),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (i.confirmed)
                Semantics(
                  label: 'Kept',
                  child: Padding(
                    key: Key('renewal-kept-${i.key}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.xs,
                      vertical: Space.md,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.check_circle_rounded,
                          size: 18,
                          color: c.positive,
                        ),
                        const SizedBox(width: Space.xs),
                        Text('Kept', style: context.tt.labelLarge),
                      ],
                    ),
                  ),
                )
              else
                Pill(
                  'Keep it',
                  key: Key('renewal-keep-${i.key}'),
                  icon: Icons.check_rounded,
                  onTap: () => ref
                      .read(recurringChoicesProvider.notifier)
                      .chooseKey(
                        i.key,
                        i.merchant,
                        RecChoice.confirmed,
                        cadence: i.cadence,
                      ),
                ),
              Pill(
                'How to cancel',
                key: Key('renewal-cancel-${i.key}'),
                icon: Icons.help_outline_rounded,
                selected: _hint,
                onTap: () => setState(() => _hint = !_hint),
              ),
            ],
          ),
          AnimatedSize(
            duration: Motion.base,
            curve: Motion.curve,
            alignment: Alignment.topCenter,
            child: _hint
                ? Padding(
                    padding: const EdgeInsets.only(top: Space.sm),
                    child: Text(
                      stopHint(i.merchant),
                      key: Key('renewal-hint-${i.key}'),
                      style: context.tt.bodyMedium!.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
