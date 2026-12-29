import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency/home_currency.dart' show HomeMoney;
import '../../core/utils/plural.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../data/insights.dart';
import '../../data/models.dart' show BudgetOverview;
import '../../data/providers.dart';

/// How the one "left to spend" figure is worked out: opened from Home and from
/// Budget, which both show it (#724).
class SafeToSpendSheet extends ConsumerWidget {
  const SafeToSpendSheet(this.v, {super.key});
  final SafeToSpend v;

  /// One sentence that ties this number to what is left in the whole plan.
  static String? _link(SafeToSpend v, BudgetOverview? plan, HomeMoney hm) {
    if (plan == null || plan.planned <= 0 || plan.remaining < 0) return null;
    final left =
        'Your plan has '
        '${hm.fmt(plan.remaining, decimals: false)} left';
    if (v.cashDecides) {
      return '$left, but your accounts have less than that to give after '
          'what is still to come, so go by '
          '${hm.fmt(v.available, decimals: false)}.';
    }
    if (v.basis == SafeBasis.flex) {
      return '$left in all. Only its flexible part is free to spend, after '
          'the bills and goals above.';
    }
    return '$left. The bills and goals above come out of that, and the rest '
        'is free to spend.';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final cash = v.cashDecides;
    // More is promised than there is: the list says by how much.
    final short = -(cash ? v.byCash : v.byBudget);
    final flex = !cash && v.basis == SafeBasis.flex;
    final plan = ref.watch(budgetProvider).value;
    final until = v.nextPayday == null ? 'month end' : 'payday';
    final day = DateFormat('d MMM');
    // Every figure here is in the home currency (#579, #583).
    final hm = ref.watch(homeMoneyProvider);
    final link = _link(v, plan, hm);
    Text num(double x, {bool minus = false}) => Text(
      '${minus ? '−' : ''}${hm.fmt(x, decimals: false)}',
      style: PulseTheme.amount(minus ? c.textSecondary : c.textPrimary),
    );
    return SheetScaffold(
      title: 'Left to spend',
      subtitle: cash
          ? 'What is in your accounts, after what is already promised'
          : flex
          ? 'Your flexible budget, after what is already promised'
          : 'What your budget has left, after what is already promised',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RowGroup(
            padding: EdgeInsets.zero,
            children: [
              // The limit that decides comes first, and everything under it
              // is taken off that, so the list adds up.
              if (cash)
                ListRow(
                  key: const Key('sts_cash'),
                  dense: true,
                  title: 'In your accounts',
                  trailing: num(v.cash),
                )
              else
                ListRow(
                  key: const Key('sts_budget_left'),
                  dense: true,
                  title: flex ? 'Flexible left' : 'Left in your plan',
                  subtitle: flex
                      ? 'The same number as Budget > Plan details'
                      : null,
                  trailing: num(v.budgetLeft),
                ),
              if (v.billLines.isEmpty)
                ListRow(
                  dense: true,
                  title: 'Bills still to come',
                  trailing: num(v.bills, minus: true),
                )
              else
                for (final (i, b) in v.billLines.indexed)
                  ListRow(
                    key: ValueKey('sts_bill_$i'),
                    dense: true,
                    title: b.name,
                    subtitle: 'Bill due ${day.format(b.on)}',
                    trailing: num(b.amount, minus: true),
                  ),
              if (!cash && v.billsInPlan > 0)
                ListRow(
                  key: const Key('sts_in_plan'),
                  dense: true,
                  title: 'Already set apart in your plan',
                  subtitle: 'For the bills above',
                  trailing: num(v.billsInPlan),
                ),
              // A paid bill filed elsewhere: counted once, and said so.
              if (!cash && v.planShift.abs() >= 1)
                ListRow(
                  key: const Key('sts_paid_bill'),
                  dense: true,
                  title: v.planShift > 0
                      ? 'Paid bill your plan had set apart'
                      : 'Bill already paid',
                  subtitle: v.planShift > 0
                      ? 'The payment came off another category'
                      : 'Its line in your plan still shows it as left',
                  trailing: num(v.planShift.abs(), minus: v.planShift < 0),
                ),
              if (cash)
                ListRow(
                  dense: true,
                  title: 'Card dues before $until',
                  trailing: num(v.cardDues, minus: true),
                ),
              // One line per goal, or the total where only that is known:
              // both would read as taken off twice.
              if (v.goalLines.isEmpty)
                ListRow(
                  dense: true,
                  title: 'Set aside for goals',
                  subtitle: v.goals > 0 ? null : 'Nothing set aside right now',
                  trailing: num(v.goals, minus: true),
                  chevron: false,
                ),
              for (final g in v.goalLines)
                ListRow(
                  key: ValueKey('goal_line_${g.id}'),
                  dense: true,
                  title: g.name,
                  subtitle: 'Set aside for this goal. Tap to pause',
                  trailing: num(g.amount, minus: true),
                  onTap: () async {
                    await ref.read(goalServiceProvider).setPaused(g.id, true);
                    invalidateGoals(ref);
                    if (context.mounted) {
                      Navigator.of(context).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            '${g.name} is paused. Left to spend is updated.',
                          ),
                        ),
                      );
                    }
                  },
                ),
              ListRow(
                dense: true,
                key: const Key('sts_free'),
                title: 'Left to spend until $until',
                subtitle: short > 0
                    ? '${hm.fmt(short, decimals: false)} short of what is '
                          'already promised'
                    : null,
                titleStyle: context.tt.titleMedium,
                trailing: num(v.available),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          if (link != null) ...[
            Text(
              link,
              key: const Key('sts_explain'),
              style: context.tt.bodyMedium,
            ),
            const SizedBox(height: Space.md),
          ],
          if (!v.cash.isFinite) ...[
            Text(
              'Pulse does not know what is in your bank, so this goes by '
              'your budget alone.',
              key: const Key('sts_no_cash'),
              style: context.tt.bodyMedium,
            ),
            const SizedBox(height: Space.md),
          ] else if (!cash && v.cardDues > 0) ...[
            Text(
              'Card dues of ${hm.fmt(v.cardDues, decimals: false)} come out '
              'of your accounts, not your budget.'
              '${v.byCash >= 0 ? ' There is enough for them.' : ''}',
              key: const Key('sts_dues'),
              style: context.tt.bodyMedium,
            ),
            const SizedBox(height: Space.md),
          ],
          Text(
            'Spread over ${counted(v.daysLeft, 'day')} until $until, that is ${hm.fmt(v.today, decimals: false)} a day. It updates with every purchase.',
            style: context.tt.bodyMedium,
          ),
        ],
      ),
    );
  }
}
