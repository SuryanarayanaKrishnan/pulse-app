import 'package:intl/intl.dart';

/// Money formatting helpers: AED ([aed], [aedCompact]) and any currency
/// ([fmt]), with Indian lakh and crore grouping for INR.
class Money {
  const Money._();

  static final _whole = NumberFormat('#,##0', 'en_US');
  static final _dec = NumberFormat('#,##0.00', 'en_US');
  static final _compact = NumberFormat.compact(locale: 'en_US');

  /// "AED 1,234.50" (or "AED 1,235" when [decimals] is false).
  static String aed(num value, {bool decimals = true, bool sign = false}) {
    final abs = value.abs();
    final body = decimals ? _dec.format(abs) : _whole.format(abs);
    final prefix = value < 0 ? '-' : (sign && value > 0 ? '+' : '');
    return '${prefix}AED $body';
  }

  /// Whole amounts for a list of lines under a total, so what is on screen
  /// adds up to the total on screen: each line is rounded down, and the units
  /// left over go to the lines that lost most.
  static List<int> wholeLines(List<double> parts) {
    final out = [for (final p in parts) p.floor()];
    var left =
        parts.fold(0.0, (a, p) => a + p).round() - out.fold(0, (a, b) => a + b);
    final byLoss = [for (var i = 0; i < parts.length; i++) i]
      ..sort((a, b) => (parts[b] - out[b]).compareTo(parts[a] - out[a]));
    for (final i in byLoss) {
      if (left <= 0) break;
      out[i]++;
      left--;
    }
    return out;
  }

  /// Number only, no currency prefix.
  static String number(num value, {bool decimals = false}) =>
      (decimals ? _dec : _whole).format(value);

  /// "1.2M", "45K".
  static String compact(num value) => _compact.format(value);

  /// "AED 1.2M".
  static String aedCompact(num value) => 'AED ${compact(value)}';

  static final _inWhole = NumberFormat('#,##,##0', 'en_IN');
  static final _inDec = NumberFormat('#,##,##0.00', 'en_IN');

  /// Symbol shown before an amount in [currency]; the code itself when there
  /// is no symbol the app uses.
  static String symbolFor(String currency) =>
      currency.toUpperCase() == 'INR' ? '₹' : currency.toUpperCase();

  /// [value] (major units) in [currency]. AED is exactly [aed] (or
  /// [aedCompact] with [compact]). INR uses ₹ and Indian grouping
  /// ("₹1,23,456.50"); compact gives "₹4.5 L" and "₹1.25 Cr" (below a lakh
  /// it is the whole rupee amount, "₹45,000"). Any other currency reads like
  /// AED with its own code ("USD 1,234.50").
  static String fmt(
    num value,
    String currency, {
    bool compact = false,
    bool decimals = true,
    bool sign = false,
  }) {
    final ccy = currency.toUpperCase();
    if (ccy == 'AED') {
      if (!compact) return aed(value, decimals: decimals, sign: sign);
      final body = aedCompact(value);
      return sign && value > 0 ? '+$body' : body;
    }
    final prefix = value < 0 ? '-' : (sign && value > 0 ? '+' : '');
    final abs = value.abs();
    if (ccy == 'INR') {
      final body = compact
          ? _inrCompact(abs)
          : (decimals ? _inDec : _inWhole).format(abs);
      return '$prefix₹$body';
    }
    if (compact) return '$prefix$ccy ${Money.compact(abs)}';
    return '$prefix$ccy ${(decimals ? _dec : _whole).format(abs)}';
  }

  /// "4.5 L", "1.25 Cr", or the whole amount in Indian grouping below a lakh.
  static String _inrCompact(num abs) {
    String short(num v, String unit) {
      // A thousand crore and up: whole crores in Indian grouping
      // ("2,55,18,540 Cr"), never a long ungrouped figure.
      if (v.round() >= 1000) return '${_inWhole.format(v)} $unit';
      final s = v
          .toStringAsFixed(2)
          .replaceFirst(RegExp(r'0+$'), '')
          .replaceFirst(RegExp(r'\.$'), '');
      return '$s $unit';
    }

    // Promoted on the rounded figure, so 99,99,999 reads "1 Cr", not
    // "100 L", and 99,999.60 reads "1 L", not "1,00,000".
    if ((abs / 1e3).round() >= 10000) return short(abs / 1e7, 'Cr');
    if (abs.round() >= 100000) return short(abs / 1e5, 'L');
    return _inWhole.format(abs);
  }

  /// An amount the person typed or pasted, or null when it is not a positive
  /// number. Reads "45,50" as 45.50 (a decimal comma, not 4,550),
  /// "1.234,50" and "1,234.50" as 1,234.50, "1,234" as 1,234, Arabic-Indic
  /// digits, and a currency word around the number (Muse #283). Zero only
  /// with [allowZero]; never a negative.
  static double? parseTyped(String text, {bool allowZero = false}) {
    var t = text.trim().replaceAllMapped(RegExp('[٠-٩۰-۹]'), (m) {
      final c = m[0]!.codeUnitAt(0);
      return '${c - (c >= 0x06F0 ? 0x06F0 : 0x0660)}';
    });
    t = t.replaceAll('٫', '.').replaceAll('٬', ',');
    if (t.startsWith('-') || t.startsWith('−')) return null;
    var n = t.replaceAll(RegExp(r'[^0-9.,]'), '');
    if (n.isEmpty || !RegExp(r'\d').hasMatch(n)) return null;
    final comma = n.lastIndexOf(','), dot = n.lastIndexOf('.');
    if (comma >= 0 && dot >= 0) {
      // Whichever separator comes last is the decimal point.
      n = comma > dot
          ? n.replaceAll('.', '').replaceAll(',', '.')
          : n.replaceAll(',', '');
    } else if (comma >= 0) {
      n = RegExp(r'^\d{1,3}(,\d{3})+$').hasMatch(n)
          ? n.replaceAll(',', '')
          : RegExp(r'^\d+,\d{1,2}$').hasMatch(n)
          ? n.replaceAll(',', '.')
          : n.replaceAll(',', '');
    } else if ('.'.allMatches(n).length > 1) {
      n = RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(n)
          ? n.replaceAll('.', '')
          : '';
    }
    final v = double.tryParse(n);
    return (v == null || !v.isFinite || v < 0 || (v == 0 && !allowZero))
        ? null
        : v;
  }
}
