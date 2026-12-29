/// Currencies on splits (#632): each group is kept in its own currency (AED
/// or INR), picked when it is made. Small helpers the split screens share.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';
import '../../data/home_currency_providers.dart';
import '../../data/local/splits_store.dart' show splitCurrencies;
import '../../data/splits_util.dart'
    show PersonBalance, ToHome, amountsText, toHomeWith;

/// The currency in words, for sentences: "dirhams", "rupees".
String currencyWords(String code) => switch (code.toUpperCase()) {
  'INR' => 'rupees',
  'AED' => 'dirhams',
  final c => c,
};

/// The instant bank transfer people settle with in [currency]: Aani in the
/// UAE, UPI in India.
String payVia(String currency) =>
    currency.toUpperCase() == 'INR' ? 'UPI' : 'Aani';

/// [toHomeWith] for the current home currency.
ToHome toHomeOf(WidgetRef ref) => toHomeWith(ref.watch(homeMoneyProvider));

/// "1 AED = ₹22.94": a rate between two currencies, in plain words.
String rateText(double rate, String from, String to) {
  final r = rate >= 10 ? rate.toStringAsFixed(2) : rate.toStringAsFixed(4);
  return '1 ${from.toUpperCase()} = '
      '${Money.symbolFor(to)}${Money.symbolFor(to) == to.toUpperCase() ? ' ' : ''}$r';
}

/// AED or INR, as two segments: the currency a group is kept in.
class SplitCurrencyPicker extends StatelessWidget {
  const SplitCurrencyPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Amounts in', style: context.tt.bodySmall),
      const SizedBox(height: Space.sm),
      Segmented<String>(
        key: const Key('split-group-currency'),
        segments: const {'AED': 'Dirhams (AED)', 'INR': 'Rupees (₹)'},
        segmentKey: (c) => ValueKey('split-group-currency-$c'),
        value: splitCurrencies.contains(value) ? value : 'AED',
        onChanged: onChanged,
      ),
    ],
  );
}

/// What [p] owes you or you owe them, in each currency it is in, as
/// "Owes you AED 50.00", "You owe ₹2,000.00", "Owes you AED 50.00 and
/// ₹2,000.00" or, when it goes both ways, "Owes you AED 50.00 · you owe
/// ₹2,000.00". One currency reads exactly as before currencies existed.
String owesText(PersonBalance p) {
  if (!p.mixed) {
    final amount = Money.fmt(p.total.abs(), p.currency);
    return p.total > 0 ? 'Owes you $amount' : 'You owe $amount';
  }
  final theyOwe = {
    for (final e in p.byCurrency.entries)
      if (e.value > 0) e.key: e.value,
  };
  final iOwe = {
    for (final e in p.byCurrency.entries)
      if (e.value < 0) e.key: e.value,
  };
  final parts = [
    if (theyOwe.isNotEmpty) 'Owes you ${amountsText(theyOwe, Money.fmt)}',
    if (iOwe.isNotEmpty)
      '${theyOwe.isEmpty ? 'You' : 'you'} owe ${amountsText(iOwe, Money.fmt)}',
  ];
  return parts.join(' · ');
}
