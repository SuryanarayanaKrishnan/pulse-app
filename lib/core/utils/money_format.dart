import 'package:intl/intl.dart';

import 'money.dart';

/// Currencies a manual holding can be entered in (#543). AED first: totals
/// are in AED.
const holdingCurrencies = ['AED', 'INR'];

final _inrWhole = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '',
  decimalDigits: 0,
);
final _inrDec = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '',
  decimalDigits: 2,
);
final _otherWhole = NumberFormat('#,##0', 'en_US');
final _otherDec = NumberFormat('#,##0.00', 'en_US');

/// [minor] (fils, paise, cents) as money in [currency].
///
/// * AED reads like the rest of the app: "AED 1,234" ([Money.aed]).
/// * INR uses Indian grouping: "₹4,50,000", "₹1,25,00,000" (lakh, crore);
///   with [compact], "₹4.5 L" and "₹1.25 Cr".
/// * Anything else: "USD 1,234".
///
/// The fraction shows only when there is one ("₹1,234.50"). A negative
/// amount starts with a minus: "-₹4,50,000".
String formatMoney(int minor, String currency, {bool compact = false}) {
  final code = currency.toUpperCase();
  final value = minor / 100;
  final hasFraction = minor % 100 != 0;
  if (code == 'AED') {
    return compact
        ? '${minor < 0 ? '-' : ''}${Money.aedCompact(value.abs())}'
        : Money.aed(value, decimals: hasFraction);
  }
  final sign = minor < 0 ? '-' : '';
  final abs = value.abs();
  if (code == 'INR') {
    if (compact && abs >= 100000) {
      final (n, unit) = abs >= 10000000
          ? (abs / 10000000, 'Cr')
          : (abs / 100000, 'L');
      return '$sign₹${_trim(n)} $unit';
    }
    final body = (hasFraction && !compact ? _inrDec : _inrWhole)
        .format(abs)
        .trim();
    return '$sign₹$body';
  }
  if (compact) return '$sign$code ${Money.compact(abs)}';
  final body = (hasFraction ? _otherDec : _otherWhole).format(abs);
  return '$sign$code $body';
}

/// Up to two decimals, without trailing zeros: 4.5, 1.25, 12.
String _trim(double n) {
  final s = n.toStringAsFixed(2);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// The symbol or code shown before an amount field for [currency].
String currencyLabel(String currency) =>
    currency.toUpperCase() == 'INR' ? '₹' : currency.toUpperCase();
