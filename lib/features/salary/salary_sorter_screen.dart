import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/salary_sorter.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../data/providers.dart';
import '../../data/salary_sorter.dart';

/// [minor] in [currency], whole units: the salary sorter runs in the home
/// currency (#579, #583). Exactly `Money.aed` for AED.
String _aed(int minor, String currency) =>
    Money.fmt(minor / 100, currency, decimals: false);
String _day(CalDate d) => DateFormat('d MMM').format(d.toUtcMidnight());

/// Salary day: one plan that splits the salary into bills before payday,
/// card payments, goals and spending money. Every amount can be changed;
/// saving keeps it as this month's plan. Pulse moves no money: the lines are
/// the transfers and payments the person makes themselves.
class SalarySorterScreen extends ConsumerWidget {
  const SalarySorterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(salarySorterProvider);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => context.popOrHome(Routes.home),
        ),
      ),
      body: AsyncView<SalarySorterState?>(
        value: state,
        loading: const SkeletonList(rows: 5),
        onRetry: () => ref.invalidate(salarySorterProvider),
        builder: (s) => s == null
            ? ListView(
                children: const [
                  ScreenHeader('Salary day'),
                  EmptyState(
                    icon: Icons.payments_outlined,
                    title: 'No salary this month yet',
                    message:
                        'When a salary credit lands in your bank alerts or '
                        'statement, Pulse suggests how to split it here: bills '
                        'before payday, card payments, goals and spending money.',
                  ),
                ],
              )
            : _SorterBody(s, key: ValueKey(s.plan.key)),
      ),
    );
  }
}

class _SorterBody extends ConsumerStatefulWidget {
  const _SorterBody(this.state, {super.key});
  final SalarySorterState state;
  @override
  ConsumerState<_SorterBody> createState() => _SorterBodyState();
}

class _SorterBodyState extends ConsumerState<_SorterBody> {
  late SalaryPlan _plan = widget.state.plan;

  /// Changed since it was last saved (or never saved).
  late bool _dirty = !widget.state.plan.saved;
  bool _busy = false;

  @override
  void didUpdateWidget(_SorterBody old) {
    super.didUpdateWidget(old);
    if (!_dirty) _plan = widget.state.plan;
  }

