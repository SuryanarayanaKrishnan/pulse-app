// Miss classes found by the seventeenth fresh held-out batch (#758),
// written here in new wording so the rules are general capabilities, not
// patches tuned to the corpus: a membership, club or loyalty renewal whose
// only insurance-like word is "premium"; app digest and short text message
// claims that give a claim number with its news and the figure in the
// next field; a claim decision ("not admissible", "repudiated") over the
// money words around it, and a digest's "lapsed, cover has ended"; an HTML
// header row over its value row, and the insurer that leads a broker's
// digest item; the printed cover type over words inside a plan's name;
// "Limit of Cover" and "Limit of Indemnity" as the sum insured. Each group
// also holds overreach guards.
// Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/insurance_mail.dart';
import 'package:pulse/core/engine/mail_noise.dart';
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

void main() {
  group('a membership whose only insurance-like word is premium', () {
    test('a yoga studio membership with a premium tier', () {
      final r = _read(
        'Studio Flow <hello@studioflow.example.ae>',
        'Your Premium membership renews next week',
        'Hello,\n\nYour Premium tier membership (member no. SF-448812) '
            'renews on 4 January 2027. AED 1,450.00 will be charged to '
            'the card ending 4411. Premium perks: unlimited classes and '
            'guest passes.\n\nSee you on the mat.',
      );
      expect(r, isNull);
    });

    test('a shopping club loyalty renewal with premium membership', () {
      final r = _read(
        'Example Plus <members@exampleplus.example.in>',
        'Your loyalty club renews soon',
        'Your Example Plus premium membership (Member ID EP7730021) will '
            'be renewed on 12/01/2027 for Rs 1,499. Enjoy premium benefits '
            'like free delivery all year.',
      );
      expect(r, isNull);
    });

    test('a streaming subscription with a premium plan', () {
      final r = _read(
        'StreamBox <billing@streambox.example.com>',
        'Subscription renewal',
        'Your StreamBox Premium subscription (subscriber ID 88412290) '
            'renews automatically on 30 Jan 2027. We will charge AED 59.00.',
      );
      expect(r, isNull);
    });

    test('an airline tier status with a member number', () {
      final r = _read(
        'Sample Airline <club@sampleair.example.ae>',
        'Your tier renews',
        'Your Premium tier status (member no. 554411209) renews on 1 '
            'February 2027. Keep flying to enjoy premium lounges.',
      );
      expect(r, isNull);
    });

    test('isMembershipOnlyMail keeps a mail that names insurance', () {
      expect(
        isMembershipOnlyMail('Your gym membership renews', [
          'Your membership includes personal accident insurance.',
        ]),
        isFalse,
      );
      expect(
        isMembershipOnlyMail('Your club membership renews', [
          'Your premium benefits continue.',
        ]),
        isTrue,
      );
    });

    test('guard: a health insurer\'s renewal with a member ID is read', () {
      final r = _read(
        'Sample Health Insurance <renewals@samplehealth.example.ae>',
        'Your health insurance renewal',
        'Dear Customer,\n\nYour health insurance policy HLT/2026/774411 '
            '(member ID M5512209) is due for renewal on 15 January 2027.\n'
            'Renewal premium: AED 4,120.00\n\nRegards,\nSample Health '
            'Insurance',
      );
      expect(r, isNotNull);
      expect(r!.kind, InsuranceMailKind.renewalDue);
      expect(r.premiumMinor, 412000);
      expect(r.policyRefLast4, '4411');
    });

    test('guard: a takaful membership certificate with a contribution', () {
      final r = _read(
        'Sample Takaful <service@sampletakaful.example.ae>',
        'Your takaful membership is renewed',
        'Your family takaful membership certificate TKF-2026-33190 has been '
            'renewed. Contribution paid: AED 2,300.00. Cover from 01/01/2027 '
            'to 31/12/2027.',
      );
      expect(r, isNotNull);
      expect(r!.policyRefLast4, '3190');
    });
  });

  group('app digest and short text message claims', () {
    test('a digest item: insurer, claim number, settled, then the sum', () {
      final r = _read(
        'Sample Broker App <updates@samplebrokerapp.example.in>',
        'Your daily updates',
        'Your daily updates\n\n'
            '1. Tip: renew early to keep your no claim bonus.\n'
            '2. Acko · claim AK-2026-551820 settled · ₹ 42,300.00\n'
            '3. Refer a friend and earn rewards.\n\n'
            'Open the app to see more.',
      );
      expect(r, isNotNull);
      expect(r!.kind, InsuranceMailKind.claimUpdate);
      expect(r.insurer, 'Acko');
      expect(r.claimStatus, ClaimStatus.paid);
      expect(r.claimAmountMinor, 4230000);
      expect(r.currency, 'INR');
    });

    test('a digest item asking for papers', () {
      final r = _read(
        'Tata AIG <notify@tataaig.example.com>',
        'Updates from Tata AIG',
        'Updates from Tata AIG\n\n'
            '1. Tata AIG · claim TA/2026/440917 documents awaited · ₹ 9,800.00\n'
            '2. New blog: how to pick a health cover.\n',
      );
      expect(r, isNotNull);
      expect(r!.kind, InsuranceMailKind.claimUpdate);
      expect(r.claimStatus, ClaimStatus.infoRequested);
      expect(r.claimAmountMinor, 980000);
    });

    test('a text message: claim number, then the money credited', () {
      final r = _read(
        'VM-CAREHL',
        '',
        'Claim 7788123409 (Care Health): Rs 18,250.00 credited to your bank '
            'account XX2290 by IMPS. - Care Health',
      );
      expect(r, isNotNull);
      expect(r!.kind, InsuranceMailKind.claimUpdate);
      expect(r.insurer, 'Care Health');
      expect(r.claimStatus, ClaimStatus.paid);
      expect(r.claimAmountMinor, 1825000);
    });

    test('guard: money promised for a claim is not paid yet', () {
      final r = _read(
        'VM-CAREHL',
        '',
        'Claim 7788123409 (Care Health) is approved. Rs 18,250.00 will be '
            'credited to your bank account within 7 days. - Care Health',
      );
      expect(r, isNotNull);
      expect(r!.claimStatus, ClaimStatus.approved);
    });

    test('guard: a digest\'s reward line is no claim', () {
      final r = _read(
        'Sample Shop <updates@sampleshop.example.ae>',
        'Your daily updates',
        'Your daily updates\n\n'
            '1. Rewards · claim your voucher now · AED 50.00\n'
            '2. Flash sale on headphones.\n',
      );
      expect(r, isNull);
    });
  });

  group('a claim decision and an ended cover win over money words', () {
    test('a text message: claim not admissible, with its sum', () {
      final r = _read(
        'SAMPLEINS',
        '',
        'Claim CL-554433 under Sukoon Pol HLT/2026/998810 for AED4,250.00 '
            'is not admissible as per policy terms. Sukoon',
      );
      expect(r, isNotNull);
      expect(r!.kind, InsuranceMailKind.claimUpdate);
      expect(r.claimStatus, ClaimStatus.rejected);
      expect(r.claimAmountMinor, 425000);
      expect(r.currency, 'AED');
    });

    test('a WhatsApp message: claim not payable, with its sum', () {
      final r = _read(
        '+971500000000',
        '',
        '*Claim update*\nClaim CLM-77120 under policy MED/2026/44120 for '
            'AED 3,200.00 is not payable as per policy exclusions. - Sukoon',
      );
      expect(r, isNotNull);
      expect(r!.kind, InsuranceMailKind.claimUpdate);
      expect(r.claimStatus, ClaimStatus.rejected);
      expect(r.claimAmountMinor, 320000);
    });

    test('a claim repudiated though a premium is mentioned', () {
      final r = _read(
        'Sample General Insurance <claims@samplegeneral.example.in>',
        'Claim decision',
        'Dear Customer,\n\nYour claim 55660011 under policy MOT/2026/44120 '
            'for Rs 60,000.00 has been repudiated as the vehicle was used '
            'for hire. The premium paid on 01/04/2026 is not refundable.',
      );
      expect(r, isNotNull);
      expect(r!.kind, InsuranceMailKind.claimUpdate);
      expect(r.claimStatus, ClaimStatus.rejected);
    });

    test('a digest item: policy lapsed, cover has ended', () {
      final r = _read(
        'Sample Bank <notifications@samplebank.example.in>',
        'Your Sample Bank updates',
        'Your Sample Bank updates\n\n'
            '1. Complete your KYC.\n'
            '2. Bajaj Allianz · Car Insurance policy XXXX4410 lapsed · cover '
            'has ended\n',
      );
      expect(r, isNotNull);
      expect(r!.kind, InsuranceMailKind.policyEnded);
      expect(r.endReason, PolicyEndReason.lapsed);
      expect(r.policyRefLast4, '4410');
    });

    test('guard: a premium due before the policy lapses stays due', () {
      final r = _read(
        'Sample Life Insurance <service@samplelife.example.in>',
        'Premium due',
        'Your premium of Rs 12,400.00 for policy 99887711 is due on '
            '15/01/2027. Please pay before the policy lapses.',
      );
      expect(r, isNotNull);
      expect(r!.kind, InsuranceMailKind.renewalDue);
    });

    test('guard: a free trial cover that ended is no policy that ended', () {
      final r = _read(
        'Sample App <hello@sampleapp.example.com>',
        'Your free trial cover has ended',
        'Your free trial cover has ended. Buy a phone protection plan today '
            'from AED 9 a month.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });
  });

  group('a text message issuance with a masked number', () {
    test('policy XXXX8812 is issued, with its cover dates', () {
      final r = _read(
        'AD-ORIENT',
        '',
        'Your Orient Insurance Home policy XXXX8812 is issued. Cover '
            '01/12/2026 to 30/11/2027. Premium AED 1,120.00. -Orient',
      );
      expect(r, isNotNull);
      expect(r!.kind, InsuranceMailKind.policyIssued);
      expect(r.policyRefLast4, '8812');
      expect(r.premiumMinor, 112000);
      expect(r.renewsOn?.year, 2027);
    });

    test('guard: a document still to be issued is not issued', () {
      final r = _read(
        'AD-ORIENT',
        '',
        'Your Orient Insurance Home policy **** 8812 is issued soon after '
            'payment of AED 1,120.00. -Orient',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyIssued));
      final later = _read(
        'AD-ORIENT',
        '',
        'Your Orient Insurance Home policy XXXX8812 is issued soon after '
            'payment of AED 1,120.00. -Orient',
      );
      expect(later?.kind, isNot(InsuranceMailKind.policyIssued));
    });
  });

  group('header rows and the underwriter', () {
    test('an HTML header row over one value row', () {
      final r = _read(
        'Sample TPA <care@sampletpa.example.com>',
        'Claim update',
        '<html><body><p>Hello,</p><table border="1">'
            '<tr><th>Insurer</th><th>Claim No</th><th>Member</th>'
            '<th>Policy Type</th><th>Approved Amount</th></tr>'
            '<tr><td>Niva Bupa</td><td>CLM-2026-118842</td><td>A Sample</td>'
            '<td>Family Health Policy</td><td>INR 54,300.00</td></tr>'
            '</table><p>Your claim CLM-2026-118842 is approved.</p>'
            '</body></html>',
      );
      expect(r, isNotNull);
      expect(r!.insurer, 'Niva Bupa');
      expect(r.policyKind, PolicyKind.health);
      expect(r.claimAmountMinor, 5430000);
      expect(r.claimStatus, ClaimStatus.approved);
    });

    test('a text table: header row, separator row, one value row', () {
      final r = _read(
        'Sample TPA <care@sampletpa.example.com>',
        'Claim rejected',
        'Hello,\n\n| Underwritten by | Claim ID | Policyholder | Plan Name | '
            'Policy Type | Hospital | Claim Amount |\n|---|---|---|---|---|---|---|\n'
            '| HDFC ERGO | CLM-2026-9900127 | A Sample | Comprehensive Care | '
            'Individual Health Policy | Sample Clinic | INR 72,400.00 |\n\n'
            'After review, claim CLM-2026-9900127 is rejected under '
            'exclusion 4.2.',
      );
      expect(r, isNotNull);
      expect(r!.insurer, 'HDFC ERGO');
      expect(r.policyKind, PolicyKind.health);
      expect(r.claimStatus, ClaimStatus.rejected);
      expect(r.claimAmountMinor, 7240000);
    });

    test('a broker digest item led by the insurer\'s own name', () {
      final r = _read(
        'Sample Broker <notifications@insurancedekho.example.com>',
        'Your daily digest',
        'Your daily digest\n\n'
            '1. Digit · claim DG-2026-77120 rejected · INR 31,200.00 · policy '
            '**** 4471\n2. Tip: keep your documents handy.\n',
      );
      expect(r, isNotNull);
      expect(r!.insurer, 'Digit');
      expect(r.claimStatus, ClaimStatus.rejected);
      expect(r.policyRefLast4, '4471');
    });

    test('guard: a comparison table of other plans names no insurer', () {
      final r = _read(
        'Policybazaar.ae <renewals@policybazaar.example.ae>',
        'Your Sukoon policy expires soon',
        '<html><body><p>Your Sukoon health insurance policy (HC-2026-118870) '
            'expires on 21st January 2027.</p><p>Renewal premium with '
            'Sukoon: Dhs 5,100.00.</p><table border="1"><tr><th>Insurer</th>'
            '<th>Plan</th><th>Premium</th></tr><tr><td>Daman</td>'
            '<td>Gold Plan</td><td>9,100.00 AED</td></tr><tr><td>ADNIC</td>'
            '<td>Silver Plan</td><td>Dhs. 8,700.00</td></tr></table>'
            '</body></html>',
      );
      expect(r, isNotNull);
      expect(r!.insurer, 'Sukoon');
      expect(r.premiumMinor, 510000);
    });
  });

  group('the printed cover type wins over a plan name', () {
    test('a "Long Term Comprehensive" plan that is a car policy', () {
      final r = _read(
        'Sample General <service@samplegeneral.example.in>',
        'Your policy is renewed',
        'Your policy has been renewed.\n\nPolicy No: MOT/2027/551204\n'
            'Product: Long Term Comprehensive Plus\n'
            'Policy Type: Private Car Package Policy\n'
            'Premium: Rs 14,200.00\nPeriod: 10/01/2027 to 09/01/2028',
      );
      expect(r, isNotNull);
      expect(r!.policyKind, PolicyKind.motor);
    });

    test('a "Comprehensive Care" plan that is a health policy', () {
      final r = _read(
        'Sample Takaful <service@sampletakaful.example.ae>',
        'Premium receipt',
        'Policy No.: DXB-HLT-27-110093\nProduct: Comprehensive Care Elite\n'
            'Cover: Family Health Policy\nAmount Paid: AED 7,400.00\n'
            'Payment received on 02 Jan 2027.',
      );
      expect(r, isNotNull);
      expect(r!.policyKind, PolicyKind.health);
    });

    test('guard: a term plan stays term life', () {
      final r = _read(
        'Sample Life <service@samplelife.example.in>',
        'Premium received',
        'Policy No: 44120987\nPlan: Smart Term Shield\n'
            'Policy Type: Term Life Insurance\nPremium paid: Rs 18,900.00 '
            'on 05/01/2027.',
      );
      expect(r, isNotNull);
      expect(r!.policyKind, PolicyKind.lifeTerm);
    });

    test('guard: a comprehensive car cover with no type label is motor', () {
      final r = _read(
        'Sample General <service@samplegeneral.example.in>',
        'Renewal due',
        'Your comprehensive car insurance policy MOT-7712-4410 is due for '
            'renewal on 20/01/2027. Premium: Rs 11,300.00.',
      );
      expect(r, isNotNull);
      expect(r!.policyKind, PolicyKind.motor);
    });
  });

  group('limit of cover or indemnity is the sum insured', () {
    test('a home schedule\'s limit of indemnity', () {
      final r = _read(
        'Sample Insurance <policies@sampleins.example.ae>',
        'Your home policy is issued',
        'Your home insurance policy HOM/2027/440012 has been issued.\n'
            'Period: 05/01/2027 to 04/01/2028\n'
            'Limit of Indemnity: AED 1,500,000.00\n'
            'Annual Premium: AED 1,180.00',
      );
      expect(r, isNotNull);
      expect(r!.sumInsuredMinor, 150000000);
      expect(r.premiumMinor, 118000);
    });

    test('guard: a third party limit is no sum insured', () {
      final r = _read(
        'Sample Insurance <policies@sampleins.example.ae>',
        'Your motor policy is issued',
        'Your motor insurance policy MOT/2027/880021 has been issued.\n'
            'Sum Insured: AED 85,000.00\n'
            'Third Party Limit of Indemnity: AED 2,000,000.00\n'
            'Premium: AED 2,450.00',
      );
      expect(r, isNotNull);
      expect(r!.sumInsuredMinor, 8500000);
    });
  });
}
