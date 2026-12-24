/// Picking the home currency, AED or INR (#578): the choice at setup, the
/// Settings row and sheet, and the one place a change is applied so every
/// total is worked out again.
///
/// Payments and holdings keep their own currency whatever is picked here;
/// only totals follow the home currency.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/providers.dart' show kvStoreProvider;
import '../../core/currency/home_currency.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../core/engine/prices.dart';
import '../../data/home_currency_providers.dart';
import '../../data/models.dart' show SpendCategory;
import '../../data/plan_currency_service.dart';
import '../../data/providers.dart';
import '../../data/salary_sorter.dart' show salaryPlansProvider;
import 'home_currency_convert_sheet.dart';
import 'home_currency_reminders.dart';

/// The currency to start on when nobody has picked one yet: INR on a phone
/// set to India time (UTC+5:30), AED everywhere else. People in the UAE with
/// an Indian phone language still get AED, as their clock says Dubai.
final homeCurrencySuggestionProvider = Provider<HomeCurrency>((ref) {
  final offset = DateTime.now().timeZoneOffset;
  return offset == const Duration(hours: 5, minutes: 30)
      ? HomeCurrency.inr
      : HomeCurrency.aed;
});

/// The stored pick, or null when this phone never picked (so setup may
/// suggest one).
final storedHomeCurrencyProvider = FutureProvider<HomeCurrency?>((ref) async {
  try {
    final raw = await ref
        .read(kvStoreProvider)
        .read(HomeCurrencyController.storageKey);
    return raw == null || raw.isEmpty ? null : HomeCurrency.fromCode(raw);
  } on Object {
    return null;
  }
});

/// Everyday name, for the choice and the sheet.
String homeCurrencyName(HomeCurrency c) => switch (c) {
  HomeCurrency.aed => 'UAE dirham',
  HomeCurrency.inr => 'Indian rupee',
};

/// What the Settings row shows: "AED" or "₹ INR".
String homeCurrencyShort(HomeCurrency c) =>
    c == HomeCurrency.aed ? 'AED' : '${c.symbol} ${c.code}';

/// Saves [currency] as the home currency and works every total out again:
/// the ledger (Home, cash flow, net worth, accounts), the budget, goals and
/// the wealth lists. Card engines keep their own billing currency, so cards
/// are left alone. Reminders already set are scheduled again so their text
/// reads in the new currency (#639); a switch to the one already set changes
/// nothing.
///
/// This does not convert budgets, goals or salary: call
/// [confirmHomeCurrencyChange], which converts them first when there are
/// any (#631), whenever the person may already have some.
Future<void> applyHomeCurrency(WidgetRef ref, HomeCurrency currency) async {
  final changed = ref.read(homeCurrencyProvider) != currency;
  await ref.read(homeCurrencyProvider.notifier).set(currency);
  ref.invalidate(storedHomeCurrencyProvider);
  invalidateLedger(ref);
  invalidateBudgetPlan(ref);
  invalidateGoals(ref);
  ref.invalidate(jewelleryProvider);
  ref.invalidate(fundsProvider);
  ref.invalidate(upcomingProvider);
  ref.invalidate(stockViewsProvider);
  if (changed) await rescheduleRemindersForHomeCurrency(ref.read);
}

/// Asks once, then switches. Resolves to true when the home currency
/// changed. Picking the one already set does nothing.
///
/// With budgets, goals or a salary to convert (#631), the one question is a
/// sheet listing each figure old and new at today's rate; confirming converts
/// them all in one go and then switches. With nothing to convert it is the
/// plain question it always was, or, with [askWhenNothingToConvert] false
/// (setup, where the person is choosing what to type in), no question.
Future<bool> confirmHomeCurrencyChange(
  BuildContext context,
  WidgetRef ref,
  HomeCurrency to, {
  bool askWhenNothingToConvert = true,
}) async {
  final home = ref.read(homeCurrencyProvider);
  if (home == to) return false;
  final svc = ref.read(planCurrencyServiceProvider);
  PlanSwitchPreview? preview;
  if (svc != null) {
    try {
      preview = await _preview(ref, svc, home, to);
    } on Object catch (e) {
      debugPrint('Plan conversion preview failed: $e');
      preview = null;
      if (!context.mounted) return false;
      await _tell(
        context,
        'Could not read your plans',
        'Nothing was changed. Try again in a moment.',
      );
      return false;
    }
  }
  if (!context.mounted) return false;
  if (preview != null && !preview.nothingToConvert) {
    return _convertAndSwitch(context, ref, svc!, preview, to);
  }
  if (!askWhenNothingToConvert) {
    await applyHomeCurrency(ref, to);
    return true;
  }
  final ok = await confirmAction(
    context,
    title: to == HomeCurrency.inr
        ? 'Show totals in rupees?'
        : 'Show totals in dirhams?',
    message:
        'Totals will show in ${to.symbol}. Your payments keep their own '
        'currency.',
    confirm: 'Switch to ${to.symbol}',
    destructive: false,
    confirmKey: const Key('home-currency-confirm'),
    cancelKey: const Key('home-currency-cancel'),
  );
  if (ok != true) return false;
  await applyHomeCurrency(ref, to);
  return true;
}

