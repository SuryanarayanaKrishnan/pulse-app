/// The currency a typed payment is in (#633): AED or INR, starting in the
/// home currency, one tap to switch.
///
/// A payment is kept in the currency it was paid in. Totals count it in the
/// home currency at today's rate, and a card that bills in AED shows what it
/// is likely to charge until the bank's own figure arrives (an alert or the
/// statement then replaces the estimate).
library;

import 'package:material_ui/material_ui.dart';

import '../../core/engine/prices.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/text_scale.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/widgets.dart';

/// The currencies a payment can be typed or said in. Any other currency
/// heard ("20 dollars") still asks for a look first.
const typedCurrencies = ['AED', 'INR'];

/// True when [code] is one a payment can be typed in.
bool isTypedCurrency(String? code) =>
    code != null && typedCurrencies.contains(code.trim().toUpperCase());

/// [amount] of [from] in [to] at [book]'s rate; [amount] itself when they
/// are the same, null when there is no rate.
double? convertPaid(double amount, String from, String to, PriceBook book) {
  if (from.toUpperCase() == to.toUpperCase()) return amount;
  final rate = book.fxTo(from, to);
  return rate == null ? null : amount * rate;
}

/// The words under the amount when it is not in the home currency, or the
/// card it was paid with bills in another one. Null when there is nothing to
/// say (a payment in the home currency on cash or a card in it).
///
/// * "About ₹904.50 in your totals at today's rate."
/// * "Your card is charged about AED 22.10 until the bank's figure arrives."
String? paidCurrencyLine({
  required double? amount,
  required String currency,
  required String home,
  required PriceBook book,

  /// The billing currency of the card it was paid with, when a card was
  /// picked (UAE cards bill in AED). Null for cash or an account.
  String? cardBills,
}) {
  final a = amount;
  if (a == null || a <= 0) return null;
  final parts = <String>[];
  if (currency != home) {
    final inHome = convertPaid(a, currency, home, book);
    parts.add(
      inHome == null
          ? 'No $currency rate on this phone yet, so it is listed but not '
                'added into your $home totals.'
          : 'About ${Money.fmt(inHome, home)} in your totals at today\'s rate.',
    );
  }
  if (cardBills != null && cardBills != currency) {
    final charged = convertPaid(a, currency, cardBills, book);
    if (charged != null) {
      parts.add(
        'Your card is charged about ${Money.fmt(charged, cardBills)} until '
        'the bank\'s figure arrives.',
      );
    }
  }
  return parts.isEmpty ? null : parts.join(' ');
}

/// AED | ₹ INR, one tap to switch. Keys: `${keyPrefix}_AED` and
/// `${keyPrefix}_INR` on the two segments.
class PaymentCurrencySwitch extends StatelessWidget {
  const PaymentCurrencySwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.keyPrefix = 'pay_currency',
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Currency',
    child: Segmented<String>(
      segments: {for (final c in typedCurrencies) c: c == 'INR' ? '₹ INR' : c},
      value: isTypedCurrency(value) ? value : typedCurrencies.first,
      onChanged: onChanged,
      segmentKey: (c) => Key('${keyPrefix}_$c'),
    ),
  );
}

/// The amount field with its currency switch: side by side, or the switch
/// under the field when text is large (2x) so neither is squeezed.
class AmountWithCurrency extends StatelessWidget {
  const AmountWithCurrency({
    super.key,
    required this.field,
    required this.currency,
    required this.onCurrency,
    this.keyPrefix = 'pay_currency',
  });

  final Widget field;
  final String currency;
  final ValueChanged<String> onCurrency;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final toggle = PaymentCurrencySwitch(
      value: currency,
      onChanged: onCurrency,
      keyPrefix: keyPrefix,
    );
    if (context.largeText) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field,
          const SizedBox(height: Space.sm),
          toggle,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: field),
        const SizedBox(width: Space.sm),
        SizedBox(width: 132, child: toggle),
      ],
    );
  }
}
