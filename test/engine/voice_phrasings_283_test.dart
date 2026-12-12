import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/core/utils/app_clock.dart';

/// #283: the way people really say amounts, corrections, uneven splits,
/// debts, refunds and several payments in one go.
void main() {
  setUp(() => AppClock.source = () => DateTime.utc(2026, 12, 5, 8));
  tearDown(() => AppClock.source = DateTime.now);

  VoiceDraft p(String s) =>
      parseVoiceEntry(s, knownPeople: const ['KP', 'Omar'], spoken: true);

  group('thousands', () {
    for (final (said, want) in [
      ('one point five thousand at ikea', 1500.0),
      ('1.5 thousand at ikea', 1500.0),
      ('two point five k at ikea', 2500.0),
      ('2.5k at ikea', 2500.0),
      ('2k at ikea', 2000.0),
      ('3 thousand at ikea', 3000.0),
    ]) {
      test('"$said" is $want', () {
        final d = p(said);
        expect(d.amount, want);
        expect(d.merchant, 'IKEA');
      });
    }
  });

  group('corrections: the amount said last wins', () {
    for (final said in [
      '50 at carrefour no wait 60',
      '50 at carrefour sorry 60',
      '50 at carrefour i mean 60',
      '50 at carrefour actually it was 60',
      '50 at carrefour make that 60',
    ]) {
      test(said, () {
        final d = p(said);
        expect(d.amount, 60);
        expect(d.merchant, 'Carrefour');
      });
    }
  });

  group('uneven splits, me first', () {
    test('"split 70 30 with kp" with no total: 100, mine 70', () {
      final d = p('split 70 30 with kp');
      expect(d.amount, 100);
      expect(d.splitWith, ['KP']);
      expect(d.shares, {'KP': 30.0});
      expect(d.myShare, 70);
    });

    test('"100 at nandos split 70 30 with kp": amounts', () {
      final d = p('100 at nandos split 70 30 with kp');
      expect(d.amount, 100);
      expect(d.merchant, 'Nandos');
      expect(d.shares, {'KP': 30.0});
      expect(d.myShare, 70);
    });

    test('"120 at nandos split 60 percent 40 with kp": percentages', () {
      final d = p('120 at nandos split 60 percent 40 with kp');
      expect(d.amount, 120);
      expect(d.merchant, 'Nandos');
      expect(d.shares, {'KP': 48.0});
      expect(d.myShare, 72);
    });

    test('"split 50 50" stays an equal split', () {
      final d = p('100 at nandos split 50 50 with kp');
      expect(d.shares, isEmpty);
      expect(d.myShare, 50);
    });
  });

  group('debts', () {
    test('"kp owes me 30": all of it is theirs', () {
      final d = p('kp owes me 30');
      expect(d.amount, 30);
      expect(d.splitWith, ['KP']);
      expect(d.paidBy, isNull);
      expect(d.myShare, 0);
      expect(d.merchant, isNull, reason: 'not "KP Owes"');
    });

    test('"i owe kp 25 for lunch": they paid, all of it is mine', () {
      final d = p('i owe kp 25 for lunch');
      expect(d.amount, 25);
      expect(d.paidBy, 'KP');
      expect(d.myShare, 25);
    });
  });

  test('a refund from an unknown shop is other income, not salary', () {
    final d = p('refund 40 from xyz traders');
    expect(d.income, isTrue);
    expect(d.categoryId, 'other_income');
  });

  group('several payments in one sentence', () {
    List<VoiceDraft> many(String s) =>
        parseVoiceEntries(s, knownPeople: const ['KP', 'Omar'], spoken: true);

    test('"50 at carrefour and 30 at vox" is two payments', () {
      final ds = many('50 at carrefour and 30 at vox');
      expect([for (final d in ds) d.amount], [50, 30]);
      expect([for (final d in ds) d.merchant], ['Carrefour', 'VOX Cinemas']);
    });

    test('words, "also" and "plus" make three', () {
      final ds = many(
        'fifty at carrefour, also thirty at vox plus 12 for coffee',
      );
      expect([for (final d in ds) d.amount], [50, 30, 12]);
    });

    for (final said in [
      '50 at marks and spencer',
      '100 at vox split with kp and omar',
      'one hundred and fifty at ikea',
      'coffee and cake 20 at costa',
    ]) {
      test('"$said" stays one payment', () {
        expect(many(said), hasLength(1));
      });
    }
  });

  test('dates still read', () {
    expect(p('45 at carrefour last friday').daysAgo, 1);
    expect(p('45 at carrefour on the 3rd').daysAgo, 2);
  });
}
