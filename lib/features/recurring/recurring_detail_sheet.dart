import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/price_history.dart';
import '../../core/engine/provenance.dart' show FieldOrigin;
import '../../core/engine/recurring.dart';
import '../../core/engine/recurring_plan.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/field_origins.dart';
import '../../data/recurring_providers.dart';
import '../transactions/paid_with.dart' show knownPaidWithLabel;
import 'recurring_screen.dart';
import 'stop_hint.dart';
import 'subscription_edit_sheet.dart';
import '../../data/home_currency_providers.dart';

/// Opens the detail for any item: a detected series gets its history and the
/// confirm / not-recurring choice; a card due or a bill gets a short note.
Future<void> showRecurringItem(BuildContext context, RecItem item) {
  final s = item.series;
  if (s != null) return showRecurringDetail(context, s);
  return showPulseSheet<void>(context, builder: (_) => _PlainItemSheet(item));
}

Future<void> showRecurringDetail(BuildContext context, Series s) =>
    showPulseSheet<void>(context, builder: (_) => RecurringDetailSheet(s));

Future<void> showHiddenRecurring(BuildContext context) =>
    showPulseSheet<void>(context, builder: (_) => const _HiddenSheet());

Future<void> showStoppedRecurring(BuildContext context) =>
    showPulseSheet<void>(context, builder: (_) => const _StoppedSheet());

class _PlainItemSheet extends ConsumerWidget {
  const _PlainItemSheet(this.item);
  final RecItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SheetScaffold(
    title: item.title,
    subtitle: item.kind == RecKind.cardDue
        ? 'Card payment due ${dayLabel(item.dueOn)}'
        : 'Household bill, your share, due ${dayLabel(item.dueOn)}',
    child: Text(
      // In the home currency, like the month it belongs to (#583).
      Money.fmt(item.amountMinor / 100, ref.watch(homeCurrencyProvider).code),
      style: PulseTheme.amount(context.pc.textPrimary, size: 28),
    ),
  );
}

class RecurringDetailSheet extends ConsumerWidget {
  const RecurringDetailSheet(this.series, {super.key});
  final Series series;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final c = context.pc;
    // The live series, so an edit made from here shows at once.
    final s =
        (ref.watch(recurringSeriesProvider).value ?? const <Series>[])
            .where((x) => x.key == series.key)
            .firstOrNull ??
        series;
    final choice = ref.watch(recurringChoicesProvider).value?[s.key];
    final charges =
        ref.watch(recurringChargesProvider).value ?? const <Charge>[];
    final history = historyOf(s, charges);
    // A bill that moves every month (power, water) has no "price" to track.
    final steps = priceHistory(history);
    final prices =
        s.isSubscription ||
            s.amountKind == 'fixed' ||
            s.priceIncrease != null ||
            pricesStep(steps)
        ? steps
        : const <PricePoint>[];
    final override = (ref.watch(recurringOverridesProvider).value ?? const [])
        .where((o) => o.key == s.key)
        .firstOrNull;
    final origins = seriesOrigins(
      s,
      wires:
          ref.watch(subSourcesProvider).value?[s.key.split('#').first] ??
          const <String>{},
      override: override,
    );
    final billed = billedToId(
      ref.watch(subBilledToProvider).value,
      s.key,
      accountId: s.accountId,
    );
    final billedTo = billed == null
        ? null
        : knownPaidWithLabel(ref, billed.$1, billed.$2);
    Future<void> choose(RecChoice? v) async {
      await ref.read(recurringChoicesProvider.notifier).choose(s, v);
      if (context.mounted && v == RecChoice.ignored)
        Navigator.of(context).pop();
    }

    Future<void> setStopped(bool stopped) async {
      await ref
          .read(recurringOverridesProvider.notifier)
          .setStopped(s, stopped);
      await ref.read(rescheduleSubscriptionRemindersProvider)();
    }

    /// "I paused it": until when, in months, from today.
    Future<void> pause() async {
      final today = ref.read(recurringTodayProvider);
      final months = await showPulseSheet<int>(
        context,
        builder: (_) => _PauseSheet(merchant: s.merchant, today: today),
      );
      if (months == null) return;
      await ref
          .read(recurringOverridesProvider.notifier)
          .setPaused(s, addMonths(today, months, today.day));
      await ref.read(rescheduleSubscriptionRemindersProvider)();
    }

