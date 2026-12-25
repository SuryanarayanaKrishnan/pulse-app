// Miss classes found by the thirteenth fresh held-out batch (#741),
// written here in new wording so the rules are general capabilities, not
// patches tuned to the corpus: covers that renew by themselves (annual
// multi trip travel, pet, two wheeler); premium receipts in any currency
// (offshore USD and EUR plans) beside a statement the mail only refers
// to; certificates and policies issued for a named trip or vehicle; claim
// decision letters (repudiation, "not payable", "not admissible",
// "regret", "unable to"); welcome kits laid out as "label | value" rows;
// sums glued to "Rs."/"INR"/"AED" or after "Recd"/"Received"; a PDF
// receipt's bare Total column named by its amount in words; takaful and
// two wheeler cover words; a bank's debit text message names the insurer
// it paid, never the bank's own group; the insurer's own name never
// decides the kind of cover. Each group also holds overreach guards.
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

const _generalIn = 'Sample General Insurance <service@samplegeneral.co.in>';
const _lifeIn = 'Sample Life Insurance <care@samplelife.co.in>';
const _uae = 'Sample Insurance <care@sampleinsure.ae>';
const _takaful = 'Sample Takaful <care@sampletakaful.ae>';
const _intl = 'Sample International Life <service@sampleintl.ae>';

