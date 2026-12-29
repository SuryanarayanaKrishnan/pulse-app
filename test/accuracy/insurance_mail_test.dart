// Insurance mail detector (#554): accuracy on the synthetic corpus and unit
// tests for the formats it must read.
//
// The corpus comes from tool/gen_insurance_mail_corpus.py. The tuning set
// (train.json) is what the rules were shaped on; the held-out set
// (heldout.json) uses other templates, wording, layouts and insurers and
// is the gate: per source (region x html/text) detection, kind, renewal
// date and premium must each be at least 95%, and no negative (promotion,
// quote, cross sell, newsletter, card benefit, bank statement) may come
// back as a policy.
//
// The detector is rules only, so "AI on" and "AI off" are the same path.
//
//   flutter test test/accuracy/insurance_mail_test.dart
//   INSURANCE_MAIL_MISSES=1 flutter test test/accuracy/insurance_mail_test.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/insurance_mail.dart';
import 'package:pulse/data/insurance_models.dart';

import 'accuracy_report.dart';

const _dir = 'test/fixtures/insurance_mail';
const _gate = 0.95;

List<Map<String, dynamic>> _load(String name) =>
    (jsonDecode(File('$_dir/$name.json').readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();

InsuranceMailResult? _run(Map<String, dynamic> c) => detectInsuranceMail(
  from: c['from'] as String,
  subject: c['subject'] as String,
  body: c['body'] as String,
  receivedAt: DateTime.parse(c['receivedAt'] as String),
);

class _Score {
  _Score(String set)
    : detect = Tally('$set: detection (positives and negatives)'),
      kind = Tally('$set: kind'),
      renewal = Tally('$set: renewal or expiry date'),
      premium = Tally('$set: premium and currency'),
      insurer = Tally('$set: insurer (reported, not gated)'),
      policyKind = Tally('$set: policy kind guess (reported, not gated)'),
      policyKindSafe = Tally(
        '$set: policy kind not guessed wrong, "other" when unsure '
        '(reported, not gated)',
      ),
      claim = Tally('$set: claim status'),
      ref = Tally('$set: policy reference last 4'),
      negatives = Tally('$set: negatives kept out');
  final Tally detect, kind, renewal, premium, insurer, policyKind, claim, ref;
  final Tally policyKindSafe;
  final Tally negatives;
  final siAsPremium = <String>[];
}

_Score _score(String set, List<Map<String, dynamic>> cases) {
  final s = _Score(set);
  for (final c in cases) {
    final id = c['id'] as String;
    final src = c['source'] as String;
    final e = c['expect'] as Map<String, dynamic>;
    final r = _run(c);
    final positive = e['detect'] as bool;
    s.detect.one(src, (r != null) == positive, '$id: detect ${r != null}');
    if (!positive) {
      s.negatives.one(
        e['why'] as String,
        r == null,
        '$id: false policy ${r?.kind.wire}',
      );
      continue;
    }
    final kind = e['kind'] as String;
    s.kind.one(src, r?.kind.wire == kind, '$id: kind ${r?.kind.wire} != $kind');
    if (kind == 'claim_update') {
      s.claim.one(
        src,
        r?.claimStatus?.wire == e['claimStatus'],
        '$id: claim ${r?.claimStatus?.wire} != ${e['claimStatus']}',
      );
    } else {
      final want = e['renewsOn'] as String?;
      s.renewal.one(
        src,
        r != null && r.renewsOn?.toIso() == want,
        '$id: renews ${r?.renewsOn} != $want',
      );
      final wantP = e['premiumMinor'] as int?;
      s.premium.one(
        src,
        r != null &&
            r.premiumMinor == wantP &&
            (wantP == null || r.currency == e['currency']),
        '$id: premium ${r?.premiumMinor} ${r?.currency} != $wantP',
      );
      final si = e['sumInsuredMinor'] as int?;
      if (si != null && r?.premiumMinor == si) s.siAsPremium.add(id);
      s.ref.one(
        src,
        r?.policyRefLast4 == e['ref4'],
        '$id: ref ${r?.policyRefLast4} != ${e['ref4']}',
      );
    }
    s.insurer.one(
      src,
      r != null &&
          r.insurer.toLowerCase() == (e['insurer'] as String).toLowerCase(),
      '$id: insurer "${r?.insurer}" != "${e['insurer']}"',
    );
    s.policyKind.one(
      src,
      r?.policyKind.wire == e['policyKind'],
      '$id: policy kind ${r?.policyKind.wire} != ${e['policyKind']}',
    );
    s.policyKindSafe.one(
      src,
      r != null &&
          (r.policyKind.wire == e['policyKind'] ||
              r.policyKind == PolicyKind.other),
      '$id: wrong policy kind ${r?.policyKind.wire} != ${e['policyKind']}',
    );
  }
  return s;
}

String _report(_Score s) {
  final b = StringBuffer();
  for (final t in [
    s.detect,
    s.kind,
    s.renewal,
    s.premium,
    s.claim,
    s.ref,
    s.insurer,
    s.policyKind,
    s.policyKindSafe,
    s.negatives,
  ]) {
    b.writeln(t.table(groupHeader: 'Source'));
  }
  if (Platform.environment['INSURANCE_MAIL_MISSES'] != null) {
    for (final t in [
      s.detect,
      s.kind,
      s.renewal,
      s.premium,
      s.claim,
      s.ref,
      s.insurer,
      s.policyKindSafe,
      s.negatives,
    ]) {
      for (final f in t.fails) {
        b.writeln('- ${t.title}: $f');
      }
    }
  }
  return b.toString();
}

void _gateAll(_Score s) {
  for (final t in [s.detect, s.kind, s.renewal, s.premium]) {
    for (final g in t.groups) {
      expect(
        t.rate(g),
        greaterThanOrEqualTo(_gate),
        reason:
            '${t.title} [$g] ${t.okOf(g)}/${t.allOf(g)}\n'
            '${t.fails.where((f) => f.startsWith('[$g]')).take(8).join('\n')}',
      );
    }
  }
  expect(
    s.negatives.ok,
    s.negatives.all,
    reason: 'false policies:\n${s.negatives.fails.join('\n')}',
  );
  expect(s.siAsPremium, isEmpty, reason: 'sum insured taken as the premium');
}

InsuranceMailResult? _d(
  String body, {
  String from = 'Renewals <noreply@damanhealth.ae>',
  String subject = 'Renewal reminder',
  DateTime? at,
}) => detectInsuranceMail(
  from: from,
  subject: subject,
  body: body,
  receivedAt: at ?? DateTime.utc(2026, 12, 1, 8),
);

void main() {
  final train = _load('train');
  final held = _load('heldout');

  test('corpus is well formed and the sets are apart', () {
    expect(train.length, greaterThanOrEqualTo(300));
    expect(held.length, greaterThanOrEqualTo(250));
    final trainTemplates = train.map((c) => c['template']).toSet();
    final heldTemplates = held.map((c) => c['template']).toSet();
    expect(trainTemplates.intersection(heldTemplates), isEmpty);
    final bodies = train.map((c) => c['body']).toSet();
    expect(held.where((c) => bodies.contains(c['body'])), isEmpty);
    for (final set in [train, held]) {
      final negs = set.where((c) => c['expect']['detect'] == false).length;
      expect(negs / set.length, inInclusiveRange(0.25, 0.45));
      for (final src in ['uae-html', 'uae-text', 'india-html', 'india-text']) {
        expect(
          set.where((c) => c['source'] == src).length,
          greaterThanOrEqualTo(40),
          reason: src,
        );
      }
    }
  });

  test('tuning set', () {
    final s = _score('Tuning set', train);
    writeReport('insurance_mail_train', _report(s));
    _gateAll(s);
  });

  test('held-out set: 95% per source, no false policy', () {
    final s = _score('Held-out set', held);
    writeReport('insurance_mail_heldout', _report(s));
    _gateAll(s);
  });

  group('amounts', () {
    test('lakh grouping, Rs. with /-, and the rupee sign', () {
      final r = _d(
        'Policy No. 123456789\nPremium due date: 15/02/2027\n'
        'Premium amount: Rs. 1,23,456/-\nSum assured: ₹10 lakh',
        from: 'LIC <noreply@licindia.in>',
        subject: 'Premium due notice',
      )!;
      expect(r.kind, InsuranceMailKind.renewalDue);
      expect(r.premiumMinor, 12345600);
      expect(r.currency, 'INR');
      expect(r.sumInsuredMinor, 100000000);
      expect(r.insurer, 'LIC');
    });

    test('INR, ₹ with paise and crore', () {
      for (final (s, want) in [
        ('INR 12,345.50', 1234550),
        ('₹ 9,87,654.32', 98765432),
        ('Rs.4,500', 450000),
        ('₹ 2,500.00', 250000),
      ]) {
        final r = _d(
          'Your health policy no. OG-26-1234-5678-00001234 is due for renewal on 01/03/2027.\n'
          'Renewal premium: $s\nSum insured: ₹1 Crore',
          from: 'Care <renewals@careinsurance.com>',
        )!;
        expect(r.premiumMinor, want, reason: s);
        expect(r.currency, 'INR');
        expect(r.sumInsuredMinor, 1000000000);
      }
    });

    test('AED and Dhs, before or after the figure', () {
      for (final (s, want) in [
        ('AED 1,250.00', 125000),
        ('Dhs 980', 98000),
        ('Dhs. 2,400.50', 240050),
        ('3,100.75 AED', 310075),
        ('AED4,000', 400000),
      ]) {
        final r = _d(
          'Your motor policy MOT12345678 expires on 1-Mar-2027.\nRenewal premium: $s',
          from: 'Orient <renewals@orientinsurance.ae>',
        )!;
        expect(r.premiumMinor, want, reason: s);
        expect(r.currency, 'AED');
        expect(r.policyKind, PolicyKind.motor);
      }
    });

    test('a bare figure under a header that names the currency', () {
      final r = _d(
        '<table><tr><td>Policy #</td><td>DXB123456789</td></tr>'
        '<tr><td>Renewal due on</td><td>01/03/2027</td></tr>'
        '<tr><td>Renewal premium (AED)</td><td>1,234.50</td></tr></table>',
      )!;
      expect(r.premiumMinor, 123450);
      expect(r.currency, 'AED');
    });

    test('the total wins over the net premium and the tax', () {
      final r = _d(
        'Your policy P0123456789 will expire on 01/03/2027.\n'
        'Net premium: ₹10,000\nGST 18%: ₹1,800\nTotal premium payable: ₹11,800',
        from: 'HDFC ERGO <noreply@hdfcergo.com>',
      )!;
      expect(r.premiumMinor, 1180000);
    });

    test('a sum insured is never the premium', () {
      final r = _d(
        'Your policy HLT-1234567 is due for renewal on 01/03/2027.\n'
        'Sum insured: AED 500,000',
      )!;
      expect(r.premiumMinor, isNull);
      expect(r.sumInsuredMinor, 50000000);
    });
  });

  group('dates read day first', () {
    for (final (s, want) in [
      ('01/03/2027', '2027-03-01'),
      ('1/3/2027', '2027-03-01'),
      ('01-03-2027', '2027-03-01'),
      ('01.03.2027', '2027-03-01'),
      ('1-Mar-2027', '2027-03-01'),
      ('01-MAR-2027', '2027-03-01'),
      ('1 March 2027', '2027-03-01'),
      ('1st March 2027', '2027-03-01'),
      ('March 1, 2027', '2027-03-01'),
      ('Mar 01, 2027', '2027-03-01'),
      ('2027-03-01', '2027-03-01'),
      ('12/01/2027', '2027-01-12'),
    ]) {
      test(s, () {
        final r = _d(
          'Your policy no. HLT-7654321 is due for renewal on $s.\n'
          'Renewal premium: AED 4,100',
        )!;
        expect(r.renewsOn, CalDate.parse(want));
      });
    }

    test('the end of the period of insurance, not its start', () {
      final r = _d(
        'Your policy has been issued.\nPolicy Number: P/01/123456/2026\n'
        'Period of insurance: 02/03/2026 to 01/03/2027\nTotal premium: AED 2,000',
        subject: 'Policy schedule',
      )!;
      expect(r.kind, InsuranceMailKind.policyIssued);
      expect(r.renewsOn, const CalDate(2027, 3, 1));
      expect(r.startOn, const CalDate(2026, 3, 2));
    });

    test('a grace period end is not the due date', () {
      final r = _d(
        'Policy No. 987654321\nPremium due date: 15/02/2027\n'
        'Grace period up to 17/03/2027\nPremium amount: ₹24,000',
        from: 'LIC <noreply@licindia.in>',
      )!;
      expect(r.renewsOn, const CalDate(2027, 2, 15));
    });
  });

  group('kinds', () {
    test('premium receipt with the next due date', () {
      final r = _d(
        'We have received your premium of ₹12,000 for policy no. 123456789 on 10/12/2026.\n'
        'Next premium due date: 10/12/2027',
        from: 'SBI Life <noreply@sbilife.co.in>',
        subject: 'Premium receipt',
      )!;
      expect(r.kind, InsuranceMailKind.premiumPaid);
      expect(r.premiumMinor, 1200000);
      expect(r.renewsOn, const CalDate(2027, 12, 10));
      expect(r.paidOn, const CalDate(2026, 12, 10));
    });

    test('renewal notice that says ignore if paid stays a renewal', () {
      final r = _d(
        'Your policy no. MOT12345678 is due for renewal on 05/01/2027.\n'
        'Renewal premium: AED 1,500\n'
        'If you have already paid, please ignore this email.',
      )!;
      expect(r.kind, InsuranceMailKind.renewalDue);
    });

    test('claim update with status and masked reference', () {
      final r = _d(
        'Your claim no. CLM12345678 has been settled.\n'
        'AED 3,400 has been credited to your account.\nPolicy no. HLT-1234567',
        subject: 'Claim update',
      )!;
      expect(r.kind, InsuranceMailKind.claimUpdate);
      expect(r.claimStatus, ClaimStatus.paid);
      expect(r.claimAmountMinor, 340000);
      expect(r.premiumMinor, isNull);
      expect(r.claimRefMasked, '•••• 5678');
      expect(r.policyRefMasked, '•••• 4567');
    });

    test('reference is masked to its last four', () {
      final r = _d(
        'Policy Number: P/01/987654/2026 is due for renewal on 01/02/2027.',
      )!;
      expect(r.policyRefMasked, '•••• 2026');
      expect(r.policyRefLast4, '2026');
      expect(r.policyRefMasked, isNot(contains('987654')));
    });

    test('a broker mail names the insurer, not the broker', () {
      final r = _d(
        'Your motor policy is due for renewal.\nInsurer: Tokio Marine\n'
        'Policy number: MOT87654321\nExpiry date: 01/02/2027\nPremium: AED 1,800',
        from: 'InsuranceMarket.ae <renewals@insurancemarket.ae>',
      )!;
      expect(r.insurer, 'Tokio Marine');
    });
  });

  group('kept out', () {
    test('quote with no policy reference', () {
      expect(
        _d(
          'Your quote Q123456 for motor insurance: premium AED 1,450.\n'
          'Valid until 30/12/2026. Buy now.',
          subject: 'Your quote',
        ),
        isNull,
      );
    });

    test('renew now and save, no reference', () {
      expect(
        _d(
          'Is your car insurance expiring? Renew now and save 20%!',
          from: 'Deals <deals@policybazaar.com>',
        ),
        isNull,
      );
    });

    test('cross sell that quotes an existing policy number', () {
      expect(
        _d(
          'As a valued motor policyholder (policy no MOT12345678), protect your home too.\n'
          'Home insurance starting at AED 350 a year. Get a quote today.',
        ),
        isNull,
      );
    });

    test('bank mail about card insurance', () {
      expect(
        _d(
          'Your credit card comes with complimentary travel insurance. '
          'Master policy no. 12345678.',
          from: 'Cards <alerts@emiratesnbd.com>',
        ),
        isNull,
      );
    });

    test('a privacy policy is not an insurance policy', () {
      expect(
        _d(
          'We updated our privacy policy on 01/12/2026. Your order 12345678 ships soon.',
          from: 'Shop <news@shop.example>',
        ),
        isNull,
      );
    });
  });
}