    /// Deletes a hand-added one, or puts an edited one back as found; the
    /// sheet closes and Undo brings it back.
    Future<void> remove() async {
      if (s.manual) {
        final ok = await confirmAction(
          context,
          title: 'Delete ${s.merchant}?',
          message: 'It leaves your bills, totals and reminders.',
          cancel: 'Keep',
          confirm: 'Delete',
          confirmKey: const Key('rec_delete_confirm'),
        );
        if (ok != true || !context.mounted) return;
      }
      final notifier = ref.read(recurringOverridesProvider.notifier);
      final reschedule = ref.read(rescheduleSubscriptionRemindersProvider);
      final messenger = ScaffoldMessenger.maybeOf(context);
      final was = await notifier.remove(s.key);
      await reschedule();
      if (context.mounted) Navigator.of(context).pop();
      if (was == null) return;
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            persist: false,
            content: Text(
              s.manual ? '${s.merchant} deleted' : 'Back to what Pulse found',
            ),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                await notifier.save(was);
                await reschedule();
              },
            ),
          ),
        );
    }

    return SheetScaffold(
      title: s.merchant,
      subtitle: [
        cadenceLabel(s.cadence),
        s.isSubscription ? 'subscription' : 'payment',
        if (s.manual) 'added by you',
        if (s.edited) 'edited by you',
        if (choice == RecChoice.confirmed) 'confirmed',
      ].join(' · '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Identity first, the same hero mark as a payment's sheet (#338).
          Align(
            alignment: Alignment.centerLeft,
            child: seriesMark(s, size: 48),
          ),
          const SizedBox(height: Space.md),
          Text(
            '${s.amountKind == 'variable' ? '~' : ''}${Money.fmt(s.typicalAmountMinor / 100, ccy, decimals: false)}',
            style: PulseTheme.amount(c.textPrimary, size: 32),
          ),
          const SizedBox(height: Space.xs),
          Text(
            s.pausedUntil != null
                ? 'Paused until ${dayLabel(s.pausedUntil!)}. It stays out of '
                      'your bills and totals until then.'
                : s.stopped
                ? 'You stopped it. If it charges again, Pulse lists it again.'
                : s.status == 'lapsed'
                ? 'No charge since ${dayLabel(s.lastChargeOn)}. It looks stopped.'
                : (s.status == 'due'
                      ? 'Expected ${dayLabel(s.nextExpectedOn)}, not seen yet.'
                      : 'Next expected ${dayLabel(s.nextExpectedOn)}.'),
            key: const Key('rec_next'),
            style: context.tt.bodyMedium,
          ),
          if (billedTo != null) ...[
            const SizedBox(height: Space.xs),
            Text(
              'Billed to $billedTo',
              key: const Key('rec_billed_to'),
              style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
            ),
          ],
          if (s.isSubscription &&
              s.status != 'lapsed' &&
              s.cadence != 'yearly') ...[
            const SizedBox(height: Space.xs),
            Text(
              'About ${Money.fmt(yearlyCostMinor(s) / 100, ccy, decimals: false)} a year.',
              key: const Key('rec_yearly'),
              style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
            ),
          ],
          if (s.priceIncrease != null) ...[
            const SizedBox(height: Space.md),
            SurfaceCard(
              padding: const EdgeInsets.all(Space.md),
              child: Row(
                children: [
                  Icon(Icons.trending_up_rounded, size: 18, color: c.warning),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      'Up ${s.priceIncrease!.pct.toStringAsFixed(0)}% from ${Money.number(s.priceIncrease!.fromMinor / 100)} '
                      'to ${Money.number(s.priceIncrease!.toMinor / 100)}.',
                      style: context.tt.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: Space.md),
          DisclosureSection(
            key: const Key('rec_origin'),
            title: 'Where this came from',
            summary: origins.summary(s),
            children: [
              RowGroup(
                padding: EdgeInsets.zero,
                children: [
                  _OriginRow('Price', origins.price, id: 'price'),
                  _OriginRow('How often', origins.cadence, id: 'cadence'),
                  if (s.status != 'lapsed')
                    _OriginRow('Next charge', origins.next, id: 'next'),
                  if (billedTo != null)
                    _OriginRow('Card', origins.card, id: 'card'),
                ],
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          PrimaryButton(
            key: const Key('rec_edit'),
            secondary: true,
            label: 'Edit',
            onPressed: () => showSubscriptionEditor(context, series: s),
          ),
          const SizedBox(height: Space.sm),
          if (s.stopped)
            PrimaryButton(
              key: const Key('rec_resume'),
              secondary: true,
              label: s.pausedUntil != null
                  ? 'It started again'
                  : 'It is still going',
              onPressed: () => setStopped(false),
            )
          else if (s.status != 'lapsed') ...[
            PrimaryButton(
              key: const Key('rec_pause'),
              secondary: true,
              label: 'I paused it',
              onPressed: () => pause(),
            ),
            const SizedBox(height: Space.sm),
            PrimaryButton(
              key: const Key('rec_stop'),
              secondary: true,
              label: 'I stopped it',
              onPressed: () => setStopped(true),
            ),
          ],
          const SizedBox(height: Space.sm),
          if (s.manual) ...[
            // Added by hand: it is recurring by definition.
          ] else if (choice == null) ...[
            PrimaryButton(
              label: 'Yes, this is recurring',
              onPressed: () => choose(RecChoice.confirmed),
            ),
            const SizedBox(height: Space.sm),
            PrimaryButton(
              secondary: true,
              label: 'Not recurring',
              onPressed: () => choose(RecChoice.ignored),
            ),
          ] else ...[
            if (choice == RecChoice.confirmed)
              PrimaryButton(
                secondary: true,
                label: 'Not recurring',
                onPressed: () => choose(RecChoice.ignored),
              ),
            if (choice == RecChoice.confirmed) const SizedBox(height: Space.sm),
            PrimaryButton(
              secondary: true,
              label: choice == RecChoice.ignored
                  ? 'Show it again'
                  : 'Clear my choice',
              onPressed: () => choose(null),
            ),
          ],
          if (s.isSubscription && s.status != 'lapsed') ...[
            const SizedBox(height: Space.lg),
            Text('How to stop it', style: context.tt.titleSmall),
            const SizedBox(height: Space.xs),
            Text(
              stopHint(s.merchant),
              key: const Key('rec_stop_hint'),
              style: context.tt.bodyMedium,
            ),
          ],
          if (prices.isNotEmpty) ...[
            const SizedBox(height: Space.lg),
            _PriceHistory(prices),
          ],
          const SizedBox(height: Space.lg),
          Text('History', style: context.tt.titleSmall),
          const SizedBox(height: Space.xs),
          if (history.isEmpty)
            Text(
              'No charges seen yet.',
              key: const Key('rec_history_empty'),
              style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
            ),
          RowGroup(
            key: const Key('rec_history'),
            children: [
              for (final h in history.take(6))
                ListRow(
                  dense: true,
                  title: dayLabel(h.postedOn),
                  subtitle: '${h.postedOn.year}',
                  trailing: Text(
                    Money.fmt(h.amountMinor / 100, ccy, decimals: false),
                    style: PulseTheme.amount(c.textPrimary, size: 15),
                  ),
                ),
            ],
          ),
          if (s.manual || s.edited) ...[
            const SizedBox(height: Space.lg),
            Center(
              child: TextAction(
                s.manual ? 'Delete subscription' : 'Undo my changes',
                key: Key(s.manual ? 'rec_delete' : 'rec_reset'),
                color: s.manual ? c.negative : c.textSecondary,
                onTap: remove,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One detail of a subscription and where it came from: "From a bank text ·
/// sure", or "You set this" once the person changed it.
class _OriginRow extends StatelessWidget {
  const _OriginRow(this.label, this.origin, {required this.id});
  final String label;
  final FieldOrigin origin;
  final String id;

  @override
  Widget build(BuildContext context) {
    final words = origin.words;
    return ListRow(
      key: Key('rec_origin_$id'),
      dense: true,
      title: label,
      trailing: Text(
        words ?? 'Found by Pulse',
        style: context.tt.bodyMedium!.copyWith(
          color: origin.byYou ? context.pc.accent : context.pc.textSecondary,
        ),
        textAlign: TextAlign.right,
      ),
    );
  }
}

/// "Price history": each price it charged, from when, and the change from
/// the one before, newest first. Three rows show; the rest fold away.
class _PriceHistory extends ConsumerWidget {
  const _PriceHistory(this.prices);
  final List<PricePoint> prices;

  static const _shown = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ccy = ref.watch(homeCurrencyProvider).code;
    final c = context.pc;
    if (prices.length == 1) {
      final p = prices.single;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Price history', style: context.tt.titleSmall),
          const SizedBox(height: Space.xs),
          Text(
            'Same price, ${_money(p.amountMinor, ccy)}, since '
            '${_day(p.since)}.',
            key: const Key('rec_price_same'),
            style: context.tt.bodyMedium!.copyWith(color: c.textSecondary),
          ),
        ],
      );
    }
    final rest = prices.skip(_shown).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Price history', style: context.tt.titleSmall),
        const SizedBox(height: Space.xs),
        RowGroup(
          key: const Key('rec_price_history'),
          children: [
            for (final p in prices.take(_shown)) _row(context, p, ccy),
          ],
        ),
        if (rest.isNotEmpty)
          DisclosureSection(
            key: const Key('rec_price_more'),
            title: 'Earlier prices',
            summary: rest.length == 1 ? '1 more' : '${rest.length} more',
            children: [
              RowGroup(children: [for (final p in rest) _row(context, p, ccy)]),
            ],
          ),
      ],
    );
  }

  Widget _row(BuildContext context, PricePoint p, String ccy) {
    final c = context.pc;
    final change = p.changeMinor;
    final pct = p.changePct;
    final (words, color) = switch (change) {
      null => ('First seen', c.textSecondary),
      0 => ('No change', c.textSecondary),
      > 0 => (
        'Up ${_money(change, ccy)}${pct == null ? '' : ' · ${_pct(pct)}'}',
        c.warning,
      ),
      _ => (
        'Down ${_money(-change, ccy)}${pct == null ? '' : ' · ${_pct(-pct)}'}',
        c.positive,
      ),
    };
    return ListRow(
      key: Key('rec_price_${p.since.year}_${p.since.month}_${p.since.day}'),
      dense: true,
      title: _money(p.amountMinor, ccy),
      subtitle: 'Since ${_day(p.since)}',
      trailing: Text(
        words,
        style: context.tt.bodyMedium!.copyWith(color: color),
      ),
    );
  }

  static String _money(int minor, String ccy) =>
      Money.fmt(minor / 100, ccy, decimals: minor % 100 != 0);

  static String _pct(double v) =>
      '${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1)}%';

  static String _day(CalDate d) => '${dayLabel(d)} ${d.year}';
}

class _HiddenSheet extends ConsumerWidget {
  const _HiddenSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices = ref.watch(recurringChoicesProvider).value ?? const {};
    final series = ref.watch(recurringSeriesProvider).value ?? const <Series>[];
    final names = {for (final s in series) s.key: s.merchant};
    final hidden = [
      for (final e in choices.entries)
        if (e.value == RecChoice.ignored) e.key,
    ];
    return SheetScaffold(
      title: 'Not recurring',
      subtitle: 'Hidden from totals and the calendar.',
      child: RowGroup(
        children: [
          for (final k in hidden)
            ListRow(
              title: names[k] ?? k.split('#').first,
              trailing: TextAction(
                'Show',
                onTap: () {
                  final s = series.where((s) => s.key == k).firstOrNull;
                  if (s != null)
                    ref.read(recurringChoicesProvider.notifier).choose(s, null);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _StoppedSheet extends ConsumerWidget {
  const _StoppedSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stopped = [
      for (final s in ref.watch(recurringSeriesProvider).value ?? const [])
        if (s.stopped) s,
    ];
    return SheetScaffold(
      title: 'Stopped',
      subtitle:
          'Kept out of your bills and totals. If one charges again, '
          'Pulse lists it again.',
      child: RowGroup(
        indent: ListRow.leadingInset,
        children: [
          for (final s in stopped)
            ListRow(
              key: Key('rec_stopped_${s.key}'),
              leading: seriesMark(s),
              title: s.merchant,
              subtitle: s.pausedUntil != null
                  ? 'Paused until ${dayLabel(s.pausedUntil!)}'
                  : cadenceLabel(s.cadence),
              trailing: TextAction(
                s.pausedUntil != null ? 'Started again' : 'Still going',
                onTap: () async {
                  await ref
                      .read(recurringOverridesProvider.notifier)
                      .setStopped(s, false);
                  await ref.read(rescheduleSubscriptionRemindersProvider)();
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// How long a pause lasts: most services that pause (gyms, streaming) offer
/// one to three months. Pops the number of months, or null.
class _PauseSheet extends StatelessWidget {
  const _PauseSheet({required this.merchant, required this.today});
  final String merchant;
  final CalDate today;

  @override
  Widget build(BuildContext context) => SheetScaffold(
    title: 'How long is $merchant paused?',
    subtitle:
        'Until it starts again, it stays out of your bills, totals and '
        'reminders. A charge before then ends the pause.',
    child: RowGroup(
      children: [
        for (final m in const [1, 2, 3])
          ListRow(
            key: Key('rec_pause_$m'),
            title: m == 1 ? 'For 1 month' : 'For $m months',
            subtitle:
                'Starts again ${dayLabel(addMonths(today, m, today.day))}',
            chevron: true,
            onTap: () => Navigator.of(context).pop(m),
          ),
      ],
    ),
  );
}
