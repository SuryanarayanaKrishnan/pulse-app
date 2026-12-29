import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/recurring_overrides.dart';
import '../../core/engine/typed_bills.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/utils/text_scale.dart';
import '../../core/widgets/widgets.dart';
import '../../data/recurring_providers.dart';

/// The big monthly payments setup can ask for (#724), by category id. They
/// are saved as hand-added recurring payments, so "left to spend" takes them
/// off until they are paid.
const setupBillNames = {
  'rent': 'Rent',
  'home_loan': 'Home loan',
  'car_loan': 'Car loan',
  'family': 'Money sent home',
};

/// The monthly one kept for [categoryId], typed here or added on Recurring.
RecOverride? typedBillFor(String categoryId, Iterable<RecOverride> all) => all
    .where(
      (o) =>
          o.manual &&
          o.categoryId == categoryId &&
          (o.cadence ?? 'monthly') == 'monthly' &&
          o.stoppedOn == null &&
          o.amountMinor != null &&
          o.nextOn != null,
    )
    .firstOrNull;

/// What is typed in the block, and how it is stored.
class SetupBills {
  final _amount = {
    for (final id in setupBillNames.keys) id: TextEditingController(),
  };
  final _day = {
    for (final id in setupBillNames.keys) id: TextEditingController(),
  };
  Map<String, RecOverride> _saved = const {};

  /// Categories Pulse already found a running payment for: not asked again.
  Set<String> found = const {};
  bool open = false;

  TextEditingController amountOf(String id) => _amount[id]!;
  TextEditingController dayOf(String id) => _day[id]!;

  List<String> get asked => [
    for (final id in setupBillNames.keys)
      if (!found.contains(id)) id,
  ];

  Future<void> load(WidgetRef ref) async {
    final series = await ref.read(recurringSeriesProvider.future);
    final all = await ref.read(recurringOverridesProvider.future);
    found = {
      for (final s in series)
        if (!s.manual &&
            s.status != 'lapsed' &&
            typedBillCategories.contains(s.categorySlug))
          s.categorySlug!,
    };
    _saved = {for (final id in asked) id: ?typedBillFor(id, all)};
    _saved.forEach((id, o) {
      if (_amount[id]!.text.isNotEmpty) return;
      final minor = o.amountMinor!;
      _amount[id]!.text = (minor / 100).toStringAsFixed(
        minor % 100 == 0 ? 0 : 2,
      );
      _day[id]!.text = '${o.nextOn!.day}';
      open = true;
    });
  }

  int? _minorOf(String id) {
    final v = Money.parseTyped(_amount[id]!.text);
    return v == null ? null : (v * 100).round();
  }

  int? _dayOf(String id) {
    final d = int.tryParse(_day[id]!.text.trim());
    return d == null || d < 1 || d > 31 ? null : d;
  }

  /// What is wrong with a row, or null. An empty row is fine: all of this is
  /// optional.
  String? problem(String id) {
    if (_amount[id]!.text.trim().isEmpty) return null;
    if (_minorOf(id) == null) return 'Type the amount in numbers';
    return _dayOf(id) == null ? 'Add the day of the month, 1 to 31' : null;
  }

  bool get ok => asked.every((id) => problem(id) == null);

  Future<void> save(WidgetRef ref, CalDate today) async {
    final notifier = ref.read(recurringOverridesProvider.notifier);
    for (final id in asked) {
      final was = _saved[id];
      final minor = _minorOf(id), day = _dayOf(id);
      if (minor == null || day == null) {
        // Cleared: it goes. Never typed: nothing to do.
        if (was != null) await notifier.remove(was.key);
        continue;
      }
      if (was != null && was.amountMinor == minor && was.nextOn?.day == day) {
        continue;
      }
      final next = was?.nextOn?.day == day
          ? was!.nextOn
          : nextBillDay(day, today);
      await notifier.save(
        was?.copyWith(amountMinor: minor, nextOn: next) ??
            RecOverride(
              key: await notifier.keyFor(setupBillNames[id]!),
              manual: true,
              name: setupBillNames[id],
              amountMinor: minor,
              cadence: 'monthly',
              nextOn: next,
              categoryId: id,
            ),
      );
    }
  }

  void dispose() {
    for (final c in [..._amount.values, ..._day.values]) {
      c.dispose();
    }
  }
}

/// "Add rent, loans or money sent home": closed until tapped, every row
/// optional.
class SetupBillsBlock extends StatelessWidget {
  const SetupBillsBlock({
    super.key,
    required this.bills,
    required this.onChanged,
    this.currency = 'AED',
  });

  /// The home currency: what the amounts are typed in.
  final String currency;
  final SetupBills bills;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final asked = bills.asked;
    if (asked.isEmpty) return const SizedBox.shrink();
    if (!bills.open) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextAction(
          'Add rent, loans or money sent home',
          key: const Key('setup-bills-open'),
          onTap: () {
            bills.open = true;
            onChanged();
          },
        ),
      );
    }
    return Column(
      key: const Key('setup-bills'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Big payments each month (optional)',
          style: context.tt.titleMedium,
        ),
        const SizedBox(height: Space.xs),
        Text(
          'They come off what is left to spend until they are paid. '
          'Leave out what you do not have.',
          style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
        ),
        for (final id in asked) ...[
          const SizedBox(height: Space.md),
          Text(setupBillNames[id]!, style: context.tt.bodyLarge),
          const SizedBox(height: Space.xs),
          _row(context, id),
          if (bills.problem(id) case final p?) ...[
            const SizedBox(height: Space.xs),
            Text(
              p,
              key: Key('setup-bill-$id-problem'),
              style: context.tt.bodySmall!.copyWith(color: c.warning),
            ),
          ],
        ],
      ],
    );
  }

  Widget _row(BuildContext context, String id) {
    final name = setupBillNames[id]!;
    final amount = Semantics(
      label: '$name, amount each month',
      child: TextField(
        key: Key('setup-bill-$id-amount'),
        controller: bills.amountOf(id),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          hintText: 'Each month',
          prefixIcon: CurrencyPrefix(currency),
          prefixIconConstraints: kCurrencyPrefixConstraints,
        ),
        onChanged: (_) => onChanged(),
      ),
    );
    final day = Semantics(
      label: '$name, day of the month',
      child: TextField(
        key: Key('setup-bill-$id-day'),
        controller: bills.dayOf(id),
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(2),
        ],
        decoration: const InputDecoration(hintText: 'Day'),
        onChanged: (_) => onChanged(),
      ),
    );
    // Large text: one field under the other, so neither is squeezed.
    if (context.largeText) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          amount,
          const SizedBox(height: Space.xs),
          day,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: amount),
        const SizedBox(width: Space.sm),
        SizedBox(width: 88, child: day),
      ],
    );
  }
}
