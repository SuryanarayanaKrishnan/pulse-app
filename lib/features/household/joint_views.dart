import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/plural.dart';
import '../../core/engine/dates.dart';
import '../../core/household/household_engine.dart';
import '../../core/household/household_models.dart' show HLimit, HTx, Owner;
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../core/currency/home_currency.dart';
import '../../data/home_currency_providers.dart';
import '../../data/household_service.dart';
import '../../household/household_providers.dart' show jointDataProvider;
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../core/engine/budget_moves.dart';
import '../../core/engine/pay_cycle.dart';
import '../budgets/move_money_sheet.dart';
import '../../core/source/payment_source.dart' show cardSourceName;
import 'household_common.dart';
import 'household_screen.dart' show JointLimitSheet, addJointLimit;
import 'ownership_widgets.dart' show showOwnershipSheet;

/// "Mine" or "Joint", remembered while the app is open.
class ScopeNotifier extends Notifier<NwScope> {
  @override
  NwScope build() => NwScope.mine;
  void set(NwScope s) => state = s;
}

final budgetScopeProvider = NotifierProvider<ScopeNotifier, NwScope>(
  ScopeNotifier.new,
);
final wealthScopeProvider = NotifierProvider<ScopeNotifier, NwScope>(
  ScopeNotifier.new,
);

/// The Mine / Joint switch shown under a tab's header.
class ScopeToggle extends StatelessWidget {
  const ScopeToggle({super.key, required this.value, required this.onChanged});
  final NwScope value;
  final ValueChanged<NwScope> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, Space.lg),
    child: Segmented<NwScope>(
      key: const Key('scope_toggle'),
      segments: const {NwScope.mine: 'Mine', NwScope.joint: 'Joint'},
      value: value,
      onChanged: onChanged,
    ),
  );
}

/// Household figures are shared between members' phones in AED; each phone
/// shows them in its own home currency (#639). For AED, and for a home
/// currency with no AED rate, exactly the AED figures as before.
class JointMoney {
  const JointMoney(this.hm);
  final HomeMoney hm;

  bool get _converts => hm.minorFrom(100, 'AED') != null;

  /// The currency the figures read in.
  String get currency => _converts ? hm.code : 'AED';

  /// [aedMinor] in [currency].
  int minor(int aedMinor) => hm.minorFrom(aedMinor, 'AED') ?? aedMinor;

  /// [aedMinor] in [currency], whole units: "AED 1,240", "₹28,182".
  String text(int aedMinor) =>
      Money.fmt(minor(aedMinor) / 100, currency, decimals: false);
}

// ---- Budget > Joint -------------------------------------------------------------------

class JointBudgetView extends ConsumerWidget {
  const JointBudgetView(this.j, {super.key, this.now});
  final JointData j;

  /// For tests and screenshots.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final jm = JointMoney(ref.watch(homeMoneyProvider));
    final now = this.now ?? DateTime.now();
    // Months run payday to payday when a payday is known.
    final payday = ref.watch(payCycleProvider).value?.payday ?? 1;
    final cycle = payCycleOn(toDubaiDate(now), payday);
    final label = DateTime(cycle.start.year, cycle.start.month, 1);
    final cats = ref.watch(categoriesProvider).value ?? SpendCategory.defaults;
    // Money moved between joint limits this month sits on top of the limits.
    final moves = ref.watch(budgetMovesProvider).value ?? const <BudgetMove>[];
    final monthKey = cycle.key;
    final delta = moveDeltas(moves, month: monthKey, scope: MoveScope.joint);
    final b = jointBudget(
      [
        for (final l in j.limits)
          HLimit(
            id: l.id,
            categoryId: l.categoryId,
            limitMinor: l.limitMinor + (delta[l.categoryId] ?? 0),
            currency: l.currency,
          ),
      ],
      j.txs,
      month: label,
      windowFrom: DateTime.utc(
        cycle.start.year,
        cycle.start.month,
        cycle.start.day,
      ),
      windowTo: DateTime.utc(
        cycle.nextStart.year,
        cycle.nextStart.month,
        cycle.nextStart.day,
      ),
      me: j.me,
      shareMine: j.shareMine,
    );
    final jointMoves = [
      for (final m in moves.reversed)
        if (m.month == monthKey && m.scope == MoveScope.joint) m,
    ];
    final from = DateTime.utc(
          cycle.start.year,
          cycle.start.month,
          cycle.start.day,
        ),
        to = DateTime.utc(
          cycle.nextStart.year,
          cycle.nextStart.month,
          cycle.nextStart.day,
        );
    final by = spendByMember(
      j.txs,
      from: from,
      to: to,
      me: j.me,
      shareMine: j.shareMine,
    );
    final totalSpent = by.fold(0, (a, s) => a + s.spentMinor);
    final today = toDubaiDate(now);
    final goals = jointGoals(j.goals, me: j.me, shareMine: j.shareMine);
    final daysLeft = cycle.daysUntilPayday(today) - 1;
    final hasLimits = b.lines.isNotEmpty;

