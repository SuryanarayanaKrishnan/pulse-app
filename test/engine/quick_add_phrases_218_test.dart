import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/splits_util.dart';
import 'package:pulse/features/voice/voice_logger.dart';

import '../flows/flow_harness.dart';

/// #218: "50 at din tai fung with kp" and the phrasings around it, typed or
/// said. Rules only, no network. Synthetic phrases and names.
///
/// Each row: what was said, then amount, currency, merchant, category,
/// people to split with, and the note (the words that are none of those).
/// People in Splits for every row: Sam, Ali and Omar. KP is not there yet.
typedef Row = (
  String said,
  double? amount,
  String currency,
  String? merchant,
  String? category,
  List<String> people,
  String? note,
);

const _rows = <Row>[
  // The report itself, and the same sentence written other ways.
  (
    '50 at din tai fung with kp',
    50,
    'AED',
    'Din Tai Fung',
    'dining',
    ['KP'],
    null,
  ),
  (
    '50 at Din Tai Fung with KP',
    50,
    'AED',
    'Din Tai Fung',
    'dining',
    ['KP'],
    null,
  ),
  (
    '50 at din tai fung with kp idc',
    50,
    'AED',
    'Din Tai Fung',
    'dining',
    ['KP'],
    'idc',
  ),
  (
    '50 at Din Tai Fung with KP for her birthday',
    50,
    'AED',
    'Din Tai Fung',
    'dining',
    ['KP'],
    'her birthday',
  ),
  ('Din Tai Fung 50', 50, 'AED', 'Din Tai Fung', 'dining', [], null),
  ('30 at Costa with k p', 30, 'AED', 'Costa Coffee', 'dining', ['KP'], null),
  // <place> <amount>, <amount> at <place>.
  ('carrefour 85', 85, 'AED', 'Carrefour', 'groceries', [], null),
  ('AED 45 at Shake Shack', 45, 'AED', 'Shake Shack', 'dining', [], null),
  ('1,250.75 at Carrefour', 1250.75, 'AED', 'Carrefour', 'groceries', [], null),
  ('groceries 230 at Lulu', 230, 'AED', 'Lulu', 'groceries', [], null),
  ('paid 64 to DEWA', 64, 'AED', 'DEWA', 'utilities', [], null),
  // A place nobody knows: food words still say dining; nothing invented.
  ('45 at Joes Diner', 45, 'AED', 'Joes Diner', 'dining', [], null),
  ('60 at Mamas Kitchen', 60, 'AED', 'Mamas Kitchen', 'dining', [], null),
  ('35 at Lazy Cat Bakery', 35, 'AED', 'Lazy Cat Bakery', 'dining', [], null),
  ('75', 75, 'AED', null, null, [], null),
  // What it was for.
  (
    'spent 120 on groceries at Carrefour',
    120,
    'AED',
    'Carrefour',
    'groceries',
    [],
    null,
  ),
  ('aed 300 for flowers', 300, 'AED', 'Flowers', 'shopping', [], null),
  (
    '200 at IKEA for a new lamp',
    200,
    'AED',
    'IKEA',
    'shopping',
    [],
    'new lamp',
  ),
  ('200 at IKEA new lamp', 200, 'AED', 'IKEA', 'shopping', [], 'new lamp'),
  (
    'coffee 18 at Starbucks for the team meeting',
    18,
    'AED',
    'Starbucks',
    'dining',
    [],
    'team meeting',
  ),
  ('25 coffee', 25, 'AED', 'Coffee', 'dining', [], null),
  ('12 karak', 12, 'AED', 'Karak', 'dining', [], null),
  // Rides: where it went is the note, not the shop.
  ('taxi 32', 32, 'AED', 'Taxi', 'transport', [], null),
  ('taxi 32 to the office', 32, 'AED', 'Taxi', 'transport', [], 'to office'),
  ('uber to the airport 95', 95, 'AED', 'Uber', 'transport', [], 'to airport'),
  (
    'parking 20 dubai mall',
    20,
    'AED',
    'Parking',
    'transport',
    [],
    'dubai mall',
  ),
  // Splits: with people in Splits, initials, capitalised new names.
  (
    'paid 300 for dinner with Sam and Ali',
    300,
    'AED',
    'Dinner',
    'dining',
    ['Sam', 'Ali'],
    null,
  ),
  (
    'paid 300 for dinner with Rahul and Meera',
    300,
    'AED',
    'Dinner',
    'dining',
    ['Rahul', 'Meera'],
    null,
  ),
  (
    'dinner 400 at Zuma with Sam, Ali and Omar',
    400,
    'AED',
    'Zuma',
    'dining',
    ['Sam', 'Ali', 'Omar'],
    null,
  ),
  ('lunch 45 split with kp', 45, 'AED', 'Lunch', 'dining', ['KP'], null),
  ('lunch 45 split with kp idc', 45, 'AED', 'Lunch', 'dining', ['KP'], 'idc'),
  ('lunch 45 with KP', 45, 'AED', 'Lunch', 'dining', ['KP'], null),
  (
    '45 dirhams at Shake Shack with Sam',
    45,
    'AED',
    'Shake Shack',
    'dining',
    ['Sam'],
    null,
  ),
  ('80 at Nandos with Sam', 80, 'AED', 'Nandos', 'dining', ['Sam'], null),
  (
    '40 at Al Safadi with ali and omar',
    40,
    'AED',
    'Al Safadi',
    'dining',
    ['Ali', 'Omar'],
    null,
  ),
  (
    '100 at vox split with kp equally',
    100,
    'AED',
    'VOX Cinemas',
    'entertainment',
    ['KP'],
    null,
  ),
  // Amounts: separators, "k", currencies, Arabic numerals.
  ('AED 1,200 rent', 1200, 'AED', 'Rent', 'rent', [], null),
  ('1.2k rent', 1200, 'AED', 'Rent', 'rent', [], null),
  ('2k rent', 2000, 'AED', 'Rent', 'rent', [], null),
  ('1.2k at IKEA', 1200, 'AED', 'IKEA', 'shopping', [], null),
  ('\$20 netflix', 20, 'USD', 'Netflix', 'fixed_expenses', [], null),
  ('£15 uber', 15, 'GBP', 'Uber', 'transport', [], null),
  ('€30 at zara', 30, 'EUR', 'Zara', 'shopping', [], null),
  ('₹500 swiggy', 500, 'INR', 'Swiggy', 'dining', [], null),
  ('٥٠ at Starbucks', 50, 'AED', 'Starbucks', 'dining', [], null),
  ('١٢٠ درهم كارفور', 120, 'AED', 'Carrefour', 'groceries', [], null),
  ('١٫٥k rent', 1500, 'AED', 'Rent', 'rent', [], null),
  ('١٬٢٠٠ rent', 1200, 'AED', 'Rent', 'rent', [], null),
];

