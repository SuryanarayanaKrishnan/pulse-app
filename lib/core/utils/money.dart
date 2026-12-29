import 'package:intl/intl.dart';

/// AED formatting helpers.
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
