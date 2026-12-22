import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../capture/providers.dart' show kvStoreProvider;
import '../../core/theme/tokens.dart';
import '../../core/utils/money_format.dart';

/// Where the currency last picked for a manual holding is kept (#543), so
/// the next one starts in it.
const holdingCurrencyKey = 'wealth.holding_currency';

/// The currency last used for a manual holding; AED when none was saved.
Future<String> lastHoldingCurrency(WidgetRef ref) async {
  try {
    final saved = await ref.read(kvStoreProvider).read(holdingCurrencyKey);
    return holdingCurrencies.contains(saved) ? saved! : 'AED';
  } on Object {
    return 'AED';
  }
}

/// Remembers [currency] as the one to start the next holding in.
Future<void> rememberHoldingCurrency(WidgetRef ref, String currency) async {
  try {
    await ref.read(kvStoreProvider).write(holdingCurrencyKey, currency);
  } on Object {
    // Only a default for next time; the holding itself is saved.
  }
}

/// The currency in front of a holding's value field, as a small menu: "AED"
/// or "₹" with a caret, tap to switch. It sits inside the field so the sheet
/// stays as short as before and its Add button stays on screen (#543).
///
/// Use it as `prefixIcon` with `prefixIconConstraints:
/// kCurrencyPrefixConstraints`, like [CurrencyPrefix].
class HoldingCurrencyPrefix extends StatelessWidget {
  const HoldingCurrencyPrefix({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    key: const Key('holding_currency'),
    tooltip: 'Currency, ${currencyName(value)}',
    initialValue: value,
    onSelected: onChanged,
    itemBuilder: (_) => [
      for (final c in holdingCurrencies)
        PopupMenuItem<String>(
          key: Key('holding_currency_$c'),
          value: c,
          child: Text(currencyName(c)),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.only(left: Space.lg, right: Space.xs),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            currencyLabel(value),
            style: context.tt.bodyLarge!.copyWith(
              color: context.pc.textSecondary,
            ),
          ),
          Icon(
            Icons.arrow_drop_down_rounded,
            size: 20,
            color: context.pc.textSecondary,
          ),
        ],
      ),
    ),
  );
}

/// "UAE dirham (AED)", "Indian rupee (₹)": a currency in words.
String currencyName(String currency) => switch (currency.toUpperCase()) {
  'AED' => 'UAE dirham (AED)',
  'INR' => 'Indian rupee (₹)',
  final c => c,
};
