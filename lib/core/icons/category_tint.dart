import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

/// Which chart series slot ([PulseColors.series]) each category colour token
/// from `default_categories.dart` wears. The token names are kept for the
/// stored rows; the colour comes from the one validated palette, so a category
/// looks the same in its icon, the donut, the money-flow chart and the
/// treemap. Green and red tokens fold into teal and plum: in Pulse green and
/// red mean good and bad money, never a category. Grey tokens stay neutral.
const _slots = <String, int?>{
  'blue': 0,
  'orange': 1,
  'red': 5,
  // Travel's token; blue so it never meets Groceries' teal in one chart.
  'teal': 0,
  'emerald': 2,
  'green': 2,
  'cyan': 4,
  'indigo': 3,
  'sky': 4,
  'rose': 5,
  'pink': 5,
  'lime': 6,
  'yellow': 6,
  'amber': 6,
  'violet': 7,
  'fuchsia': 7,
  'slate': null,
  'gray': null,
  'stone': null,
};

/// The colour token each default category wears (mirrors the seeded rows).
const defaultCategoryTokens = <String, String>{
  'salary': 'emerald',
  'income': 'emerald',
  'other_income': 'lime',
  'groceries': 'green',
  'dining': 'orange',
  'transport': 'sky',
  'car_loan': 'blue',
  'home_loan': 'slate',
  'rent': 'indigo',
  'utilities': 'yellow',
  'telecom': 'cyan',
  'fixed_expenses': 'violet',
  'education': 'blue',
  'health': 'rose',
  'shopping': 'pink',
  'travel': 'teal',
  'entertainment': 'fuchsia',
  'subscriptions': 'violet',
  'family': 'amber',
  'savings': 'emerald',
  'cc_payment': 'gray',
  'transfer': 'gray',
  'gifts': 'rose',
  'fees': 'red',
  'other': 'stone',
};

/// Custom categories borrow a token, steadily, from their id.
const _customRotation = [
  'teal',
  'indigo',
  'amber',
  'rose',
  'green',
  'violet',
  'sky',
  'orange',
];

String categoryTokenFor(String id, {String? token}) {
  if (token != null && _slots.containsKey(token)) return token;
  final known = defaultCategoryTokens[id];
  if (known != null) return known;
  var h = 0;
  for (final u in id.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return _customRotation[h % _customRotation.length];
}

/// The colour for a token: its series slot, or the neutral for grey tokens.
Color categoryTint(String token, {required bool dark}) {
  final slot = _slots[token];
  if (slot == null) return _neutral(dark);
  return (dark ? PulseColors.seriesDark : PulseColors.seriesLight)[slot];
}

Color _neutral(bool dark) =>
    dark ? const Color(0xFF6F706B) : const Color(0xFF868882);

/// The series slot a colour token wears, or null for a neutral token.
int? tokenSlot(String token) => _slots[token];

/// Colours for the categories one chart shows, in the order given (biggest
/// first). See [distinctColors].
Map<String, Color> distinctCategoryColors(
  Iterable<String> ids, {
  required bool dark,
}) => distinctColors([
  for (final id in ids) (id, _slots[categoryTokenFor(id)]),
], dark: dark);

/// Colours for the things one chart shows, in the order given (biggest
/// first), each with the series slot it would like (null for neutral). Each
/// keeps its own colour unless a bigger one in the same chart already wears
/// it; then it takes the next free colour in palette order, so no two shapes
/// in one chart look alike. Past eight, the rest share the neutral that
/// "Other" wears.
Map<K, Color> distinctColors<K>(
  Iterable<(K, int?)> wanted, {
  required bool dark,
}) {
  final series = dark ? PulseColors.seriesDark : PulseColors.seriesLight;
  final taken = <int>{};
  var neutralTaken = false;
  final out = <K, Color>{};
  for (final (id, slot) in wanted) {
    if (out.containsKey(id)) continue;
    if (slot == null && !neutralTaken) {
      neutralTaken = true;
      out[id] = _neutral(dark);
      continue;
    }
    int? pick = slot;
    if (pick == null || taken.contains(pick)) {
      pick = null;
      for (var i = 0; i < series.length; i++) {
        if (!taken.contains(i)) {
          pick = i;
          break;
        }
      }
    }
    if (pick == null) {
      out[id] = _neutral(dark);
    } else {
      taken.add(pick);
      out[id] = series[pick];
    }
  }
  return out;
}