void main() {
  group('covers that renew by themselves', () {
    test('annual multi trip travel cover renews automatically', () {
      final r = _read(
        _uae,
        'Your yearly travel cover',
        'Hello,\n\nYour annual multi trip travel policy TRV-55102938 will '
            'renew automatically on 14 January 2027.\n\nRenewal premium: '
            'AED 540.00\nTrips: unlimited, 30 days each\n\nWe will charge '
            'your saved card unless you turn off auto renewal.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyKind, PolicyKind.travel);
      expect(_iso(r?.renewsOn), '2027-01-14');
      expect(r?.premiumMinor, 54000);
      expect(r?.currency, 'AED');
      expect(r?.policyRefLast4, '2938');
    });

    test('pet cover renews soon with next year\'s premium', () {
      final r = _read(
        _uae,
        'Max\'s cover renews soon',
        'Hi there,\n\nMax\'s pet insurance renews on 3rd February 2027.\n\n'
            'Policy: PET-DXB-2026-88231907\nNext year\'s premium: AED 912.50\n'
            'Annual treatment limit: AED 15,000.00\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyKind, PolicyKind.other);
      expect(_iso(r?.renewsOn), '2027-02-03');
      expect(r?.premiumMinor, 91250);
      expect(r?.sumInsuredMinor, 1500000);
      expect(r?.policyRefLast4, '1907');
    });

    test('bike insurance text message with a glued rupee sum', () {
      final r = _read(
        'AX-SMPGEN',
        '',
        'Your bike insurance 552019384 for MH-12-AB-3344 expires on '
            '02-Feb-2027. Renew in 3 minutes at Rs.1,845.00: '
            'samplegeneral.co.in/r/X1 -Sample General',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyKind, PolicyKind.motor);
      expect(r?.premiumMinor, 184500);
      expect(r?.currency, 'INR');
      expect(r?.policyRefLast4, '9384');
    });

    test(
      'a yearly travel plan is due to auto renew, premium in words after',
      () {
        final r = _read(
          _uae,
          'Auto renewal',
          'Your yearly travel plan (policy 44120933) auto renews on 01/03/2027.'
              ' AED 499.00 renewal premium will be charged to your card.',
        );
        expect(r?.kind, InsuranceMailKind.renewalDue);
        expect(_iso(r?.renewsOn), '2027-03-01');
        expect(r?.premiumMinor, 49900);
      },
    );

    test('guard: a streaming plan that renews on a date is no insurance', () {
      final r = _read(
        'StreamCo <billing@streamco.example>',
        'Your plan renews soon',
        'Your Premium plan renews on 5 January 2027 for AED 39.00. '
            'Manage your plan in the app.',
      );
      expect(r, isNull);
    });

    test('guard: a gym membership renews automatically', () {
      final r = _read(
        'FitClub <hello@fitclub.example>',
        'Membership renewal',
        'Your membership 4410293 renews automatically on 1 February 2027. '
            'Amount: AED 250.00',
      );
      expect(r, isNull);
    });
  });

  group('premium receipts in any currency', () {
    test('offshore plan: contribution received in dollars', () {
      final r = _read(
        _intl,
        'Contribution received',
        'Dear Customer,\n\nPolicy number: SP7712093\nAmount received: '
            'USD 1,250.00\nValue date: 3 December 2026\n\nYour next '
            'quarterly statement will show how it was allocated.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 125000);
      expect(r?.currency, 'USD');
      expect(_iso(r?.paidOn), '2026-12-03');
      expect(r?.policyRefLast4, '2093');
    });

    test('a euro premium received for a savings plan', () {
      final r = _read(
        _intl,
        'Premium received - plan EU4471298',
        'Regular premium received\n\nPlan number: EU4471298\nPlan type: '
            'Flexible Savings Plan\nPremium received: 410.00 EUR\nDate '
            'received: December 2, 2026\n\nThe statement shows the full '
            'history of your plan.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 41000);
      expect(r?.currency, 'EUR');
      expect(r?.policyKind, PolicyKind.lifeSavings);
      expect(_iso(r?.paidOn), '2026-12-02');
    });

    test('guard: an annual statement itself is no premium receipt', () {
      final r = _read(
        _intl,
        'Your annual statement',
        'Your annual statement for plan SP7712093 is attached.\nPremiums '
            'received this year: USD 5,000.00\nFund value: USD 41,220.00',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });
  });

  group('sums glued to the currency or after Recd/Received', () {
    test('"Rcvd Rs.8250" against a policy in a text message', () {
      final r = _read(
        'VM-SMPLIF',
        '',
        'Rcvd Rs.8250.00 agst Pol 773019284 on 11-12-2026. Next due '
            '11/06/2027. -Sample Life',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 825000);
      expect(r?.currency, 'INR');
      expect(_iso(r?.paidOn), '2026-12-11');
    });

    test('"Received INR12,500.00" glued in a receipt line', () {
      final r = _read(
        _lifeIn,
        'Receipt for policy 4471029930',
        'Received INR12,500.00 towards your policy 4471029930 on '
            '09/12/2026. Thank you.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 1250000);
      expect(r?.currency, 'INR');
    });

    test('"₹2,110.00 renewal premium" named by the word after it', () {
      final r = _read(
        'JD-SMPGEN',
        '',
        'Reminder: ₹2,110.00 renewal premium for your policy 60012345 is '
            'due on 15-01-2027. -Sample General',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 211000);
      expect(_iso(r?.renewsOn), '2027-01-15');
    });

    test('guard: a sum followed by "premium holiday" is no premium', () {
      final r = _read(
        _lifeIn,
        'Premium due',
        'Your premium for policy 4471029930 is due on 15/01/2027.\n'
            'Fund value Rs. 3,40,000.00 premium holiday available.',
      );
      expect(r?.premiumMinor, isNot(34000000));
    });
  });

  group('policies issued for a named trip or vehicle', () {
    test('certificate of insurance for a trip, with the trip dates', () {
      final r = _read(
        _uae,
        'Your travel certificate',
        'Your certificate of insurance for your trip to Japan is attached.'
            '\n\nPolicy: TRV7781230\nTravel dates: 02-Jan-2027 to 15-Jan-2027'
            '\nPremium paid: AED 310.00\n',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyKind, PolicyKind.travel);
      expect(_iso(r?.startOn), '2027-01-02');
      expect(_iso(r?.renewsOn), '2027-01-15');
      expect(r?.premiumMinor, 31000);
    });

    test('travel policy for a country has been issued', () {
      final r = _read(
        _uae,
        'Bon voyage',
        'Your single trip travel policy for Thailand has been issued.\n'
            'Policy no: TH55120988\nCover: 10-Feb-2027 to 20-Feb-2027\n'
            'Premium: AED 145.00',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyKind, PolicyKind.travel);
      expect(r?.policyRefLast4, '0988');
    });

    test('moped insurance for a plate is issued, by text message', () {
      final r = _read(
        'VK-SMPGEN',
        '',
        'Your moped insurance 66120419 for KA-05-MX-7712 is issued. Premium '
            'Rs 1,402.00. Valid till 03-Jan-2028. -Sample General',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyKind, PolicyKind.motor);
      expect(_iso(r?.renewsOn), '2028-01-03');
      expect(r?.premiumMinor, 140200);
    });

    test('guard: an airline\'s trip confirmation is no policy', () {
      final r = _read(
        'SkyAir <bookings@skyair.example>',
        'Your trip to Georgia is confirmed',
        'Your booking for Georgia is confirmed. Booking ref AB12CD. '
            'Fare paid: AED 1,240.00',
      );
      expect(r, isNull);
    });

    test('guard: the policy for renewal is confirmed is not issued', () {
      final r = _read(
        _generalIn,
        'Renewal reminder',
        'Your policy 60012345 is due for renewal on 15/01/2027. Premium '
            'Rs. 4,200.00. Your payment for renewal is confirmed only once '
            'it is received.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyIssued));
    });
  });

  group('claim decision letters', () {
    test('regret: the claim is not admissible', () {
      final r = _read(
        _generalIn,
        'Your claim CLM-882013',
        'Dear Customer,\n\nWe regret that your claim CLM-882013 under policy '
            '4410229981 for Rs. 22,400.00 is not admissible as the stay was '
            'for diagnostics only.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.rejected);
      expect(r?.claimAmountMinor, 2240000);
    });

    test('repudiation letter with the claim in the subject', () {
      final r = _read(
        _uae,
        'Claim MC7720261: repudiation',
        'Sub: Repudiation of claim MC7720261 under policy MTR-55120933\n\n'
            'We have reviewed your claim for AED 4,300.00. The said claim is '
            'not payable as the vehicle was used for hire.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.rejected);
      expect(r?.claimAmountMinor, 430000);
    });

    test(
      'guard: "claims in the grace period are not payable" in a renewal',
      () {
        final r = _read(
          _generalIn,
          'Renewal due',
          'Your health policy 30438815 is due for renewal on 16.01.2027.\n'
              'Renewal Premium: Rs. 9,800.00\nClaims during the grace period '
              'are not payable.',
        );
        expect(r?.kind, InsuranceMailKind.renewalDue);
      },
    );

    test('the claim falls outside the policy: declined by decision field', () {
      final r = _read(
        _uae,
        'Decision on claim HC-55120',
        'Claim number: HC-55120\nPolicy number: MED-4410223\nAmount '
            'claimed: AED 2,750.00\nDecision: Declined\n\nWe are unable to '
            'pay this claim as dental treatment is excluded.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.rejected);
      expect(r?.claimAmountMinor, 275000);
    });

    test('guard: a claim guide that explains repudiation is no claim news', () {
      final r = _read(
        _generalIn,
        'How claims work',
        'Read our guide to the claim process: why a claim may be repudiated '
            'and how to avoid it. Read more on our blog.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.claimUpdate));
    });
  });

  group('welcome kits laid out as label | value rows', () {
    test('unit linked plan issued with pipe rows', () {
      final r = _read(
        _lifeIn,
        'Your policy is issued',
        'Dear Customer,\n\nYour Unit Linked plan Growth Max has been issued.'
            '\n\nPolicy number | 99120453381\nCommencement date | 12-Dec-2026\n'
            'Modal premium | Rs.24,000/-\nSum assured | Rs. 2,40,000.00\n',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyKind, PolicyKind.lifeSavings);
      expect(r?.policyRefLast4, '3381');
      expect(r?.premiumMinor, 2400000);
      expect(r?.sumInsuredMinor, 24000000);
      expect(_iso(r?.startOn), '2026-12-12');
    });

    test('guard: a two column price list is no policy', () {
      final r = _read(
        _generalIn,
        'Plans for you',
        'Explore our plans\n\nPlan | Premium\nGold | Rs 9,000\n'
            'Silver | Rs 5,000\n\nBuy now online.',
      );
      expect(r, isNull);
    });
  });

  group('a receipt\'s bare Total column', () {
    test('rupees in words name the currency of the Total', () {
      final r = _read(
        _lifeIn,
        'Premium receipt 55120933',
        'Your premium receipt is copied below.\n\nRENEWAL PREMIUM RECEIPT\n'
            'Policy No : 55120933\n\nReceipt Date    Basic Premium   Tax       '
            'Total Amount\n05/12/2026      10,000.00       1,800.00  '
            '11,800.00\n\n(Rupees Eleven Thousand Eight Hundred only)\n',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 1180000);
      expect(r?.currency, 'INR');
    });

    test('dirhams in words', () {
      final r = _read(
        _uae,
        'Payment receipt',
        'PAYMENT RECEIPT\nPolicy No : MTR4410223\n\nDate        Premium   '
            'VAT     Total\n01/12/2026  2,000.00  100.00  2,100.00\n\n'
            'Amount in words: Dirhams two thousand one hundred only\n',
      );
      expect(r?.premiumMinor, 210000);
      expect(r?.currency, 'AED');
    });
  });

  group('takaful and two wheeler cover words', () {
    test('motor takaful is motor, property takaful is home', () {
      final m = _read(
        _takaful,
        'Contribution receipt',
        'Certificate No.: TKF11-55120933\nPlan: Motor Takaful\nContribution '
            'received: AED 1,900.00\nDate of receipt: 03-Dec-2026',
      );
      expect(m?.policyKind, PolicyKind.motor);
      final h = _read(
        _takaful,
        'Contribution receipt',
        'Certificate No.: TKF11-55120944\nPlan: Property Takaful\n'
            'Contribution received: AED 900.00\nDate of receipt: 03-Dec-2026',
      );
      expect(h?.policyKind, PolicyKind.home);
    });

    test('a motorcycle policy renewal is motor', () {
      final r = _read(
        _generalIn,
        'Renewal reminder',
        'Your motorcycle policy 55120977 expires on 12/01/2027. Renewal '
            'premium Rs. 1,250.00',
      );
      expect(r?.policyKind, PolicyKind.motor);
    });

    test('guard: "takaful" alone stays unsure', () {
      final r = _read(
        _takaful,
        'Contribution receipt',
        'Certificate No.: TKF11-55120955\nPlan: Takaful Plus\nContribution '
            'received: AED 700.00\nDate of receipt: 03-Dec-2026',
      );
      expect(r?.policyKind, isNot(PolicyKind.home));
      expect(r?.policyKind, isNot(PolicyKind.motor));
    });
  });

  group('a bank\'s debit text message names the insurer it paid', () {
    test('a bank pays a health insurer', () {
      final r = _read(
        'AD-HDFCBK',
        '',
        'Rs 8,450.00 debited from A/c XX1234 on 03/12/2026 towards premium '
            'for CARE HEALTH INSURANCE policy 88120394. Avl bal Rs '
            '41,200.00. -HDFC Bank',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'Care Health');
      expect(r?.premiumMinor, 845000);
    });

    test('a bank whose header looks like its group\'s insurer', () {
      final r = _read(
        'VK-ICICI',
        '',
        'Dear Customer, INR 3,210.00 has been debited from your account '
            'XX7781 on 01/12/2026 towards premium payment to TATA AIA LIFE '
            'for policy 55120933. -ICICI Bank',
      );
      expect(r?.insurer, 'Tata AIA');
    });

    test('guard: the insurer\'s own text keeps its insurer', () {
      final r = _read(
        'VK-ICICIP',
        '',
        'Premium of Rs 3,000.00 for policy 12345678 has been debited from '
            'your A/c XX12 via NACH on 01/12/2026. -ICICI Pru Life',
      );
      expect(r?.insurer, 'ICICI Prudential Life');
    });

    test('guard: a bank debit to a shop is no insurance', () {
      final r = _read(
        'AD-HDFCBK',
        '',
        'Rs 2,450.00 debited from A/c XX1234 on 03/12/2026 at STAR BAZAAR. '
            'Avl bal Rs 41,200.00. -HDFC Bank',
      );
      expect(r, isNull);
    });
  });

  group('the insurer\'s own name never decides the kind', () {
    test('a health insurer registers a home insurance claim', () {
      final r = _read(
        'Sample Health Insurance <claims@samplehealth.in>',
        'Claim registered: 7712093A',
        'We have registered your home insurance claim.\n\nClaim reference: '
            '7712093A\nPolicy: 55120933\nClaimed amount: Rs. 18,000.00\n\n'
            'Sample Health Insurance',
      );
      expect(r?.policyKind, PolicyKind.home);
    });
  });
}
