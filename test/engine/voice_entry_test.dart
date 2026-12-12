import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/core/utils/app_clock.dart';

/// Phrases people actually say, and what Pulse must save for each.
void main() {
  // Saturday 5 Dec 2026, noon Dubai.
  setUp(() => AppClock.source = () => DateTime.utc(2026, 12, 5, 8));
  tearDown(() => AppClock.source = DateTime.now);

  VoiceDraft p(String s, {List<String> people = const []}) =>
      parseVoiceEntry(s, knownPeople: people);

  test('50 aed in carrefour -> groceries', () {
    final d = p('50 aed in carrefour');
    expect(d.amount, 50);
    expect(d.currency, 'AED');
    expect(d.merchant, 'Carrefour');
    expect(d.categoryId, 'groceries');
    expect(d.isSplit, isFalse);
    expect(d.ready, isTrue);
  });

  test('100 aed at vox split with kp equally -> movies, KP owes 50', () {
    final d = p('100 AED at Vox split with KP equally');
    expect(d.amount, 100);
    expect(d.merchant, 'VOX Cinemas');
    expect(d.categoryId, 'entertainment');
    expect(d.splitWith, ['KP']);
    expect(d.paidBy, isNull);
    expect(d.myShare, 50);
  });

  test('recogniser variants of the same sentence', () {
    for (final s in [
      'AED 50 at Carrefour',
      'aed50 carrefour',
      '50 dirhams at Carrefour.',
      'fifty dirhams in carrefour',
      'Spent 50 dhs at Carrefour',
      '50 bucks carrefour',
      'I paid 50 AED at Carrefour today',
    ]) {
      final d = p(s);
      expect(d.amount, 50, reason: s);
      expect(d.merchant, 'Carrefour', reason: s);
      expect(d.categoryId, 'groceries', reason: s);
      expect(d.isSplit, isFalse, reason: s);
      expect(d.daysAgo, 0, reason: s);
    }
  });

  test('spoken numbers', () {
    expect(p('two hundred fifty at lulu').amount, 250);
    expect(p('two hundred and fifty at lulu').amount, 250);
    expect(p('a hundred at vox').amount, 100);
    expect(p('one thousand two hundred rent').amount, 1200);
    expect(p('twelve point five on coffee').amount, 12.5);
    expect(p('1,250 AED at IKEA').amount, 1250);
    expect(p('12.75 aed at starbucks').amount, 12.75);
    expect(p('2k at emirates').amount, 2000);
  });

  test('category from words beats the merchant guess', () {
    final d = p('200 at joes for dinner');
    expect(d.amount, 200);
    expect(d.merchant, 'Joes');
    expect(d.categoryId, 'dining');
    expect(d.categoryFromWords, isTrue);

    final coffee = p('30 on coffee');
    expect(coffee.amount, 30);
    expect(coffee.categoryId, 'dining');

    expect(p('45 aed taxi').categoryId, 'transport');
    expect(p('80 for movies').categoryId, 'entertainment');
    expect(p('15 aed pharmacy').categoryId, 'health');
  });

  test('remembered category for a merchant is used when nothing is said', () {
    final d = parseVoiceEntry(
      '60 at Joes',
      rememberedCategory: (m) => m == 'Joes' ? 'dining' : null,
    );
    expect(d.categoryId, 'dining');
    expect(d.categoryFromWords, isFalse);
  });

  test('unknown merchant: no category, still ready to save', () {
    final d = p('75 at blue moon store');
    expect(d.merchant, 'Blue Moon Store');
    expect(d.categoryId, isNull);
    expect(d.ready, isTrue);
  });

  test('split phrasing variants', () {
    for (final s in [
      'split 100 with kp at vox',
      '100 at vox, split equally with KP',
      '100 aed vox split with k p',
      '100 aed vox split it with kay pee',
      '100 at vox shared with kp',
      '100 at vox half and half with kp',
      '100 at vox fifty fifty with kp',
    ]) {
      final d = p(s, people: const ['KP', 'Ali']);
      expect(d.amount, 100, reason: s);
      expect(d.merchant, 'VOX Cinemas', reason: s);
      expect(d.splitWith, ['KP'], reason: s);
      expect(d.myShare, 50, reason: s);
    }
  });

  test('split among several people', () {
    final d = p(
      '90 at shake shack split between kp and ali',
      people: const ['KP', 'Ali'],
    );
    expect(d.amount, 90);
    expect(d.splitWith, ['KP', 'Ali']);
    expect(d.myShare, 30);
    expect(d.merchant, 'Shake Shack');
  });

  test('known names win over spoken spelling', () {
    expect(
      p('100 at vox split with kp', people: const ['Krishna Prasad']).splitWith,
      ['Krishna Prasad'],
    );
    // Sounds the same; the recogniser picks a spelling.
    expect(p('100 at vox split with sarah', people: const ['Sara']).splitWith, [
      'Sara',
    ]);
    expect(p('100 at vox split with ali', people: const ['Ala']).splitWith, [
      'Ali',
    ], reason: 'three-letter names are never guessed');
    expect(
      p('100 at vox split with mohammad', people: const ['Mohammed']).splitWith,
      ['Mohammed'],
    );
    expect(
      p('100 at vox split with ali', people: const ['Ali Khan']).splitWith,
      ['Ali Khan'],
    );
  });

  test('someone else paid', () {
    final d = p('kp paid 100 at vox split equally', people: const ['KP']);
    expect(d.amount, 100);
    expect(d.paidBy, 'KP');
    expect(d.splitWith, ['KP']);
    expect(d.myShare, 50);
    expect(d.merchant, 'VOX Cinemas');

    final e = p(
      '120 at nandos paid by ali split with me',
      people: const ['Ali'],
    );
    expect(e.paidBy, 'Ali');
    expect(e.splitWith, ['Ali']);
    expect(e.merchant, 'Nandos');

    expect(p('I paid 100 at vox split with kp').paidBy, isNull);
    expect(p('i just paid 40 at lulu').paidBy, isNull);
  });

  test('dates', () {
    expect(p('50 at carrefour yesterday').daysAgo, 1);
    expect(p('yesterday 50 at carrefour').daysAgo, 1);
    expect(p('50 at carrefour last night').daysAgo, 1);
    expect(p('50 at carrefour day before yesterday').daysAgo, 2);
    // Today is Saturday.
    expect(p('50 at carrefour on thursday').daysAgo, 2);
    expect(p('50 at carrefour last saturday').daysAgo, 7);
    expect(p('50 at carrefour yesterday').merchant, 'Carrefour');
  });

  test('income', () {
    final d = p('received 500 from kp');
    expect(d.income, isTrue);
    expect(d.amount, 500);
    expect(d.splitWith, isEmpty);
    final s = p('salary 15000');
    expect(s.income, isTrue);
    expect(s.categoryId, 'salary');
  });

  test('foreign currency is heard but not saved without a look', () {
    final d = p('20 dollars at amazon');
    expect(d.amount, 20);
    expect(d.currency, 'USD');
    expect(d.ready, isFalse);
    expect(p('15 euros at zara').currency, 'EUR');
    expect(p(r'$40 at apple').currency, 'USD');
  });

  test('no amount: nothing to save', () {
    final d = p('at carrefour');
    expect(d.amount, isNull);
    expect(d.ready, isFalse);
    expect(p('').ready, isFalse);
    expect(p('zero at lulu').ready, isFalse);
  });

  test(
    '"with KP" at the end is a split (surya, 7 Dec), "with milk" is not',
    () {
      expect(p('100 at vox with kp').splitWith, ['KP']);
      expect(p('15 for coffee with milk').isSplit, isFalse);
    },
  );

  group('what the recogniser gets wrong', () {
    test('"k4" and friends are Carrefour (surya, 6 Dec)', () {
      for (final heard in [
        '50 aed in k4',
        '50 AED at K4',
        '50 dirhams at car four',
        'fifty dirhams at carry four',
        '50 at carrefore',
        '50 at Kerfur',
        '50 aed at K 4',
      ]) {
        final d = p(heard);
        expect(d.amount, 50, reason: heard);
        expect(d.merchant, 'Carrefour', reason: heard);
        expect(d.categoryId, 'groceries', reason: heard);
      }
    });

    test("Apple's backup: '50 dirham Z car four' (simulator, 7 Dec)", () {
      final d = p('50 dirham Z car four');
      expect(d.amount, 50);
      expect(d.merchant, 'Carrefour');
    });

    test('"100 at Set Al Sham" heard as 108 (surya, 7 Dec)', () {
      for (final heard in [
        '108 Saal Syam',
        '108 set al sham',
        'one hundred had set al sham',
        'ONE HUNDRED ADSET AL-SHEM',
        'ONE HUNDRED ATSET AL-SHEM',
      ]) {
        final d = parseVoiceEntry(
          heard,
          knownMerchants: const ['Set Al Sham'],
          spoken: true,
        );
        expect(d.amount, 100, reason: heard);
        if (!heard.contains('Saal')) {
          expect(d.merchant, 'Set Al Sham', reason: heard);
        }
      }
    });

    test('a share of a cost from someone is money in', () {
      for (final said in [
        'rent share from flatmate 1500',
        'got 1500 rent share from flatmate',
        '1500 my half from sara',
      ]) {
        final d = parseVoiceEntry(said);
        expect(d.income, isTrue, reason: said);
        expect(d.amount, 1500, reason: said);
      }
    });

    test('typed amounts ending in 8 stay as typed', () {
      for (final typed in [
        '208 spinneys yesterday',
        '208 spinneys',
        '108 set al sham',
        '1,208 carrefour',
        '2008 carrefour',
        '158 noon',
      ]) {
        final d = parseVoiceEntry(typed);
        final want = double.parse(
          RegExp(r'[\d,]+').firstMatch(typed)![0]!.replaceAll(',', ''),
        );
        expect(d.amount, want, reason: typed);
      }
      final d = parseVoiceEntry('208 spinneys yesterday');
      expect(d.merchant, 'Spinneys');
      expect(d.daysAgo, 1);
    });

    test('AED heard as "eight", "a ed", "aid"', () {
      expect(
        p('paid one hundred and twenty eight ED for groceries at Lulu').amount,
        120,
      );
      expect(p('two hundred eighty D for dinner at Ravi').amount, 200);
      expect(p('Spinneys 78 aid').amount, 78);
      expect(p('64a ed at Aster pharmacy').amount, 64);
      expect(p('Talabat sixty four durams').amount, 64);
      // Said on purpose: stays.
      expect(p('28 AED at Lulu').amount, 28);
      expect(p('38 carrefour').amount, 38);
      expect(p('128 dirhams at Lulu').amount, 128);
    });

    test('"50 at din tai fung with kp" (surya, 7 Dec): split, dining', () {
      for (final heard in [
        '50 at din tai fung with kp',
        'FIFTY AT DINTAI FUNG WITH KP',
        'FIFTY AT DIN TAI FUNG WITH K P',
      ]) {
        final d = parseVoiceEntry(heard, knownPeople: const ['KP']);
        expect(d.amount, 50, reason: heard);
        expect(d.splitWith, ['KP'], reason: heard);
        expect(d.myShare, 25, reason: heard);
        expect(
          d.merchant!.toLowerCase().replaceAll(' ', ''),
          'dintaifung',
          reason: heard,
        );
        expect(d.categoryId, 'dining', reason: heard);
      }
      // With a friend by name, too.
      final ali = parseVoiceEntry(
        '80 at zuma with ali and sara',
        knownPeople: const ['Ali', 'Sara'],
      );
      expect(ali.splitWith, ['Ali', 'Sara']);
      // Not a person: no split.
      final milk = p('15 for coffee with milk');
      expect(milk.splitWith, isEmpty);
    });

    test('names that sound alike snap to the merchant', () {
      expect(p('Talibat order 64 dirhams').merchant, 'Talabat');
      expect(p('Kareem ride 27 AED').merchant, 'Careem');
      expect(p('Edisalet bill 299 dirhams').merchant, 'e&');
      expect(p('Choy Rams 42 dirhams').merchant, 'Choithrams');
      expect(p('Uber to the airport 95 dirhams').merchant, 'Uber');
      // Unknown places are left as said.
      expect(p('20 at Blue Moon Store').merchant, 'Blue Moon Store');
      expect(p('40 at Operation Falafel').merchant, 'Operation Falafel');
    });

    test('other UAE merchants as they are misheard', () {
      expect(p('30 at star bucks').merchant, 'Starbucks');
      expect(
        p('30 at star bucks').amount,
        30,
        reason: 'bucks is not the currency here',
      );
      expect(p('45 at lou lou').merchant, 'Lulu');
      expect(p('120 tala bat').merchant, 'Talabat');
      expect(p('100 at box cinemas split with kp').merchant, 'VOX Cinemas');
      expect(p('100 at box split with kp').merchant, 'VOX Cinemas');
      expect(p('35 at career').merchant, 'Careem');
      expect(p('200 at ad knock').merchant, 'ADNOC');
    });

    test('a friend called Karim is still Karim', () {
      final d = p('100 at vox split with karim');
      expect(d.splitWith, ['Karim']);
      expect(d.merchant, 'VOX Cinemas');
    });

    test('a near spelling snaps to your own merchant', () {
      final d = parseVoiceEntry(
        '40 at mamas kichen',
        knownMerchants: const ['Mamas Kitchen', 'Blue Moon'],
      );
      expect(d.merchant, 'Mamas Kitchen');
      // Too far off: kept as said.
      expect(
        parseVoiceEntry(
          '40 at moon light',
          knownMerchants: const ['Blue Moon'],
        ).merchant,
        'Moon Light',
      );
    });
  });

  group('has the person finished?', () {
    test('a whole payment ends on a short pause', () {
      expect(voiceSentenceComplete('50 aed in carrefour'), isTrue);
      expect(
        voiceSentenceComplete('100 aed at vox split with kp equally'),
        isTrue,
      );
      expect(voiceSentenceComplete('30 on coffee'), isTrue);
    });

    test('mid-sentence keeps listening', () {
      for (final t in [
        '',
        '50',
        '50 aed',
        '50 aed at',
        '50 aed in',
        '100 aed at vox split',
        '100 aed at vox split with',
        '100 at vox split with kp and',
        'at carrefour',
        'two hundred and',
      ]) {
        expect(voiceSentenceComplete(t), isFalse, reason: '"$t"');
      }
    });
  });

  test('hints: your people and merchants first, at most 100, no repeats', () {
    final h = voiceHints(
      people: const ['KP'],
      merchants: const ['Mamas Kitchen', 'carrefour'],
    );
    expect(h.take(3), ['KP', 'Mamas Kitchen', 'carrefour']);
    expect(h.where((x) => x.toLowerCase() == 'carrefour'), hasLength(1));
    expect(h, contains('VOX Cinemas'));
    expect(h.length, lessThanOrEqualTo(100));
    expect(
      frequentMerchants([
        'Lulu',
        'Carrefour',
        'carrefour',
        'Lulu',
        'Lulu',
        'Noon',
      ]),
      ['Lulu', 'Carrefour', 'Noon'],
    );
  });

  group('say the card, or tap it', () {
    const cards = [
      VoiceCardOption(
        id: 'mashreq-cashback',
        issuer: 'Mashreq',
        name: 'Cashback',
        last4: '1234',
        nickname: 'groceries card',
      ),
      VoiceCardOption(
        id: 'mashreq-plat',
        issuer: 'Mashreq',
        name: 'Platinum',
        last4: '2468',
      ),
      VoiceCardOption(
        id: 'enbd',
        issuer: 'Emirates NBD',
        name: 'Duo',
        last4: '5678',
      ),
      VoiceCardOption(
        id: 'adcb',
        issuer: 'ADCB',
        name: '365 Cashback',
        last4: '9012',
      ),
      VoiceCardOption(
        id: 'ei',
        issuer: 'Emirates Islamic',
        name: 'Skywards',
        last4: '3456',
      ),
      VoiceCardOption(
        id: 'fab',
        issuer: 'FAB',
        name: 'Cashback',
        last4: '7890',
      ),
    ];
    VoiceDraft c(String t) =>
        parseVoiceEntry(t, knownPeople: const ['KP'], knownCards: cards);

    test('issuer, product, last4, nickname and Arabic resolve', () {
      expect(
        c('45 dirhams coffee on my Mashreq Cashback card').cardId,
        'mashreq-cashback',
      );
      expect(c('45 at costa on my mashreq platinum').cardId, 'mashreq-plat');
      expect(c('120 at carrefour on the enbd card').cardId, 'enbd');
      expect(c('80 at vox on my adcb 365 card').cardId, 'adcb');
      expect(c('200 at spinneys on emirates islamic').cardId, 'ei');
      expect(c('60 at enoc on my fab card').cardId, 'fab');
      expect(c('45 coffee on card ending 1234').cardId, 'mashreq-cashback');
      expect(c('45 coffee on my 9012 card').cardId, 'adcb');
      expect(c('45 coffee on my groceries card').cardId, 'mashreq-cashback');
      expect(c('45 coffee using my skywards card').cardId, 'ei');
      expect(c('45 coffee on بطاقة الإمارات دبي الوطني').cardId, 'enbd');
      expect(c('45 قهوة على بطاقة المشرق كاش باك').cardId, 'mashreq-cashback');
    });

    test('merchant stays clean and amount is the spend, not the last4', () {
      final d = c('45 at costa on card ending 1234');
      expect(d.amount, 45);
      expect(d.merchant, contains('Costa'));
      expect(c('45 coffee on my groceries card').merchant, 'Coffee');
    });

    test('ambiguous or unsaid asks by tap, never guesses', () {
      for (final t in [
        '45 coffee on my mashreq card',
        '45 coffee on my cashback card',
        '45 coffee on my card',
        '45 coffee on apple pay',
        '45 dirhams coffee',
      ]) {
        final d = c(t);
        expect(d.cardId, isNull, reason: t);
        expect(d.needsCardTap, isTrue, reason: t);
      }
      expect(c('45 coffee on my mashreq card').cardCandidates, [
        'mashreq-cashback',
        'mashreq-plat',
      ]);
    });

    test('cash said outright needs no card question', () {
      final d = c('45 coffee paid in cash');
      expect(d.paidCash, isTrue);
      expect(d.needsCardTap, isFalse);
    });
  });
}
