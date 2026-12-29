// Miss classes found by the sixteenth fresh held-out batch (#752),
// written here in new wording so the rules are general capabilities, not
// patches tuned to the corpus: Islamic and other bank deposits (Murabaha,
// Wakala, Mudaraba, profit rates) that are never insurance unless the mail
// names takaful, a policy or a cover; a distributing bank's notice that
// names the insurer and the facts inside sentences; personal accident and
// critical illness cover from a mainly life insurer keeping its own kind;
// dollar signs with country letters and ringgit; a PDF's side by side
// label and value columns; an issued policy's mail with a "Renew now"
// button or a cross sell; an app digest's status run without a colon.
// Each group also holds overreach guards.
// Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/insurance_mail.dart';
import 'package:pulse/data/insurance_models.dart';

InsuranceMailResult? _read(
  String from,
  String subject,
  String body, {
  DateTime? at,
}) => detectInsuranceMail(
  from: from,
  subject: subject,
  body: body,
  receivedAt: at ?? DateTime.utc(2026, 12, 20, 8),
);

String? _iso(dynamic d) => d == null
    ? null
    : '${d.year}-${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';

void main() {
  group('Islamic and other bank deposits are never insurance', () {
    test('Wakala deposit booked, by mail', () {
      final r = _read(
        'Sample Islamic Bank <alerts@sampleislamic.ae>',
        'Your Wakala deposit is booked',
        'Dear Customer,\n\nYour Wakala Deposit has been booked successfully.\n'
            'Deposit No: 7712334455\nAmount: AED 150,000.00\n'
            'Expected Profit Rate: 4.25% p.a.\nMaturity Date: 15/06/2027\n\n'
            'Thank you for banking with us.',
      );
      expect(r, isNull);
    });

    test('Mudaraba investment deposit renewed, by text', () {
      final r = _read(
        'SIBANK',
        '',
        'Your Mudaraba investment deposit 1234567890 of AED 80,000.00 is '
            'renewed till 20-Jun-2027. Anticipated profit 3.90%. '
            'Ref 99887766.',
      );
      expect(r, isNull);
    });

    test('Murabaha term deposit matured, proceeds credited', () {
      final r = _read(
        'Sample Bank <noreply@samplebank.ae>',
        'Deposit maturity advice',
        'Your Murabaha Term Deposit Contract No. 4455667788 for AED '
            '50,000.00 has matured. Profit of AED 1,875.00 and principal '
            'have been credited to your account 0123XXXX4567.',
      );
      expect(r, isNull);
    });

    test(
      'conventional fixed deposit renewal notice with a contract number',
      () {
        final r = _read(
          'Sample Bank <alerts@samplebank.com>',
          'Your fixed deposit is due for renewal',
          'Your Fixed Deposit No. 556677889900 of Rs. 2,00,000 is due for '
              'renewal on 10 January 2027. Interest rate offered: 7.10% p.a.',
        );
        expect(r, isNull);
      },
    );

    test('Murabaha deposit renewed, in Arabic', () {
      final r = _read(
        'SAMPLEIB',
        '',
        'تم تجديد وديعة المرابحة رقم 5544332211 بمبلغ 100,000 درهم بربح '
            'متوقع 4.1%',
      );
      expect(r, isNull);
    });

    test('Wakala deposit text with a takaful advert after it', () {
      final r = _read(
        'SAMPLEIB',
        '',
        'Your Wakala Deposit 7788990011 for AED 120,000.00 has been renewed '
            'for 12 months at an expected profit rate of 4.0%. Protect your '
            'family with our Takaful plans - call 600 000000.',
      );
      expect(r, isNull);
    });

    test('guard: a takaful plan on the Wakala model is still read', () {
      final r = _read(
        'Takaful Emarat <service@takafulemarat.ae>',
        'Renewal reminder',
        'Dear Member,\n\nYour Family Takaful savings plan (Wakala model) '
            'Certificate No. FT/2026/88221 is due for renewal on 10 Jan 2027.\n'
            'Contribution due: AED 2,400.00',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.insurer, 'Takaful Emarat');
      expect(r?.premiumMinor, 240000);
      expect(_iso(r?.renewsOn), '2027-01-10');
    });

    test('guard: a premium paid from a deposit account is still read', () {
      final r = _read(
        'HDFC Life <service@hdfclife.com>',
        'Premium received',
        'We have received your premium of Rs. 12,000.00 for policy '
            '22334455 on 02-Dec-2026, paid by debit to your term deposit '
            'linked account.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 1200000);
      expect(r?.policyRefLast4, '4455');
    });
  });

  group('a distributing bank names the insurer inside sentences', () {
    test('overdue notice: insurer, premium and dates in prose', () {
      final r = _read(
        'Sample Bank <alerts@icicibank.com>',
        'Policy status update - Policy No 0045512398',
        'Dear Customer,\n\nWe wish to inform you that the premium for your '
            'life insurance policy is overdue. The insurer for this policy is '
            'Tata AIA. The premium of Rs. 25,000.00 was due on 05 December '
            '2026. The grace period ends on 04 January 2027.\n\n'
            'Policy No - 0045512398\n\nRegards, Sample Bank',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.insurer, 'Tata AIA');
      expect(r?.premiumMinor, 2500000);
      expect(r?.policyRefLast4, '2398');
    });

    test('lapse notice that says who issued the policy', () {
      final r = _read(
        'Sample Bank <service@axisbank.com>',
        'Policy # 8800112233 has lapsed',
        'Dear Customer, the premium was not paid within the grace period '
            'and your policy has lapsed. This policy was issued by HDFC Life. '
            'Policy # 8800112233.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.insurer, 'HDFC Life');
      expect(r?.endReason, PolicyEndReason.lapsed);
    });

    test('accident cover reminder: the due date in a sentence', () {
      final r = _read(
        'Sample Bank <alerts@hdfcbank.net>',
        'Policy renewal reminder',
        'Dear Customer, the premium of Rs. 8,450.00 for your Personal '
            'Accident Cover, policy number 4433221100, is due on '
            '05-Jan-2027. The insurance partner for this policy is HDFC '
            'ERGO. Pay before the due date to stay covered.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.insurer, 'HDFC ERGO');
      expect(_iso(r?.renewsOn), '2027-01-05');
      expect(r?.premiumMinor, 845000);
    });

    test('text message: the insurer between the policy and "has lapsed"', () {
      final r = _read(
        'AXISBK',
        '',
        'Dear Customer, your life insurance policy 7788112233 with ICICI '
            'Prudential Life has lapsed as the premium was not paid within '
            'the grace period. -Sample Bank',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
      expect(r?.policyRefLast4, '2233');
    });

    test('guard: "will lapse" in a reminder stays renewal due', () {
      final r = _read(
        'AXISBK',
        '',
        'Dear Customer, your life insurance policy 7788112233 with ICICI '
            'Prudential Life will lapse if the premium of Rs. 9,000.00 due '
            'on 05-Jan-2027 is not paid. -Sample Bank',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });

    test('guard: the bank\'s offer naming an insurer, with no policy', () {
      final r = _read(
        'Sample Bank <offers@axisbank.com>',
        'Protect your family today',
        'Buy a term plan in minutes. The insurance company is Axis Max '
            'Life. Premiums from Rs. 490 a month. Apply now.',
      );
      expect(r, isNull);
    });
  });

  group('accident and illness cover from a mainly life insurer', () {
    test('critical illness plan renewal keeps its own kind', () {
      final r = _read(
        'MetLife <service@metlife.ae>',
        'Renewal due for your plan',
        'Policy No: CI-77881234\nPlan: Critical Illness Cover\n'
            'Renewal Date: 12/01/2027\nPremium: AED 1,450.00',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyKind, PolicyKind.other);
    });

    test('personal accident receipt in one line keeps its own kind', () {
      final r = _read(
        'HDFC Life <noreply@hdfclife.com>',
        '',
        'Thank you! We received Rs. 1,250.00 for your Group Personal '
            'Accident Cover, policy 66554433, on 03-Dec-2026.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.policyKind, PolicyKind.other);
    });

    test('guard: a term plan with an accidental death rider stays term', () {
      final r = _read(
        'HDFC Life <noreply@hdfclife.com>',
        'Premium due reminder',
        'Policy No: 11223344\nPlan: Click 2 Protect Term Plan\n'
            'Riders: Accidental Death Benefit, Critical Illness rider\n'
            'Premium due: Rs. 18,500.00 on 15-Jan-2027',
      );
      expect(r?.policyKind, PolicyKind.lifeTerm);
    });

    test('guard: a travel policy listing accident cover stays travel', () {
      final r = _read(
        'Tata AIG <noreply@tataaig.com>',
        'Your travel policy is issued',
        'Your travel insurance policy 4455667788 has been issued.\n'
            'Trip: Dubai to Singapore\nStart date: 10-Jan-2027\n'
            'Personal accident cover: USD 25,000\nPremium: Rs. 1,850.00',
      );
      expect(r?.policyKind, PolicyKind.travel);
    });

    test('guard: a health insurer\'s accident plan stays under health', () {
      final r = _read(
        'Star Health <noreply@starhealth.in>',
        'Premium receipt',
        'Policy No: P0099887766\nPlan Name: Accident Care Individual '
            'Personal Accident Policy\nAmount Paid: INR 2,100.00\n'
            'Date of Payment: 01 Dec 2026',
      );
      expect(r?.policyKind, PolicyKind.health);
    });
  });

  group('dollar signs with country letters and ringgit', () {
    for (final (mark, iso, minor) in [
      (r'S$4,206.80', 'SGD', 420680),
      (r'A$ 1,234.50', 'AUD', 123450),
      (r'C$980.00', 'CAD', 98000),
      (r'HK$12,000.00', 'HKD', 1200000),
      (r'NZ$ 640.00', 'NZD', 64000),
      ('RM 2,450.00', 'MYR', 245000),
      (r'US$ 1,100.00', 'USD', 110000),
      (r'$1,559.00', 'USD', 155900),
    ]) {
      test('travel claim paid in $mark', () {
        final r = _read(
          'Tata AIG <claims@tataaig.com>',
          'Claim TR55443322 settled',
          'Your travel claim TR55443322 under policy 9988776655 has been '
              'settled.\nAmount paid: $mark\nPaid on: 12/12/2026 by bank '
              'transfer.',
        );
        expect(r?.kind, InsuranceMailKind.claimUpdate);
        expect(r?.currency, iso, reason: mark);
        expect(r?.claimAmountMinor, minor, reason: mark);
      });
    }

    test('guard: dirhams and rupees keep their own codes', () {
      final r = _read(
        'Sukoon <noreply@sukoon.com>',
        'Premium received',
        'Policy No: MOT/22/556677\nPremium received: Dhs. 2,310.00\n'
            'Paid on: 01/12/2026',
      );
      expect(r?.currency, 'AED');
      expect(r?.premiumMinor, 231000);
    });
  });

  group('side by side label and value columns in a PDF', () {
    test('premium and due date in the right hand column', () {
      final r = _read(
        'Sample Broker <noreply@joinditto.in>',
        'Premium due notice',
        'Insurer: HDFC Life\n'
            'Policy Number   HL99887766            Premium Due   Rs.12,345.00\n'
            'Plan            Sanchay Savings Plan  Due Date      15-Jan-2027\n'
            'Payment Mode    Yearly                Last Premium  Rs.11,900.00\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 1234500);
      expect(r?.currency, 'INR');
      expect(_iso(r?.renewsOn), '2027-01-15');
      expect(r?.policyRefLast4, '7766');
    });

    test('three pairs on a line', () {
      final r = _read(
        'Sukoon <noreply@sukoon.com>',
        'Renewal notice',
        'Your home policy is due for renewal.\n'
            'Policy No   HME/26/445566     Expiry   09/01/2027     Premium   AED 1,120.00\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 112000);
      expect(_iso(r?.renewsOn), '2027-01-09');
    });

    test('guard: a headed table with its value row is read by column', () {
      final r = _read(
        'Sukoon <noreply@sukoon.com>',
        'Renewal notice',
        'Your motor policy MOT/26/778899 is due for renewal on 20/01/2027.\n\n'
            'Plan            Sum Insured      Premium        Tenure\n'
            'Comprehensive   AED 60,000.00    AED 2,150.00   1 year\n',
      );
      expect(r?.premiumMinor, 215000);
    });
  });

  group('issued policy mails with a renew button or a cross sell', () {
    test('issuance confirmed, "Renew now" button below', () {
      final r = _read(
        'noreply@policybazaar.com',
        'Your policy documents',
        'We are happy to confirm the issuance of your Family Health '
            'Optima policy.\nPolicy Number: 12000099887766\n'
            'Start Date: 01-Dec-2026\nEnd Date: 30-Nov-2027\n'
            'Premium: ₹18,250.00\nInsurer: Star Health\n\nRenew now\n',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });

    test('policy documents with only a renew link', () {
      final r = _read(
        'Sukoon <noreply@sukoon.com>',
        'Your policy documents',
        'Please find your policy documents attached.\n'
            'Policy No: TRV/26/112233\nStart date: 05/12/2026\n'
            'Premium: AED 145.00\n\nRenew online\n',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });

    test('active cover with a cross sell for another renewal', () {
      final r = _read(
        'Sukoon <noreply@sukoon.com>',
        'Your travel cover is active',
        'Your travel insurance policy TRV/26/334455 is now active.\n'
            'Start date: 18/12/2026\nPremium: AED 210.00\n\n'
            'Renew your car insurance with us and save 15%.',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });

    test('welcome mail: product name before the number, cross sell after', () {
      final r = _read(
        'Tata AIA <noreply@tataaia.com>',
        'Welcome to Tata AIA',
        'Dear Priya,\n\nWelcome! Your policy Sampoorna Raksha Supreme, '
            'number U998877665, has been issued.\nPolicy start date: '
            '15/12/2026\nAnnual premium: Rs. 22,400.00\n\nWhy not renew '
            'your health cover with us too? Renew your health policy today.',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyRefLast4, '7665');
      expect(r?.policyKind, PolicyKind.lifeTerm);
    });

    test('guard: an expiry notice with a renew button stays renewal due', () {
      final r = _read(
        'Sukoon <noreply@sukoon.com>',
        'Your policy is expiring',
        'Your home policy HME/26/990011 expires on 10/01/2027.\n'
            'Premium: AED 980.00\n\nRenew now\n\nView policy documents',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });
  });

  group('app digest status run without a colon', () {
    for (final (status, want) in [
      ('Documents awaited', ClaimStatus.infoRequested),
      ('Pending documents', ClaimStatus.infoRequested),
      ('Additional information requested', ClaimStatus.infoRequested),
      ('Query raised', ClaimStatus.infoRequested),
      ('Approved', ClaimStatus.approved),
      ('Settled', ClaimStatus.paid),
    ]) {
      test('status "$status"', () {
        final r = _read(
          'Notifications <digest@sampleapp.ae>',
          'Activity on your account',
          'Your notifications\n\n• Your step count was updated.\n'
              '• Claim update: Claim No. CLM44556677; Policy No. '
              'HLT/26/445566; Amount Claimed AED 2,300.00; Status $status\n\n'
              'Open the app to see more.\nDaman',
        );
        expect(r?.kind, InsuranceMailKind.claimUpdate);
        expect(r?.claimStatus, want, reason: status);
      });
    }

    test('digest line: figure then "claimed", "Status: Pending"', () {
      final r = _read(
        'Notifications <digest@sampleapp.ae>',
        'Your updates',
        '• Claim CLM99887766 (Policy HLT/26/778899): AED 1,250.00 claimed. '
            'Status: Pending\n\nDaman',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimAmountMinor, 125000);
      expect(r?.claimStatus, ClaimStatus.submitted);
    });

    test('digest line with bars: "Status Awaiting documents"', () {
      final r = _read(
        'Notifications <digest@sampleapp.ae>',
        'Your updates',
        '• Claim CLM99887766 | Policy HLT/26/778899 | Claimed AED 1,250.00 '
            '| Status Awaiting documents\n\nDaman',
      );
      expect(r?.claimStatus, ClaimStatus.infoRequested);
    });

    test('guard: a policy status line is no claim', () {
      final r = _read(
        'Notifications <digest@sampleapp.ae>',
        'Your updates',
        '• Policy HLT/26/778899 | Premium AED 1,250.00 paid on 01/12/2026 '
            '| Status Active\n\nDaman',
      );
      expect(r?.kind, isNot(InsuranceMailKind.claimUpdate));
    });

    test('guard: "Under review" stays submitted', () {
      final r = _read(
        'Notifications <digest@sampleapp.ae>',
        'Activity on your account',
        '• Claim update: Claim No. CLM11223344; Policy No. HLT/26/112233; '
            'Amount Claimed AED 900.00; Status Under review\nDaman',
      );
      expect(r?.claimStatus, ClaimStatus.submitted);
    });
  });
}