const _people = ['Sam', 'Ali', 'Omar'];

void main() {
  test(
    'the table has 40+ phrases',
    () => expect(_rows.length, greaterThan(40)),
  );

  group('#218 phrase table', () {
    for (final (said, amount, currency, merchant, category, people, note)
        in _rows) {
      test(said, () {
        final d = parseVoiceEntry(said, knownPeople: _people);
        expect(d.amount, amount, reason: 'amount');
        expect(d.currency, currency, reason: 'currency');
        expect(d.merchant, merchant, reason: 'merchant');
        expect(d.categoryId, category, reason: 'category');
        expect(d.splitWith, people, reason: 'people');
        expect(d.note, note, reason: 'note');
        // Anyone not in Splits is flagged as new, so saving can say so.
        expect(d.newPeople, [
          for (final p in people)
            if (!_people.contains(p)) p,
        ], reason: 'new people');
        // Typed and spoken read the same.
        final spoken = parseVoiceEntry(
          said,
          knownPeople: _people,
          spoken: true,
        );
        expect(spoken.amount, amount, reason: 'spoken amount');
        expect(spoken.merchant, merchant, reason: 'spoken merchant');
        expect(spoken.splitWith, people, reason: 'spoken people');
      });
    }
  });

  group('#218 people', () {
    test('"kp" lands on the person already in Splits by initials', () {
      final d = parseVoiceEntry(
        '50 at din tai fung with kp',
        knownPeople: const ['Krishna Priya', 'Sam'],
      );
      expect(d.splitWith, ['Krishna Priya']);
      expect(d.newPeople, isEmpty);
      expect(d.myShare, 25);
    });

    test('split three ways: my share is a third', () {
      final d = parseVoiceEntry(
        'paid 300 for dinner with Sam and Ali',
        knownPeople: _people,
      );
      expect(d.myShare, 100);
    });

    test('"coffee with milk" is not a split', () {
      final d = parseVoiceEntry('18 coffee with milk', knownPeople: _people);
      expect(d.splitWith, isEmpty);
    });

    test('a shop written with a capital is not a person', () {
      final d = parseVoiceEntry(
        'lunch 60 with Carrefour',
        knownPeople: _people,
      );
      expect(d.splitWith, isEmpty);
    });
  });

  group('#218 saved', () {
    test('the note and the new person reach the payment and Splits', () async {
      final f = await Flow.open(now: dubai(2026, 12, 5, 9), payday: 25);
      final d = parseVoiceEntry(
        '50 at din tai fung with kp idc',
        knownPeople: [
          for (final p in splitPeople(await f.repo.splitGroups())) p.name,
        ],
      );
      final s = await saveVoiceDraft(
        f.repo,
        d,
        categories: await f.repo.categories(),
      );
      f.refresh();
      expect(s.note, 'idc');
      expect(s.newPeople, ['KP']);
      expect(s.splitLine, 'Your share AED 25.00 · KP owes you AED 25.00');
      final t = (await f.c.read(transactionsProvider.future)).single;
      expect(t.merchant, 'Din Tai Fung');
      expect(t.category.id, 'dining');
      expect(t.note, startsWith('Idc · Said: “50 at din tai fung'));
      final people = splitPeople(await f.repo.splitGroups());
      expect([for (final p in people) p.name], ['KP']);

      // Said again: KP is known now, nothing new.
      final again = parseVoiceEntry(
        '20 at costa with kp',
        knownPeople: [for (final p in people) p.name],
      );
      expect(again.newPeople, isEmpty);
      final s2 = await saveVoiceDraft(f.repo, again);
      expect(s2.newPeople, isEmpty);
    });
  });
}
