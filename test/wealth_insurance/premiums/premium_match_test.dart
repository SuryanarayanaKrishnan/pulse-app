import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/premium_match.dart';
import 'package:pulse/data/insurance_models.dart';

/// Synthetic rows only: insurer brands are public names, everything else is
/// made up.
double? _fx(String c) => switch (c.toUpperCase()) {
  'AED' => 1.0,
  'INR' => 0.044,
  'USD' => 3.6725,
  _ => null,
};

InsurancePolicy _policy({
  String insurer = 'Sukoon Insurance PJSC',
  int premium = 420000,
  String currency = 'AED',
  PremiumFrequency f = PremiumFrequency.yearly,
  CalDate? start = const CalDate(2026, 1, 15),
  CalDate? renews,
  bool employer = false,
}) => InsurancePolicy(
  id: 'p1',
  kind: PolicyKind.health,
  insurer: insurer,
  premiumMinor: premium,
  currency: currency,
  premiumFrequency: f,
  startOn: start,
  renewsOn: renews,
  employerProvided: employer,
);

LedgerDebit _row(
  String merchant,
  int minor,
  CalDate on, {
  String id = 't',
  String currency = 'AED',
  String? origCurrency,
  int? origMinor,
}) => LedgerDebit(
  id: id,
  merchant: merchant,
  date: on,
  amountMinor: minor,
  currency: currency,
  originalCurrency: origCurrency,
  originalMinor: origMinor,
);

