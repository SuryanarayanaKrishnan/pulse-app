import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/goals.dart';
import '../../core/engine/round_ups.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/goal_models.dart';
import '../../data/providers.dart';
import '../../data/round_ups.dart';
import 'goals_screen.dart' show newGoal;
import '../../data/home_currency_providers.dart';

/// Round-up amounts carry fils ("AED 2.50"), unlike goal totals. In the
/// home currency [currency], which round-ups and goals are kept in (#583).
String roundUpAed(int minor, [String currency = 'AED']) =>
    Money.fmt(minor / 100, currency, decimals: minor % 100 != 0);

/// Monthly caps offered, in fils; null is no cap.
const roundUpCaps = <int?>[null, 10000, 25000, 50000];

Future<void> showRoundUpSettings(BuildContext context) =>
    showPulseSheet<void>(context, builder: (_) => const RoundUpSettingsSheet());

/// Turn round-ups on or off, pick the goal, the step and a monthly cap.
class RoundUpSettingsSheet extends ConsumerWidget {
  const RoundUpSettingsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final c = context.pc;
    final prefs = ref.watch(roundUpPrefsProvider).value ?? const RoundUpPrefs();
    final ctl = ref.read(roundUpPrefsProvider.notifier);
    final goals = [
      for (final g in ref.watch(goalsProvider).value ?? const <GoalView>[])
        if (!g.state.done && g.record.kind == GoalKind.save) g,
    ];
    void changed() => ref.invalidate(roundUpViewProvider);
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: Space.lg, bottom: Space.sm),
      child: Text(
        t,
        style: context.tt.labelLarge!.copyWith(color: c.textSecondary),
      ),
    );
    return SheetScaffold(
      title: 'Round-ups',
      subtitle:
          'Each card payment is rounded up and the change is tallied towards '
          'a goal. Pulse never moves money: you move it yourself when it suits you.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            children: [
              ListRow(
                key: const Key('roundups_toggle'),
                title: 'Round up card payments',
                subtitle: prefs.enabled ? 'On' : 'Off',
                trailing: Switch(
                  key: const Key('roundups_switch'),
                  value: prefs.enabled,
                  onChanged: (v) async {
                    Haptics.tap();
                    await ctl.setEnabled(v);
                    if (v && prefs.goalId == null && goals.isNotEmpty) {
                      await ctl.setGoal(goals.first.id);
                    }
                    changed();
                  },
                ),
              ),
            ],
          ),
          if (prefs.enabled) ...[
            label('Goal'),
            if (goals.isEmpty)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Set a savings goal first, then round-ups tally towards it.',
                      style: context.tt.bodySmall,
                    ),
                  ),
                  TextAction(
                    'Set a goal',
                    key: const Key('roundups_new_goal'),
                    onTap: () => newGoal(context),
                  ),
                ],
              )
            else
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final g in goals)
                    Pill(
                      g.record.name,
                      key: Key('roundups_goal_${g.id}'),
                      selected: prefs.goalId == g.id,
                      onTap: () async {
                        await ctl.setGoal(g.id);
                        changed();
                      },
                    ),
                ],
              ),
            label('Round each payment up to the next'),
            Segmented<int>(
              segments: {for (final s in roundUpSteps) s: 'AED ${s ~/ 100}'},
              value: prefs.stepMinor,
              segmentKey: (s) => Key('roundups_step_$s'),
              onChanged: (s) async {
                await ctl.setStep(s);
                changed();
              },
            ),
            label('Most a month'),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final cap in roundUpCaps)
                  Pill(
                    cap == null ? 'No cap' : roundUpAed(cap, ccy),
                    key: Key('roundups_cap_${cap ?? 0}'),
                    selected: prefs.capMinor == cap,
                    onTap: () async {
                      await ctl.setCap(cap);
                      changed();
                    },
                  ),
              ],
            ),
            const SizedBox(height: Space.lg),
            Text(
              'A payment of AED 23.40 rounded to the next AED 5 adds AED 1.60. '
              'Refunds take their round-up back.',
              style: context.tt.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// The month's round-ups: what could move to the goal, and a way to say it
/// was moved. Shows nothing while round-ups are off.
class RoundUpCard extends ConsumerWidget {
  const RoundUpCard({super.key, this.padding});
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final v = ref.watch(roundUpViewProvider).value;
    if (v == null) return const SizedBox.shrink();
    final c = context.pc;
    final t = v.tally;
    final goal = v.goal;
    final since = DateFormat('d MMM').format(v.since.toUtcMidnight());
    final String headline;
    final String detail;
    if (goal == null) {
      headline = 'Pick a goal for your round-ups';
      detail = 'Round-ups are on. Choose the goal the change goes to.';
    } else if (t.tallyMinor == 0) {
      headline = 'Round-ups for ${goal.record.name}';
      detail =
          'Nothing rounded up since $since yet. Card payments add the change '
          'to the next AED ${v.prefs.stepMinor ~/ 100}.';
    } else if (t.toMoveMinor == 0) {
      headline = 'Round-ups moved this month';
      detail = '${roundUpAed(t.tallyMinor, ccy)} moved to ${goal.record.name}.';
    } else {
      headline =
          'You could move ${roundUpAed(t.toMoveMinor, ccy)} to ${goal.record.name} this month';
      final n = t.payments;
      detail = [
        '$n card ${n == 1 ? 'payment' : 'payments'} rounded up since $since',
        if (t.refunds > 0)
          '${t.refunds} ${t.refunds == 1 ? 'refund' : 'refunds'} taken back',
        if (t.capReached)
          'monthly cap of ${roundUpAed(t.capMinor!, ccy)} reached',
      ].join(' · ');
    }
    return Padding(
      padding:
          padding ??
          const EdgeInsets.fromLTRB(Space.gutter, Space.md, Space.gutter, 0),
      child: SurfaceCard(
        key: const Key('roundups_card'),
        onTap: () => showRoundUpSettings(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconWell(Icons.savings_outlined, color: c.accent),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        headline,
                        key: const Key('roundups_headline'),
                        style: context.tt.bodyLarge!.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(detail, style: context.tt.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            if (goal != null && t.toMoveMinor > 0) ...[
              const SizedBox(height: Space.sm),
              Padding(
                padding: const EdgeInsets.only(left: 32 + Space.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pulse does not move money. Move it in your bank app, '
                      'then mark it here.',
                      style: context.tt.bodySmall!.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                    const SizedBox(height: Space.xs),
                    TextAction(
                      'I moved it',
                      key: const Key('roundups_moved'),
                      onTap: () => _markMoved(context, ref, v, goal),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _markMoved(
    BuildContext context,
    WidgetRef ref,
    RoundUpView v,
    GoalView goal,
  ) async {
    Haptics.tap();
    final ccy = ref.read(homeCurrencyProvider).code;
    final amount = v.tally.toMoveMinor;
    final messenger = ScaffoldMessenger.maybeOf(context);
    await ref
        .read(goalServiceProvider)
        .contribute(goal.id, amount, note: 'Round-ups');
    await ref.read(roundUpPrefsProvider.notifier).addMoved(v.monthKey, amount);
    invalidateGoals(ref);
    ref.invalidate(roundUpViewProvider);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Added ${roundUpAed(amount, ccy)} to ${goal.record.name}',
          ),
        ),
      );
  }
}

/// The Round-ups row on Goals: on or off at a glance.
class RoundUpRow extends ConsumerWidget {
  const RoundUpRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final prefs = ref.watch(roundUpPrefsProvider).value ?? const RoundUpPrefs();
    return ListRow(
      key: const Key('settings_roundups'),
      leading: const IconWell(Icons.savings_outlined),
      title: 'Round-ups',
      subtitle: prefs.enabled
          ? 'On · to the next AED ${prefs.stepMinor ~/ 100}'
                '${prefs.capMinor == null ? '' : ' · up to ${roundUpAed(prefs.capMinor!, ccy)} a month'}'
          : 'Off · tally the change from card payments for a goal',
      chevron: true,
      onTap: () => showRoundUpSettings(context),
    );
  }
}