  Future<void> _save() async {
    if (_busy) return;
    Haptics.tap();
    setState(() => _busy = true);
    final saved = _plan.savedOn(AppClock.now());
    await ref.read(salaryPlansProvider.notifier).save(saved);
    if (!mounted) return;
    setState(() {
      _plan = saved;
      _dirty = false;
      _busy = false;
    });
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text("Saved as this month's plan")),
      );
  }

  Future<void> _toggle(SortLine l) async {
    Haptics.tap();
    final next = _plan.withDone(l.id, !l.done);
    setState(() => _plan = next);
    if (!_dirty) await ref.read(salaryPlansProvider.notifier).save(next);
  }

  Future<void> _edit(SortLine l) async {
    final v = await showPulseSheet<int>(
      context,
      builder: (_) => _AmountSheet(line: l),
    );
    if (v == null || !mounted) return;
    setState(() {
      _plan = _plan.withAmount(l.id, v);
      _dirty = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final c = context.pc;
    final p = _plan;
    final today = ref.watch(todayProvider);
    final days = p.daysLeft(today);
    final short = p.spendingMinor < 0;
    final saved = p.saved && !_dirty;
    return ListView(
      padding: const EdgeInsets.only(bottom: Space.xxxl),
      children: [
        ScreenHeader(
          'Salary day',
          subtitle:
              '${_aed(p.salaryMinor, ccy)} landed ${_day(p.salaryOn)} · '
              'next payday ${_day(p.nextPayday)}',
        ),
        ForestCard(
          key: const Key('sorter_hero'),
          padding: const EdgeInsets.all(Space.lg),
          // Inside the card, so its own white-on-green palette applies.
          child: Builder(
            builder: (context) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  short ? 'Short before payday' : 'Spending money',
                  style: context.tt.labelLarge!.copyWith(
                    color: context.pc.textSecondary,
                  ),
                ),
                const SizedBox(height: Space.xs),
                AmountText(
                  p.spendingMinor.abs() / 100,
                  key: const Key('sorter_spending'),
                  currency: ccy,
                  size: 40,
                  weight: FontWeight.w700,
                  animate: false,
                ),
                const SizedBox(height: Space.xs),
                Text(
                  short
                      ? 'The lines below add up to more than the salary. Lower one to make it fit.'
                      : '${_aed(p.dailyMinor(today), ccy)} a day for $days '
                            '${days == 1 ? 'day' : 'days'} to payday',
                  key: const Key('sorter_daily'),
                  style: context.tt.bodyMedium!.copyWith(
                    color: context.pc.textSecondary,
                  ),
                ),
                if (p.lines.isNotEmpty) ...[
                  const SizedBox(height: Space.md),
                  Text(
                    [
                      for (final b in SortBucket.values)
                        if (p.inBucket(b).isNotEmpty)
                          '${switch (b) {
                            SortBucket.bills => 'Bills',
                            SortBucket.cards => 'Cards',
                            SortBucket.goals => 'Goals',
                          }} ${_aed(p.bucketMinor(b), ccy)}',
                    ].join(' · '),
                    key: const Key('sorter_buckets'),
                    style: context.tt.bodySmall!.copyWith(
                      color: context.pc.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        for (final b in SortBucket.values)
          if (p.inBucket(b).isNotEmpty) ...[
            SectionHeader(b.title),
            RowGroup(
              indent: ListRow.leadingInset,
              children: [
                for (final l in p.inBucket(b))
                  ListRow(
                    key: Key('sorter_line_${l.id}'),
                    leading: saved
                        ? IconButton(
                            key: Key('sorter_done_${l.id}'),
                            tooltip: l.done ? 'Mark as not done' : 'Mark done',
                            onPressed: () => _toggle(l),
                            icon: Icon(
                              l.done
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: l.done ? c.accent : c.textTertiary,
                            ),
                          )
                        : IconWell(switch (b) {
                            SortBucket.bills => Icons.receipt_long_outlined,
                            SortBucket.cards => Icons.credit_card_rounded,
                            SortBucket.goals => Icons.flag_outlined,
                          }),
                    title: l.title,
                    subtitle: [
                      if (l.dueOn != null) 'Due ${_day(l.dueOn!)}',
                      if (b == SortBucket.goals) 'This month',
                      if (l.edited) 'You changed it',
                    ].join(' · '),
                    trailing: Text(
                      _aed(l.amountMinor, ccy),
                      style: context.tt.bodyLarge!.copyWith(
                        color: l.done ? c.textTertiary : c.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () => _edit(l),
                  ),
              ],
            ),
          ],
        if (p.lines.isEmpty)
          Padding(
            padding: const EdgeInsets.all(Space.gutter),
            child: Text(
              'Nothing due before payday and no goals with a monthly amount, '
              'so all of it is spending money.',
              style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.lg,
            Space.gutter,
            Space.md,
          ),
          child: Text(
            saved
                ? 'Pulse does not move money. Make each transfer or payment in '
                      'your bank app, then tick it here. ${p.doneCount} of '
                      '${p.todo.length} done.'
                : 'Tap any amount to change it. Pulse does not move money: '
                      'saving keeps this as your plan and a list of transfers '
                      'to make yourself.',
            key: const Key('sorter_note'),
            style: context.tt.bodySmall,
          ),
        ),
        if (!saved)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: PrimaryButton(
              key: const Key('sorter_save'),
              label: p.saved ? 'Save changes' : "Save this month's plan",
              loading: _busy,
              onPressed: _save,
            ),
          ),
      ],
    );
  }
}

class _AmountSheet extends ConsumerStatefulWidget {
  const _AmountSheet({required this.line});
  final SortLine line;
  @override
  ConsumerState<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends ConsumerState<_AmountSheet> {
  late final _ctl = TextEditingController(
    text: Money.number(widget.line.amountMinor / 100).replaceAll(',', ''),
  );

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  int? get _v {
    final t = _ctl.text.trim();
    if (t.isEmpty) return null;
    final d = Money.parseTyped(t, allowZero: true);
    return d == null ? null : (d * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final l = widget.line;
    final suggested = l.suggestedMinor;
    return SheetScaffold(
      title: l.title,
      subtitle: suggested != null && suggested != l.amountMinor
          ? 'Pulse suggested ${_aed(suggested, ccy)}'
          : 'How much goes here this month',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('sorter_amount'),
            controller: _ctl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: 'Amount',
              prefixIcon: CurrencyPrefix(Money.symbolFor(ccy)),
              prefixIconConstraints: kCurrencyPrefixConstraints,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.xl),
          PrimaryButton(
            key: const Key('sorter_amount_done'),
            label: 'Done',
            onPressed: _v == null ? null : () => Navigator.of(context).pop(_v),
          ),
          if (suggested != null && suggested != l.amountMinor) ...[
            const SizedBox(height: Space.sm),
            Center(
              child: TextAction(
                'Use ${_aed(suggested, ccy)}',
                onTap: () => Navigator.of(context).pop(suggested),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Home's salary-day card: shown when salary has landed and the month has
/// no plan yet, or while a saved plan still has transfers to tick off.
class SalaryDayCard extends ConsumerWidget {
  const SalaryDayCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final s = ref.watch(salarySorterProvider).value;
    if (s == null) return const SizedBox.shrink();
    final p = s.plan;
    final today = ref.watch(todayProvider);
    final String title, line;
    if (p.saved) {
      if (p.todo.isEmpty || p.doneCount == p.todo.length) {
        return const SizedBox.shrink();
      }
      title = "This month's plan";
      line =
          '${p.doneCount} of ${p.todo.length} transfers done · '
          '${_aed(p.dailyMinor(today), ccy)} a day to spend';
    } else {
      // A fresh salary is worth a nudge for ten days, unless waved away.
      if (s.dismissed || today.daysSince(s.landing.on) > 10) {
        return const SizedBox.shrink();
      }
      // "AED" and the number stay on one line at large text.
      title =
          'Salary landed: ${_aed(p.salaryMinor, ccy).replaceFirst(' ', '\u00A0')}';
      line = 'Sort it in one tap: bills, cards, goals and spending money';
    }
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.md,
        Space.gutter,
        0,
      ),
      child: SurfaceCard(
        key: const Key('salary_day_card'),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.md,
        ),
        onTap: () {
          Haptics.tap();
          context.push(Routes.salaryPlan);
        },
        child: Row(
          children: [
            IconWell(Icons.payments_outlined, color: c.accent),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: context.tt.bodyLarge!.copyWith(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(line, style: context.tt.bodySmall),
                ],
              ),
            ),
            if (!p.saved)
              IconButton(
                key: const Key('salary_day_dismiss'),
                tooltip: 'Not now',
                icon: Icon(
                  Icons.close_rounded,
                  color: c.textTertiary,
                  size: 18,
                ),
                onPressed: () {
                  Haptics.tap();
                  ref.read(salaryPlansProvider.notifier).dismiss(p.key);
                },
              )
            else
              Icon(
                Icons.chevron_right_rounded,
                color: c.textTertiary,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }
}