void main() {
  group('insurer names', () {
    test('legal suffixes and abbreviations do not matter', () {
      expect(insurerSimilarity('Sukoon Insurance PJSC', 'SUKOON INS DUBAI'), 1);
      expect(insurerSimilarity('Orient Insurance', 'ORIENT INSURANCE PJSC'), 1);
      expect(
        insurerSimilarity(
          'HDFC ERGO General Insurance Co Ltd',
          'PAYU*HDFCERGO',
        ),
        1,
      );
    });

    test('old and new names of the same insurer match', () {
      expect(insurerSimilarity('Sukoon', 'Oman Insurance Co'), 1);
      expect(insurerSimilarity('GIG Gulf', 'AXA INSURANCE GULF'), 1);
      expect(
        insurerSimilarity('Daman', 'National Health Insurance Co Daman PJSC'),
        1,
      );
      expect(
        insurerSimilarity(
          'Life Insurance Corporation of India',
          'LIC OF INDIA',
        ),
        1,
      );
      expect(insurerSimilarity('Niva Bupa', 'MAX BUPA HEALTH INS'), 1);
    });

    test('different insurers do not match', () {
      expect(insurerSimilarity('Daman', 'ORIENT INSURANCE'), 0);
      expect(insurerSimilarity('HDFC ERGO', 'ICICI LOMBARD GIC'), 0);
      expect(insurerSimilarity('Sukoon', 'CARREFOUR'), 0);
      expect(
        insurerSimilarity('Sample Health Insurance', 'Sample Motors'),
        lessThan(premiumMinNameScore),
      );
    });
  });

  group('UAE rows', () {
    final p = _policy();

    test('same insurer, same amount, near the due date: a match', () {
      final c = scorePremium(
        p,
        _row('SUKOON INS PJSC DUBAI', 420000, const CalDate(2026, 1, 12)),
        fx: _fx,
      );
      expect(c, isNotNull);
      expect(c!.dueOn, const CalDate(2026, 1, 15));
      expect(c.score, greaterThan(premiumAutoLinkScore));
      expect(c.reasons, contains('3 days from the due date'));
    });

    test('a renewal a year on, under the old name, 1% off: a match', () {
      final c = scorePremium(
        p,
        _row('OMAN INSURANCE CO', 425000, const CalDate(2027, 1, 20)),
        fx: _fx,
      );
      expect(c, isNotNull);
      expect(c!.dueOn, const CalDate(2027, 1, 15));
    });

    test('amount more than 5% away: not a match', () {
      expect(
        scorePremium(
          p,
          _row('SUKOON INSURANCE', 460000, const CalDate(2026, 1, 15)),
          fx: _fx,
        ),
        isNull,
      );
    });

    test('outside 20 days of a due date: not a match', () {
      expect(
        scorePremium(
          p,
          _row('SUKOON INSURANCE', 420000, const CalDate(2026, 3, 1)),
          fx: _fx,
        ),
        isNull,
      );
      expect(
        scorePremium(
          p,
          _row('SUKOON INSURANCE', 420000, const CalDate(2026, 2, 5)),
          fx: _fx,
        ),
        isNull,
      );
    });

    test('another insurer at the same amount and day: not a match', () {
      expect(
        scorePremium(
          p,
          _row('ORIENT INSURANCE', 420000, const CalDate(2026, 1, 15)),
          fx: _fx,
        ),
        isNull,
      );
    });

    test('a half-yearly premium is due every six months', () {
      final h = _policy(premium: 150000, f: PremiumFrequency.halfYearly);
      final c = scorePremium(
        h,
        _row('SUKOON', 150000, const CalDate(2026, 7, 10)),
        fx: _fx,
      );
      expect(c!.dueOn, const CalDate(2026, 7, 15));
    });

    test('without a start date the renewal date anchors the premium', () {
      final r = _policy(start: null, renews: const CalDate(2027, 3, 1));
      final c = scorePremium(
        r,
        _row('SUKOON', 420000, const CalDate(2026, 2, 25)),
        fx: _fx,
      );
      expect(c!.dueOn, const CalDate(2026, 3, 1));
    });

    test('employer cover and no-premium policies never match', () {
      final row = _row('SUKOON', 420000, const CalDate(2026, 1, 15));
      expect(scorePremium(_policy(employer: true), row, fx: _fx), isNull);
      expect(
        scorePremium(_policy(f: PremiumFrequency.none), row, fx: _fx),
        isNull,
      );
    });

    test('ranked surest first, excluded ids left out', () {
      final list = matchPremiums(
        p,
        [
          _row('SUKOON', 418000, const CalDate(2026, 1, 30), id: 'far'),
          _row(
            'SUKOON INSURANCE',
            420000,
            const CalDate(2026, 1, 15),
            id: 'best',
          ),
          _row('ORIENT', 420000, const CalDate(2026, 1, 15), id: 'no'),
          _row('SUKOON', 420000, const CalDate(2026, 1, 16), id: 'gone'),
        ],
        fx: _fx,
        exclude: {'gone'},
      );
      expect([for (final c in list) c.debit.id], ['best', 'far']);
    });
  });

  group('Indian rows', () {
    final p = _policy(
      insurer: 'HDFC ERGO General Insurance',
      premium: 2500000,
      currency: 'INR',
      start: const CalDate(2026, 3, 10),
    );

    test('an AED card row with its INR fx tag matches on the tag', () {
      // The tag says INR 25,000 even though today's rate would say 25,454.
      final c = scorePremium(
        p,
        _row(
          'PAYU*HDFCERGO MUMBAI',
          112000,
          const CalDate(2026, 3, 9),
          origCurrency: 'INR',
          origMinor: 2500000,
        ),
        fx: _fx,
      );
      expect(c, isNotNull);
      expect(c!.amountInPolicyMinor, 2500000);
      expect(c.reasons, contains('Same amount after conversion'));
    });

    test('an AED row without a tag is converted at the rate', () {
      final c = scorePremium(
        p,
        _row('HDFC ERGO', 110000, const CalDate(2026, 3, 12)),
        fx: _fx,
      );
      expect(c!.amountInPolicyMinor, 2500000);
    });

    test('an INR row within 5% matches', () {
      expect(
        scorePremium(
          p,
          _row(
            'HDFC ERGO GIC LTD',
            2450000,
            const CalDate(2026, 3, 1),
            currency: 'INR',
          ),
          fx: _fx,
        ),
        isNotNull,
      );
    });

    test('a converted row more than 5% away does not', () {
      expect(
        scorePremium(
          p,
          _row('HDFC ERGO', 130000, const CalDate(2026, 3, 10)),
          fx: _fx,
        ),
        isNull,
      );
    });

    test('no rate known: not guessed', () {
      expect(
        scorePremium(
          p,
          _row('HDFC ERGO', 110000, const CalDate(2026, 3, 10)),
          fx: (c) => c == 'AED' ? 1 : null,
        ),
        isNull,
      );
    });

    test('another Indian insurer does not match', () {
      expect(
        scorePremium(
          p,
          _row(
            'ICICI LOMBARD GIC',
            2500000,
            const CalDate(2026, 3, 10),
            currency: 'INR',
          ),
          fx: _fx,
        ),
        isNull,
      );
    });

    test('LIC under its long name matches the short one', () {
      final lic = _policy(
        insurer: 'LIC',
        premium: 1800000,
        currency: 'INR',
        f: PremiumFrequency.quarterly,
        start: const CalDate(2025, 6, 28),
      );
      final c = scorePremium(
        lic,
        _row(
          'LIFE INSURANCE CORPORATION OF INDIA',
          1800000,
          const CalDate(2026, 12, 26),
          currency: 'INR',
        ),
        fx: _fx,
      );
      expect(c!.dueOn, const CalDate(2026, 12, 28));
    });
  });

  group('missed premium note', () {
    final p = _policy(start: const CalDate(2025, 11, 30));
    String money(String c, int m) => '$c ${m ~/ 100}';
    String date(CalDate d) => d.toIso();

    PremiumNote? note(CalDate today, List<CalDate> linked) => missedPremiumNote(
      p,
      linkedDates: linked,
      today: today,
      title: 'Sukoon health',
      money: money,
      date: date,
    );

    test('shows after the due date plus 15 days of grace', () {
      final last = [const CalDate(2025, 11, 28)];
      expect(note(const CalDate(2026, 12, 15), last), isNull);
      final n = note(const CalDate(2026, 12, 16), last);
      expect(n, isNotNull);
      expect(n!.dueOn, const CalDate(2026, 11, 30));
      expect(n.text, contains('AED 4200'));
      expect(n.text, contains('If you paid it another way'));
    });

    test('not when this year is paid', () {
      expect(
        note(const CalDate(2026, 12, 22), [
          const CalDate(2025, 11, 28),
          const CalDate(2026, 12, 2),
        ]),
        isNull,
      );
    });

    test('not for a policy whose payments are not tracked', () {
      expect(note(const CalDate(2026, 12, 22), const []), isNull);
    });
  });
}
