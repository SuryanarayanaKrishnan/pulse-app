// Miss classes found by the fourth fresh held-out batch (#642), written here
// in new wording so the rules are general capabilities, not patches tuned
// to the corpus: plain text and HTML column tables, compact and spelled
// dates, more ways to write money, amounts in prose, lapse status without
// a way back and cancellations with a refund. Each group also holds
// overreach guards: mails that look close but must not change kind or
// must stay unread. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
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

const _uae = 'Sample Insurance <care@sampleinsure.ae>';
const _india = 'Sample Life <service@samplelife.co.in>';

void main() {
  group('plain text column tables', () {
    test('header row, rule, one value row with wide gaps', () {
      final r = _read(
        _india,
        'Renewal premium reminder',
        'Dear Policyholder,\n\nYour renewal premium is coming up.\n\n'
            'Policy number    Cover            Due by            Amount payable\n'
            '================================================================\n'
            '55018834         Family Health    9 April 2027      ₹ 18,250.00\n\n'
            'Thank you.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyRefLast4, '8834');
      expect(r?.renewsOn, const CalDate(2027, 4, 9));
      expect(r?.premiumMinor, 1825000);
      expect(r?.currency, 'INR');
    });

    test('tab separated header and values', () {
      final r = _read(
        _uae,
        'Your contribution is due',
        'Dear Member,\n\nYour contribution falls due soon.\n\n'
            'Certificate no\tScheme\tDue on\tContribution\n'
            'TK7781203\tFamily Takaful\t02/03/2027\tAED 1,980.00\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyRefLast4, '1203');
      expect(r?.renewsOn, const CalDate(2027, 3, 2));
      expect(r?.premiumMinor, 198000);
      expect(r?.currency, 'AED');
    });

    test('a missing cell keeps the other columns in place', () {
      final r = _read(
        _uae,
        'Premium due notice',
        'Dear Customer,\n\nA premium is due on your policy.\n\n'
            'Policy no      Plan                  Due date        Premium due\n'
            'MD-4471902                           18-Mar-2027     AED 3,310.50\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyRefLast4, '1902');
      expect(r?.renewsOn, const CalDate(2027, 3, 18));
      expect(r?.premiumMinor, 331050);
    });

    test('a receipt table with a next due column', () {
      final r = _read(
        _india,
        'Payment acknowledgement',
        'Dear Customer,\n\nWe have received your premium payment.\n\n'
            'Receipt         Policy        Paid on        Amount paid     Next due\n'
            'RC00918273      30551877      11-Dec-2026    Rs 9,870.00     11-Jun-2027\n',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 12, 11));
      expect(r?.premiumMinor, 987000);
      expect(r?.renewsOn, const CalDate(2027, 6, 11));
      expect(r?.policyRefLast4, '1877');
    });

    test('lone label and value split by a wide gap', () {
      final r = _read(
        _uae,
        'Renewal notice',
        'Dear Customer,\n\nYour motor policy is due for renewal.\n\n'
            'Policy number        VX-2201457\n'
            'Renewal premium      Dhs 2,345.00\n'
            'Expiry date          15 March 2027\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyRefLast4, '1457');
      expect(r?.renewsOn, const CalDate(2027, 3, 15));
      expect(r?.premiumMinor, 234500);
      expect(r?.policyKind, PolicyKind.motor);
    });

    test('a claim table with an amount column', () {
      final r = _read(
        _uae,
        'Claim needs papers',
        'Dear Member,\n\nPlease send the papers below so we can go on with '
            'your claim.\n\n'
            'Claim ref        Member          Claimed amount     Papers needed\n'
            'CL-2026-88120    Test Person     AED 4,120.00       Lab report\n',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.infoRequested);
      expect(r?.claimAmountMinor, 412000);
      expect(r?.currency, 'AED');
    });

    test('label and value pairs side by side', () {
      final r = _read(
        _uae,
        'Renewal notice',
        'Dear Customer,\n\nYour policy is due for renewal.\n\n'
            'Policy no: HL-7720193      Expiry: 21/03/2027\n'
            'Plan: Health Plus          Renewal premium: AED 2,980.00\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyRefLast4, '0193');
      expect(r?.renewsOn, const CalDate(2027, 3, 21));
      expect(r?.premiumMinor, 298000);
      expect(r?.policyKind, PolicyKind.health);
    });

    test('dot leaders between a label and its value', () {
      final r = _read(
        _india,
        'Premium due',
        'Dear Customer,\n\nPolicy number ........ 61209934\n'
            'Premium due date ..... 12/04/2027\n'
            'Premium amount ....... Rs 7,300.00\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 4, 12));
      expect(r?.premiumMinor, 730000);
    });

    test('guard: prose with double spaces is not a table', () {
      final r = _read(
        _uae,
        'Your renewal',
        'Dear Customer,  thank you for staying with us.  Your policy '
            'P-77120934 is due for renewal on 05/03/2027.  Premium AED 812.00.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 3, 5));
      expect(r?.premiumMinor, 81200);
    });

    test('guard: a table of plans in a promotion stays unread', () {
      final r = _read(
        _uae,
        'Plans for every family',
        'Dear Customer,\n\nExplore our plans and get a quote today.\n\n'
            'Plan name        Sum insured        Premium starting at\n'
            'Silver Care      AED 150,000        AED 900\n'
            'Gold Care        AED 500,000        AED 2,100\n\n'
            'Buy now online. Limited time offer.',
      );
      expect(r, isNull);
    });

    test('guard: a hospital bill table is not insurance mail', () {
      final r = _read(
        'Test Clinic <billing@testclinic.ae>',
        'Your invoice',
        'Dear Patient,\n\nYour invoice for today.\n\n'
            'Service           Date           Amount\n'
            'Consultation      12/12/2026     AED 350.00\n'
            'Blood test        12/12/2026     AED 120.00\n',
      );
      expect(r, isNull);
    });

    test('guard: a fixed deposit table is not insurance mail', () {
      final r = _read(
        'Sample Bank <alerts@samplebank-test.com>',
        'Your deposit is booked',
        'Dear Customer,\n\nYour fixed deposit is booked.\n\n'
            'Deposit no       Amount            Rate     Maturity date\n'
            '00451928         AED 50,000.00     4.25%    10/12/2027\n',
      );
      expect(r, isNull);
    });
  });

  group('HTML header row tables', () {
    test('a header cell with a number in it is still a header', () {
      final r = _read(
        _india,
        'Renew in 2 minutes',
        '<html><body><p>Your policy is due for renewal.</p><table>'
            '<tr><th>Policy no.</th><th>Sum assured</th><th>Premium payable</th>'
            '<th>Due date</th><th>Pay in 3 steps</th></tr>'
            '<tr><td>40017725</td><td>Rs. 25 lakhs</td><td>Rs. 4,410.00</td>'
            '<td>12 May 2027</td><td>Open the app and pay</td></tr>'
            '</table></body></html>',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 441000);
      expect(r?.sumInsuredMinor, 250000000);
      expect(r?.renewsOn, const CalDate(2027, 5, 12));
    });
  });

  group('dates in many shapes', () {
    InsuranceMailResult? due(String date) => _read(
      _uae,
      'Premium due',
      'Dear Customer,\n\nPolicy no: PL-90021783\nPremium due date: $date\n'
          'Premium: AED 1,000.00\n',
    );

    test('compact day, month and year', () {
      expect(due('07MAR2027')?.renewsOn, const CalDate(2027, 3, 7));
      expect(due('7mar2027')?.renewsOn, const CalDate(2027, 3, 7));
    });

    test('dashed, dotted and slashed month names', () {
      expect(due('07-MAR-2027')?.renewsOn, const CalDate(2027, 3, 7));
      expect(due('07.Mar.2027')?.renewsOn, const CalDate(2027, 3, 7));
      expect(due('07/Mar/2027')?.renewsOn, const CalDate(2027, 3, 7));
    });

    test('weekday prefixes and ordinal days', () {
      expect(
        due('Sunday, 7th March 2027')?.renewsOn,
        const CalDate(2027, 3, 7),
      );
      expect(due('Sun 7 Mar 2027')?.renewsOn, const CalDate(2027, 3, 7));
      expect(
        due('the 7th of March, 2027')?.renewsOn,
        const CalDate(2027, 3, 7),
      );
    });

    test('month first, any case, and ISO with slashes', () {
      expect(due('MARCH 7, 2027')?.renewsOn, const CalDate(2027, 3, 7));
      expect(due('2027/03/07')?.renewsOn, const CalDate(2027, 3, 7));
      expect(due('2027-03-07')?.renewsOn, const CalDate(2027, 3, 7));
    });

    test('guard: a reference with a month inside is not a date', () {
      final r = due('07/03/2027');
      expect(r?.policyRefLast4, '1783');
      final g = _read(
        _uae,
        'Premium due',
        'Dear Customer,\n\nPolicy no: AB12MAR20279\nPremium due date: '
            '01/04/2027\nPremium: AED 1,000.00\n',
      );
      expect(g?.renewsOn, const CalDate(2027, 4, 1));
    });
  });

  group('money written many ways', () {
    InsuranceMailResult? due(String amount) => _read(
      _uae,
      'Premium due',
      'Dear Customer,\n\nPolicy no: PL-90021783\nDue date: 01/04/2027\n'
          'Premium $amount\n',
    );

    test('dirham spelled out', () {
      expect(due(': UAE Dirhams 1,250.00')?.premiumMinor, 125000);
      expect(due(': Dirham 1,250')?.currency, 'AED');
    });

    test('separators "=", ":-" and " - "', () {
      expect(due('= AED 1,250.00')?.premiumMinor, 125000);
      expect(due(':- AED 1,250.00')?.premiumMinor, 125000);
      expect(due('- AED1,250/-')?.premiumMinor, 125000);
    });

    test('US dollars', () {
      final r = due(': USD 1,250.00');
      expect(r?.premiumMinor, 125000);
      expect(r?.currency, 'USD');
      expect(due(': US\$ 980.00')?.currency, 'USD');
    });

    test('Indian grouping and lakh or crore words', () {
      final r = _read(
        _india,
        'Premium due',
        'Dear Customer,\n\nPolicy no: 66120934\nDue date: 01/04/2027\n'
            'Premium = Rs.1,25,000/-\nSum assured = ₹1.5 crore\n',
      );
      expect(r?.premiumMinor, 12500000);
      expect(r?.sumInsuredMinor, 1500000000);
      expect(r?.currency, 'INR');
    });
  });

  group('amounts in prose', () {
    test('cover and please pay in one sentence', () {
      final r = _read(
        _india,
        'Keep your cover going',
        'Dear Customer,\n\nYour Health Shield policy 30044129 ends on '
            '14 Feb 2027. To keep your cover of ₹10 Lakh, please pay '
            'Rs 8,815.00 before then.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 881500);
      expect(r?.sumInsuredMinor, 100000000);
      expect(r?.renewsOn, const CalDate(2027, 2, 14));
    });

    test('insured for an amount, pay a premium', () {
      final r = _read(
        _uae,
        'Renew your home cover',
        'Dear Customer,\n\nYour home policy HM-5520187, insured for '
            'AED 400,000, expires on 02.03.2027. Kindly pay Dhs 640 to renew.',
      );
      expect(r?.premiumMinor, 64000);
      expect(r?.sumInsuredMinor, 40000000);
    });

    test('a debit of an amount that is scheduled', () {
      final r = _read(
        _india,
        'Upcoming premium debit',
        'Dear Customer,\n\nThe debit of Rs 6,120.00 for policy 22918734 is '
            'scheduled on 09-01-2027 from your bank account.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 612000);
      expect(r?.renewsOn, const CalDate(2027, 1, 9));
    });

    test('an amount that will be debited', () {
      final r = _read(
        _uae,
        'Advance notice',
        'Dear Customer,\n\nAn amount of AED 1,440.00 will be debited on '
            '03/02/2027 towards policy CI-7781290.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 144000);
      expect(r?.renewsOn, const CalDate(2027, 2, 3));
    });

    test('lakh written as L', () {
      final r = _read(
        _india,
        'Renewal due',
        'Dear Customer,\n\nYour policy 44120987 is due for renewal on '
            '01/05/2027.\nSum insured: ₹50L\nPremium: ₹ 6,210.00\n',
      );
      expect(r?.sumInsuredMinor, 500000000);
      expect(r?.premiumMinor, 621000);
    });

    test('debit scheduled for a day', () {
      final r = _read(
        _uae,
        'Premium collection',
        'Dear Customer,\n\nPolicy no: MT-6620981\nDebit scheduled for '
            '14/02/2027.\nAmount: AED 1,105.00\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 2, 14));
      expect(r?.premiumMinor, 110500);
    });

    test('guard: a promotion naming a cover amount stays unread', () {
      final r = _read(
        _india,
        'Cover of ₹1 crore for your family',
        'Dear Customer,\n\nGet a cover of ₹1 crore starting at Rs 490 a '
            'month. Buy now and get 10% off. Get a free quote today.',
      );
      expect(r, isNull);
    });
  });

  group('auto debit advance notices', () {
    test('plain list with a debit date and an amount to be collected', () {
      final r = _read(
        _uae,
        'Advance information about your premium debit',
        'Dear Customer,\n\nAdvance information about your premium debit.\n'
            'Policy number = AX-30019874\n'
            'Date of debit = 21/02/2027\n'
            'Amount to be collected = AED 905.00\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 2, 21));
      expect(r?.premiumMinor, 90500);
    });

    test('guard: an auto debit set up confirmation is not a premium due', () {
      final r = _read(
        _uae,
        'Auto debit registered',
        'Dear Customer,\n\nYour auto debit mandate for policy 77120034 has '
            'been registered successfully.\nAmount to be debited each year: '
            'as per your premium.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.renewalDue));
    });
  });

  group('lapse status without a way back ends the policy', () {
    test('status row says lapsed', () {
      final r = _read(
        _india,
        'About your policy',
        'Dear Customer,\n\nPolicy no - 55120874\nUnpaid premium from - '
            '10/10/2026\nCurrent status - LAPSED\n\nPlease write to us for '
            'help.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
      expect(r?.policyRefLast4, '0874');
    });

    test('policy in lapsed status, said in prose', () {
      final r = _read(
        _uae,
        'Your policy status',
        'Dear Customer,\n\nYour policy LF-5520917 is now in lapsed status '
            'as the premium due on 01/10/2026 was not paid.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
    });

    test('guard: a lapse with a revival offer stays a premium due', () {
      final r = _read(
        _india,
        'Revive your policy',
        'Dear Customer,\n\nPolicy no - 55120874\nStatus - Lapsed\n'
            'You can revive it by paying Rs 12,400.00 before 31/03/2027.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });

    test('guard: a claim status row is not the policy', () {
      final r = _read(
        _uae,
        'Claim update',
        'Dear Member,\n\nClaim no: CL-77120934\nPolicy no: PX-5512098\n'
            'Claim status: Cancelled at your request\n',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });
  });

  group('cancellations with a refund', () {
    test('HTML table with a cancellation date and refund', () {
      final r = _read(
        _uae,
        'We have cancelled your policy',
        '<html><body><p>Your cancellation request has been completed.</p>'
            '<table><tr><td>Policy no</td><td>TR-6620193</td></tr>'
            '<tr><td>Cancellation date</td><td>04/01/2027</td></tr>'
            '<tr><td>Refund</td><td>AED 312.00</td></tr></table>'
            '</body></html>',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.cancelled);
      expect(r?.policyRefLast4, '0193');
    });

    test('plain list, cancellation effective row', () {
      final r = _read(
        _india,
        'Free look cancellation',
        'Dear Customer,\n\nPolicy number :- 81209934\nCancellation effective '
            ':- 03-Jan-2027\nAmount refunded :- Rs 22,410.00\n',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.cancelled);
    });

    test('we have cancelled your policy, in prose', () {
      final r = _read(
        _uae,
        'Policy cancelled',
        'Dear Customer,\n\nAs requested, we have cancelled your policy '
            'MX-7712093 from 02/01/2027. A refund of AED 210.00 will reach '
            'your card within 10 days.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.cancelled);
    });

    test('guard: an auto debit cancellation is not the policy ending', () {
      final r = _read(
        _uae,
        'Request processed',
        'Dear Customer,\n\nYour cancellation request has been processed. '
            'The auto debit on policy 77120034 is now stopped; please pay '
            'your next premium of AED 500.00 by 01/03/2027 online.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });

    test('guard: trip cancellation cover in a new policy', () {
      final r = _read(
        _uae,
        'Your travel policy is issued',
        'Dear Customer,\n\nYour travel policy TV-9920174 has been issued.\n'
            'Trip cancellation cover: AED 5,000\nPremium: AED 120.00\n',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });
  });

  group('claim amounts after "="', () {
    test('claim amount after an equals sign in dollars', () {
      final r = _read(
        _uae,
        'Claim received',
        'Dear Member,\n\nWe have registered your claim.\n'
            'Claim no = CX-4410297\nAmount claimed = USD 1,240.00\n',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimAmountMinor, 124000);
      expect(r?.currency, 'USD');
    });
  });
}
