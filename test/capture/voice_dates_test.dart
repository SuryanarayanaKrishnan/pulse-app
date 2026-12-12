import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/core/utils/app_clock.dart';

/// Voice and typed entries with the date said in any of the usual ways
/// (days or weeks ago, yesterday, a weekday, "on the 3rd", "5 December",
/// "9/12"), amounts said as words, and AED, dirhams or dhs. Today is
/// Friday 11 December 2026 in Dubai.
///
/// (what was said, amount in fils, merchant or null, days ago, income)
const _cases = <(String, int, String?, int, bool)>[
  ('45 dirhams at carrefour 2 days ago', 4500, 'carrefour', 2, false),
  ('spent 120 at starbucks three days ago', 12000, 'starbucks', 3, false),
  ('two days ago 60 aed at enoc', 6000, 'enoc', 2, false),
  ('30 dhs at subway yesterday', 3000, 'subway', 1, false),
  ('aed 75 at lulu last friday', 7500, 'lulu', 7, false),
  ('paid 200 at ikea on monday', 20000, 'ikea', 4, false),
  ('99 dirhams at noon on the 3rd', 9900, 'noon', 8, false),
  ('on the 15th 250 at vox', 25000, 'vox', 26, false),
  ('on the third 40 at spinneys', 4000, 'spinneys', 8, false),
  ('80 aed at waitrose on 5 december', 8000, 'waitrose', 6, false),
  ('80 aed at waitrose on december 5th', 8000, 'waitrose', 6, false),
  ('15 at costa on 9/12', 1500, 'costa', 2, false),
  ('a week ago 300 at sharaf dg', 30000, 'sharaf dg', 7, false),
  ('forty five dirhams at talabat', 4500, 'talabat', 0, false),
  ('one hundred and twenty dhs at zara last week', 12000, 'zara', 7, false),
  (
    'two hundred fifty aed at amazon the day before yesterday',
    25000,
    'amazon',
    2,
    false,
  ),
  ('twelve fifty at costa this morning', 1250, 'costa', 0, false),
  ('got 15000 salary on the 28th', 1500000, null, 13, true),
  ('three thousand five hundred aed rent', 350000, 'rent', 0, false),
  ('spent 18 dhs at 7 eleven', 1800, null, 0, false),
  ('2 coffees for 30 at tim hortons', 3000, 'tim hortons', 0, false),
];

void main() {
  late DateTime Function() saved;
  setUp(() {
    saved = AppClock.source;
    AppClock.source = () => DateTime.utc(2026, 12, 11, 6);
  });
  tearDown(() => AppClock.source = saved);

  for (final (said, amount, merchant, days, income) in _cases) {
    test(said, () {
      final v = parseVoiceEntry(said);
      expect((v.amount! * 100).round(), amount);
      expect(v.daysAgo, days);
      expect(v.income, income);
      if (merchant != null) {
        expect((v.merchant ?? '').toLowerCase(), contains(merchant));
      }
    });
  }

  test('a date in the future or a name with a number is not a date', () {
    final v = parseVoiceEntry('45 at five guys');
    expect(v.daysAgo, 0);
    expect((v.amount! * 100).round(), 4500);
  });
}