    return Column(
      key: const Key('joint_budget'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroNumber(
          label: 'Household spent this month',
          value: jm.minor(totalSpent) / 100,
          currency: jm.currency,
          caption: hasLimits
              ? 'of ${jm.text(b.plannedMinor)} in joint limits · ${counted(daysLeft, 'day')} left'
              : 'No joint limits yet · ${counted(daysLeft, 'day')} left',
          footer: hasLimits
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Meter(value: b.progress, color: c.forProgress(b.progress)),
                    const SizedBox(height: Space.md),
                    Row(
                      children: [
                        Dot(c.forProgress(b.progress)),
                        const SizedBox(width: Space.sm),
                        Expanded(
                          child: Text(
                            '${PulseColors.statusLabel(b.progress)} · ${jm.text(b.remainingMinor.abs())} ${b.remainingMinor < 0 ? 'over' : 'left'} in limits',
                            style: context.tt.bodyMedium!.copyWith(
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                )
              : null,
        ),
        SectionHeader(
          'Joint limits',
          action: 'Add',
          onAction: () => addJointLimit(context, ref),
        ),
        if (!hasLimits)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              'Pick the categories you manage together, like groceries or dining, and set one limit for both of you.',
              style: context.tt.bodySmall,
            ),
          )
        else
          RowGroup(
            indent: 32 + Space.md,
            children: [
              for (final l in b.lines)
                _LimitRow(l, categoryFor(cats, l.limit.categoryId), j),
            ],
          ),
        if (b.lines.length >= 2)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.sm,
              Space.gutter,
              0,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextAction(
                'Move money',
                key: const Key('joint_move'),
                color: c.accent,
                onTap: () => showMoveMoney(
                  context,
                  ref,
                  month: label,
                  scope: MoveScope.joint,
                  sources: [
                    for (final l in b.lines)
                      MoveSource(
                        categoryFor(cats, l.limit.categoryId),
                        l.limit.limitMinor,
                        l.spentMinor,
                      ),
                  ],
                  targets: [
                    for (final l in b.lines)
                      categoryFor(cats, l.limit.categoryId),
                  ],
                  onChanged: () => ref.invalidate(budgetMovesProvider),
                  // Joint limits are kept in AED, shared between phones:
                  // the sheet moves AED, never labels them ₹ (#639).
                  currency: 'AED',
                ),
              ),
            ),
          ),
        for (final m in jointMoves)
          ListRow(
            key: Key('joint_move_${m.id}'),
            dense: true,
            title:
                '${categoryFor(cats, m.fromId).label} to ${categoryFor(cats, m.toId).label}',
            subtitle: jm.text(m.amountMinor),
            trailing: TextAction(
              'Undo',
              color: c.accent,
              onTap: () async {
                await ref.read(budgetPlanServiceProvider).undoMove(m.id);
                ref.invalidate(budgetMovesProvider);
              },
            ),
          ),
        const SectionHeader('Who spent it'),
        if (by.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              'Nothing shared yet this month.',
              style: context.tt.bodySmall,
            ),
          )
        else
          RowGroup(
            key: const Key('by_member'),
            indent: 32 + Space.md,
            children: [
              for (final s in by)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.md),
                  child: Row(
                    children: [
                      ownerAvatar(j, s.owner),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    s.owner == j.me
                                        ? '${j.nameOf(s.owner)} (you)'
                                        : j.nameOf(s.owner),
                                    style: context.tt.bodyLarge,
                                  ),
                                ),
                                Text(
                                  jm.text(s.spentMinor),
                                  style: PulseTheme.amount(
                                    c.textPrimary,
                                    size: 15,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Meter(
                              value: totalSpent == 0
                                  ? 0
                                  : s.spentMinor / totalSpent,
                              height: 4,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        _CardOwners(j, from: from, to: to),
        const SectionHeader('Shared goals'),
        if (goals.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
              'Mark a goal as Shared and it shows here for everyone.',
              style: context.tt.bodySmall,
            ),
          )
        else
          RowGroup(
            key: const Key('joint_goals'),
            indent: 32 + Space.md,
            children: [
              for (final g in goals)
                ListRow(
                  leading: ProgressRing(
                    progress: g.progress,
                    size: 32,
                    stroke: 4,
                  ),
                  title: g.name,
                  subtitle:
                      '${jm.text(g.kind == 'paydown' ? g.targetMinor - g.currentMinor : g.currentMinor)} of ${jm.text(g.targetMinor)} · ${absOwnerLabel(j, g.owner)}',
                  trailing: Text(
                    '${(g.progress * 100).round()}%',
                    style: PulseTheme.amount(c.textPrimary, size: 15),
                  ),
                ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.xl,
            Space.gutter,
            0,
          ),
          child: Text(
            'Joint totals count what is shared and what each person has chosen to share. Private items are never included.',
            style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
          ),
        ),
      ],
    );
  }
}

/// Budget > Joint > Shared card payments: for each card, how much of this
/// month was mine, theirs and shared (#726). Hidden until a card payment
/// counts in the joint totals.
class _CardOwners extends ConsumerWidget {
  const _CardOwners(this.j, {required this.from, required this.to});
  final JointData j;
  final DateTime from, to;

  static List<CardOwnerSpend> _of(JointData j, DateTime from, DateTime to) =>
      cardSpendByOwner(
        j.txs,
        from: from,
        to: to,
        me: j.me,
        ownTxIds: j.ownTxIds,
        shareMine: j.shareMine,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jm = JointMoney(ref.watch(homeMoneyProvider));
    final cards = _of(j, from, to);
    if (cards.isEmpty) return const SizedBox.shrink();
    final mine = ref.watch(myCardsProvider).value ?? const <CreditCard>[];
    final all = ref.watch(catalogProvider).value ?? const <CreditCard>[];
    String nameOf(CardOwnerSpend s) {
      final k =
          (s.onThisPhone ? mine : const <CreditCard>[])
              .where((k) => k.catalogId == s.catalogId)
              .firstOrNull ??
          all.where((k) => k.id == s.catalogId).firstOrNull;
      final name = k == null ? 'Card' : cardSourceName(k);
      return s.onThisPhone ? name : '$name, from another phone';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Shared card payments'),
        RowGroup(
          key: const Key('joint_cards'),
          children: [
            for (final s in cards)
              ListRow(
                key: Key(
                  'joint_card_${s.catalogId}_${s.onThisPhone ? 'here' : 'away'}',
                ),
                title: nameOf(s),
                subtitle: [
                  for (final o in [...j.memberIds, Owner.shared])
                    '${absOwnerLabel(j, o)} ${jm.text(s.totalOf(o))}',
                ].join(' · '),
                subtitleMaxLines: null,
                chevron: true,
                onTap: () => showPulseSheet<void>(
                  context,
                  builder: (_) => _CardOwnersSheet(
                    title: nameOf(s),
                    catalogId: s.catalogId,
                    onThisPhone: s.onThisPhone,
                    from: from,
                    to: to,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// One card's payments with who each is for. Tap one to change it.
class _CardOwnersSheet extends ConsumerWidget {
  const _CardOwnersSheet({
    required this.title,
    required this.catalogId,
    required this.onThisPhone,
    required this.from,
    required this.to,
  });
  final String title, catalogId;
  final bool onThisPhone;
  final DateTime from, to;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jm = JointMoney(ref.watch(homeMoneyProvider));
    final j = ref.watch(jointDataProvider).value;
    final payments = j == null
        ? null
        : _CardOwners._of(j, from, to)
              .where(
                (s) => s.catalogId == catalogId && s.onThisPhone == onThisPhone,
              )
              .firstOrNull
              ?.payments;
    return SheetScaffold(
      title: title,
      subtitle: onThisPhone
          ? 'Tap a payment to say who it is for.'
          : 'Only the phone that got these payments can change them.',
      child: RowGroup(
        padding: EdgeInsets.zero,
        children: [
          for (final t in payments ?? const <HTx>[])
            ListRow(
              title: t.merchant.isEmpty ? 'Payment' : t.merchant,
              subtitle: absOwnerLabel(j!, t.owner),
              stackTrailingOnLargeText: true,
              trailing: Text(
                Money.fmt(jm.minor(t.amountMinor) / 100, jm.currency),
                style: PulseTheme.amount(context.pc.textPrimary, size: 15),
              ),
              onTap: onThisPhone
                  ? () => showOwnershipSheet(
                      context,
                      table: 'transactions',
                      id: t.id,
                      title: t.merchant,
                    )
                  : null,
            ),
        ],
      ),
    );
  }
}

class _LimitRow extends ConsumerWidget {
  const _LimitRow(this.l, this.cat, this.j);
  final JointBudgetLine l;
  final SpendCategory cat;
  final JointData j;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final jm = JointMoney(ref.watch(homeMoneyProvider));
    final over = l.remainingMinor < 0;
    return Pressable(
      onTap: () => showPulseSheet<void>(
        context,
        builder: (_) => JointLimitSheet(
          categoryId: cat.id,
          categoryLabel: cat.label,
          existing: j.limits.firstWhere(
            (x) => x.id == l.limit.id,
            orElse: () => l.limit,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          children: [
            CategoryIcon.well(cat),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Wraps at large text, where both do not fit on one line.
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Text(cat.label, style: context.tt.bodyLarge),
                        Text(
                          over
                              ? '${jm.text(-l.remainingMinor)} over'
                              : '${jm.text(l.remainingMinor)} left',
                          style: context.tt.bodyMedium!.copyWith(
                            color: over ? c.negative : c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Meter(value: l.progress, color: c.forProgress(l.progress)),
                  const SizedBox(height: 4),
                  Text(
                    '${jm.text(l.spentMinor)} of ${jm.text(l.limit.limitMinor)}',
                    style: context.tt.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- Wealth > Joint --------------------------------------------------------------------

class JointNetWorthView extends ConsumerWidget {
  const JointNetWorthView(this.j, {super.key});
  final JointData j;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final jm = JointMoney(ref.watch(homeMoneyProvider));
    final nw = j.netWorth(NwScope.joint);
    final lines =
        [
          for (final l in j.lines)
            if (visibleInJoint(
              owner: l.owner,
              isPrivate: l.isPrivate,
              me: j.me,
              shareMine: j.shareMine,
            ))
              l,
        ]..sort((a, b) {
          if (a.isLiability != b.isLiability) return a.isLiability ? 1 : -1;
          return b.valueMinor.compareTo(a.valueMinor);
        });
    return Column(
      key: const Key('joint_networth'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroNumber(
          label: 'Joint total worth',
          value: jm.minor(nw.netMinor) / 100,
          currency: jm.currency,
          caption:
              'Own ${jm.text(nw.assetsMinor)} · Owe ${jm.text(nw.liabilitiesMinor)}',
        ),
        const SectionHeader('By person'),
        RowGroup(
          key: const Key('nw_by_owner'),
          indent: 32 + Space.md,
          children: [
            for (final o in nw.byOwner)
              ListRow(
                leading: ownerAvatar(j, o.owner),
                title: o.owner == j.me
                    ? '${j.nameOf(o.owner)} (you)'
                    : j.nameOf(o.owner),
                trailing: Text(
                  jm.text(o.netMinor),
                  style: PulseTheme.amount(c.textPrimary, size: 15),
                ),
              ),
          ],
        ),
        const SectionHeader('What is counted'),
        RowGroup(
          key: const Key('nw_lines'),
          children: [
            for (final l in lines)
              ListRow(
                title: l.name,
                // Kept in another currency (an account in rupees, #632):
                // what it holds there, beside the converted figure.
                subtitle: l.ownCurrency != null && l.ownCurrency != jm.currency
                    ? '${absOwnerLabel(j, l.owner)} · '
                          '${Money.fmt(l.ownMinor! / 100, l.ownCurrency!, decimals: false)}'
                    : absOwnerLabel(j, l.owner),
                trailing: Text(
                  jm.text(l.isLiability ? -l.valueMinor : l.valueMinor),
                  style: PulseTheme.amount(c.textPrimary, size: 15),
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.lg,
            Space.gutter,
            0,
          ),
          child: Text(
            j.shareMine
                ? 'Includes shared items and what each person shares. Anything marked Private is left out, here and on their phone.'
                : 'You are not sharing your own items, so they are left out. Turn it on in Settings > Household.',
            style: context.tt.bodySmall!.copyWith(color: c.textTertiary),
          ),
        ),
      ],
    );
  }
}