Future<PlanSwitchPreview> _preview(
  WidgetRef ref,
  PlanCurrencyService svc,
  HomeCurrency home,
  HomeCurrency to,
) async {
  PriceBook book;
  try {
    book = await ref.read(priceBookProvider.future);
  } on Object {
    book = bundledPriceBook();
  }
  final (month, custom) = await (
    ref.read(budgetPlanServiceProvider).currentKey(),
    ref.read(repositoryProvider).categories(),
  ).wait;
  final names = {
    for (final c in [...SpendCategory.defaults, ...custom]) c.id: c.label,
  };
  return svc.preview(
    home: home.code,
    to: to.code,
    book: book,
    month: month,
    categoryLabel: (id) => names[id] ?? id,
  );
}

Future<bool> _convertAndSwitch(
  BuildContext context,
  WidgetRef ref,
  PlanCurrencyService svc,
  PlanSwitchPreview p,
  HomeCurrency to,
) async {
  if (p.noRate) {
    await _tell(
      context,
      'No exchange rate yet',
      'Pulse needs a rate to convert your budgets, goals and salary. '
          'Connect to the internet and try again. Nothing was changed.',
    );
    return false;
  }
  if (!await showHomeCurrencyConvertSheet(context, p)) return false;
  try {
    await svc.apply(p);
  } on PlanChangedError {
    if (context.mounted) {
      await _tell(
        context,
        'Your plans just changed',
        'Nothing was converted. Pick the currency again to see the new '
            'figures.',
      );
    }
    return false;
  }
  await applyHomeCurrency(ref, to);
  try {
    await svc.finish();
  } on Object catch (e) {
    // The next start finishes it (the journal still says converted).
    debugPrint('Plan conversion not marked done: $e');
  }
  ref
    ..invalidate(manualSalaryProvider)
    ..invalidate(payCycleProvider)
    ..invalidate(budgetMovesProvider)
    ..invalidate(salaryPlansProvider);
  return true;
}

Future<void> _tell(BuildContext context, String title, String message) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            key: const Key('home-currency-ok'),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );

/// The choice at setup: "Amounts in" with an AED and a ₹ INR chip, on one
/// line that wraps at large text. Kept short so the money questions under it
/// stay in view.
class HomeCurrencyChoice extends StatelessWidget {
  const HomeCurrencyChoice({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final HomeCurrency value;
  final ValueChanged<HomeCurrency> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Space.sm,
    runSpacing: Space.xs,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        'Amounts in',
        style: context.tt.bodyLarge!.copyWith(color: context.pc.textSecondary),
      ),
      for (final c in HomeCurrency.values)
        ChoiceChip(
          key: Key('home-currency-${c.code}'),
          label: Text(homeCurrencyShort(c)),
          tooltip: homeCurrencyName(c),
          selected: c == value,
          onSelected: (_) => onChanged(c),
        ),
    ],
  );
}

/// The Settings row: shows the home currency and opens the picker.
class HomeCurrencyRow extends ConsumerWidget {
  const HomeCurrencyRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeCurrencyProvider);
    return ListRow(
      key: const Key('settings_currency_row'),
      dense: true,
      title: 'Currency',
      subtitle: 'Totals show in this',
      trailing: Text(
        homeCurrencyShort(home),
        key: const Key('settings_currency_value'),
        style: context.tt.bodyMedium,
      ),
      chevron: true,
      onTap: () => showHomeCurrencyPicker(context, ref),
    );
  }
}

/// The sheet with both currencies; picking the other one asks once, then
/// switches.
Future<void> showHomeCurrencyPicker(BuildContext context, WidgetRef ref) async {
  final current = ref.read(homeCurrencyProvider);
  final picked = await showPulseSheet<HomeCurrency>(
    context,
    builder: (ctx) => SheetScaffold(
      title: 'Show totals in',
      subtitle:
          'Home, budgets and net worth add up in this. Each payment keeps '
          'its own currency.',
      child: RowGroup(
        padding: EdgeInsets.zero,
        children: [
          for (final c in HomeCurrency.values)
            ListRow(
              key: Key('home-currency-option-${c.code}'),
              title: homeCurrencyName(c),
              subtitle: c.symbol,
              trailing: c == current
                  ? Icon(Icons.check_rounded, color: ctx.pc.accent)
                  : null,
              onTap: () => Navigator.of(ctx).pop(c),
            ),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  await confirmHomeCurrencyChange(context, ref, picked);
}
