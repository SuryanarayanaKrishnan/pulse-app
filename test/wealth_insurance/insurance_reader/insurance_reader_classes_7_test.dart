// Miss classes found by the seventh fresh held-out batch (#647), written
// here in new wording so the rules are general capabilities, not patches
// tuned to the corpus. Batch 7 showed that each earlier fix overfitted the
// batch it was tuned on, so these tests cover the reader's general design:
// facts read from lower priority sources (the subject, footer segments,
// attachment file names, image alt text) only when the mail's own lines do
// not give them; amounts written in words (INR and AED, paise and fils) that
// confirm or supply a figure; a paid date read from any printed form ("recd
// ... on 07-Dec-26", "Value date", "credited on", the one recent unlabelled
// date) before the day the mail came; candidates picked by label strength
// and consistency (the first of several listed policies, not their total;
// spaced or unlabelled references); claims administrators (TPAs) writing
// for the insurer; settlement letters; text messages and mails whose fields
// run together on one line; plain text wrapped at a fixed width; mails in
// capitals. Each group also holds overreach guards: mails that look close
// but must not change a field or must stay unread. Synthetic data only.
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
const _india = 'Sample General Insurance <service@samplegeneral.co.in>';
const _orient = 'Orient Insurance <care@orientinsurance.ae>';
const _shop = 'Sample Store <orders@samplestore.com>';
const _tpa = 'NEXtCARE <claims@nextcare.ae>';

void main() {
  group('facts in lower priority places', () {
    test('the policy number only in a receipt file name', () {
      final r = _read(
        _uae,
        'Thank you for your payment',
        'Hi,\n\nMany thanks, your premium payment of AED 1,250.00 reached '
            'us on 03/12/2026. A copy of the receipt is enclosed.\n\n'
            'Customer Desk\nSample Insurance PSC\n\n'
            'Attachments:\nReceipt-Policy-SMP7781234.pdf (52 KB)',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 12, 3));
      expect(r?.premiumMinor, 125000);
      expect(r?.currency, 'AED');
      expect(r?.policyRefLast4, '1234');
    });

    test('a renewed policy whose facts sit in the signature', () {
      final r = _read(
        _uae,
        'Motor renewal',
        'Your motor cover is renewed. The schedule is enclosed.\n\n'
            '--\n'
            'Renewal premium: Dhs 2,100 | Cover from 05.01.2027 | '
            'Sample Insurance PSC\n'
            '[MotorSchedule_SMI-552190.pdf]',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyKind, PolicyKind.motor);
      expect(r?.startOn, const CalDate(2027, 1, 5));
      expect(r?.premiumMinor, 210000);
      expect(r?.policyRefLast4, '2190');
    });

    test('a renewal notice whose facts are all in the subject', () {
      final r = _read(
        _india,
        'Health renewal | Policy HX-4410923 | due 14/02/2027 | INR 18,450',
        'Dear Customer,\n\nPlease see the attached notice.\n\nRegards,\n'
            'Sample General Insurance',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyKind, PolicyKind.health);
      expect(r?.renewsOn, const CalDate(2027, 2, 14));
      expect(r?.premiumMinor, 1845000);
      expect(r?.currency, 'INR');
      expect(r?.policyRefLast4, '0923');
    });

    test('an HTML mail whose figures are in an image alt text', () {
      final r = _read(
        _uae,
        'Your renewal',
        '<html><body><p>Dear member,</p><p>Policy number: HLT-88120457</p>'
            '<p><img src="cid:a1" alt="Renewal premium AED 3,310.00 due by '
            '20 January 2027"></p><p>Sample Insurance</p></body></html>',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 331000);
      expect(r?.renewsOn, const CalDate(2027, 1, 20));
      expect(r?.policyRefLast4, '0457');
    });

    test('a policy number printed only between footer disclaimers', () {
      final r = _read(
        _uae,
        'Travel cover renewal',
        'Hello,\n\nYour annual travel cover renewal is due on 10 Feb 2027. '
            'The renewal premium is AED 260.\n\nRegards,\nTravel team\n\n'
            'Policy no. TRV-2209341 | Toll free 800 4455',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 2, 10));
      expect(r?.premiumMinor, 26000);
      expect(r?.policyRefLast4, '9341');
    });

    test('guard: a shop invoice file name makes no insurance mail', () {
      final r = _read(
        _shop,
        'Your order invoice',
        'Thanks for shopping with us. Your invoice is attached.\n\n'
            'Attachments:\nInvoice_INV-20261201.pdf\nPolicy_Terms.pdf',
      );
      expect(r, isNull);
    });

    test('guard: a receipt number in a file name is no policy number', () {
      final r = _read(
        _orient,
        'Premium receipt',
        'Dear Customer,\n\nWe received your premium of AED 500.00 on '
            '02/12/2026.\n\nOrient Insurance\n\nAttached: '
            'Receipt_No_R7781234.pdf',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 50000);
      expect(r?.policyRefLast4, isNull);
    });

    test('guard: a banner in the footer is no sum insured or due date', () {
      final r = _read(
        _uae,
        'Premium due',
        'Dear Customer,\n\nPolicy number: MED-5510287\nPremium due: AED '
            '4,120.00\nDue date: 15/01/2027\n\nRegards,\nSample Insurance\n\n'
            '----------------------------------------\n'
            'Call us 24x7 on 800 1234.\n'
            'Get cover of AED 1,000,000 from AED 99 | Offer valid till 31 '
            'Jan 2027',
      );
      expect(r?.renewsOn, const CalDate(2027, 1, 15));
      expect(r?.sumInsuredMinor, isNull);
      expect(r?.premiumMinor, 412000);
    });

    test('guard: a logo or a name in alt text is not read', () {
      final r = _read(
        _uae,
        'Hello from us',
        '<html><body><img alt="Sample Insurance logo">'
            '<img alt="Sample Insurance Company"><p>Season greetings to '
            'you and your family.</p></body></html>',
      );
      expect(r, isNull);
    });
  });

  group('amounts written in words', () {
    test('rupees and paise confirm the receipt figure', () {
      final r = _read(
        _india,
        'Premium acknowledgement',
        'RECEIPT\n\nReceived from A. Kumar the sum of Rs. 12,345.50 (Rupees '
            'Twelve Thousand Three Hundred Forty Five and Paise Fifty only) '
            'towards the renewal premium of policy no. 55123498 on '
            '11/12/2026.\n\nSample General Insurance',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 1234550);
      expect(r?.currency, 'INR');
      expect(r?.paidOn, const CalDate(2026, 12, 11));
    });

    test('an amount printed only in words, in lakh', () {
      final r = _read(
        _india,
        'Premium received',
        'We have received Rupees One Lakh Five Thousand only towards the '
            'premium of policy no. 55123498.\n\nSample General Insurance',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 10500000);
      expect(r?.currency, 'INR');
    });

    test('dirhams and fils in words', () {
      final r = _read(
        _uae,
        'Contribution acknowledged',
        'Certificate No. TKF-77120034\nContribution received: UAE Dirhams '
            'Two Thousand Four Hundred and Fils Seventy Five Only\n'
            'Sample Takaful',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 240075);
      expect(r?.currency, 'AED');
    });

    test('guard: words that disagree with the figure change nothing', () {
      final r = _read(
        _india,
        'Premium receipt',
        'Premium received: Rs. 9,100 (Rupees Nine Thousand only) for policy '
            'no. 55123498 on 10/12/2026.',
      );
      expect(r?.premiumMinor, 910000);
    });

    test('guard: number words with no currency are no amount', () {
      final r = _read(
        _uae,
        'Renewal due',
        'Policy number: MTR-6612093\nRenewal premium: AED 700\nRenewal '
            'date: 05/01/2027\nWe answer within twenty four hours.',
      );
      expect(r?.premiumMinor, 70000);
    });
  });

  group('paid dates in any printed form', () {
    test('"recd ... on 07-Dec-26" in a text message', () {
      final r = _read(
        _india,
        'Payment update',
        'Rs 2,450 recd against policy 44120987 on 07-Dec-26. Thanks.',
      );
      expect(r?.paidOn, const CalDate(2026, 12, 7));
      expect(r?.premiumMinor, 245000);
    });

    test('a takaful contribution with a value date', () {
      final r = _read(
        _uae,
        'Contribution received',
        'Certificate No. TKF-66123410\nContribution amount: AED 1,980.00\n'
            'Value date: 05.12.2026',
      );
      expect(r?.paidOn, const CalDate(2026, 12, 5));
    });

    test('"credited on" in prose', () {
      final r = _read(
        _uae,
        'Premium received',
        'Your premium of AED 900 for policy MED-4400127 was credited on 4 '
            'December 2026.',
      );
      expect(r?.paidOn, const CalDate(2026, 12, 4));
    });

    test('the one recent date a receipt prints unlabelled', () {
      final r = _read(
        _uae,
        'Payment confirmation',
        'Payment confirmation\nPolicy 7712093\nAmount paid AED 640.00\n'
            '06/12/2026',
        at: DateTime.utc(2026, 12, 8, 8),
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 12, 6));
    });

    test('guard: a start date is not the paid date', () {
      final r = _read(
        _uae,
        'Payment confirmation',
        'Thank you, your premium payment was received.\nPolicy number: '
            'MED-7712093\nAmount paid: AED 640.00\nPolicy start date: '
            '01/12/2026',
        at: DateTime.utc(2026, 12, 8, 8),
      );
      expect(r?.paidOn, const CalDate(2026, 12, 8));
    });

    test('guard: two unlabelled dates leave the day the mail came', () {
      final r = _read(
        _uae,
        'Payment confirmation',
        'Payment confirmation\nPolicy 7712093\nAmount paid AED 640.00\n'
            '01/12/2026\n05/12/2026',
        at: DateTime.utc(2026, 12, 8, 8),
      );
      expect(r?.paidOn, const CalDate(2026, 12, 8));
    });
  });

  group('candidates picked by label and consistency', () {
    test('several listed policies: the first one, not the total', () {
      final r = _read(
        _india,
        'Two renewals coming up',
        'Dear Customer,\n\nTwo of your policies renew soon:\n\n'
            'a) Motor Secure\n   Policy number: 3301 7781 2290 4412\n'
            '   Renewal date: 02/01/2027\n   Premium: Rs. 7,350\n\n'
            'b) Home Shield\n   Policy number: 3301 7781 2290 9901\n'
            '   Renewal date: 20/01/2027\n   Premium: Rs. 2,150\n\n'
            'Total payable for both: Rs. 9,500\n\nSample General Insurance',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyRefLast4, '4412');
      expect(r?.renewsOn, const CalDate(2027, 1, 2));
      expect(r?.premiumMinor, 735000);
    });

    test('a reference written after the cover name with no label', () {
      final r = _read(
        _uae,
        'Renewal reminder',
        'Your home insurance HMX55120934 renews on 2 March 2027. The '
            'renewal premium is AED 1,140.',
      );
      expect(r?.policyRefLast4, '0934');
      expect(r?.renewsOn, const CalDate(2027, 3, 2));
    });

    test('guard: years after "plan" are no reference', () {
      final r = _read(
        'Sample Life <service@samplelife.ae>',
        'Your plan',
        'Your health plan 2026-2027 renews on 2 March 2027. Renewal '
            'premium: AED 1,140.',
      );
      expect(r?.policyRefLast4, isNull);
    });

    test('guard: a sum after "claim is" is no claim number', () {
      final r = _read(
        _india,
        'How co-pay works',
        'What is co-pay?\n\nIf your approved claim is 50000.00 INR and your '
            'plan has 10% co-pay, you pay Rs. 5,000 and we pay the rest.',
      );
      expect(r, isNull);
    });
  });

  group('claims', () {
    test('a TPA writes for the insurer it names', () {
      final r = _read(
        _tpa,
        'Claim outcome',
        'Dear Member,\n\nYour outpatient claim 55120931 under policy '
            'MD/77/2026/41120 (Orient Insurance) for AED 640.00 has been '
            'approved.\n\nClaims administrator for Orient Insurance',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.insurer, 'Orient Insurance');
      expect(r?.claimStatus, ClaimStatus.approved);
    });

    test('guard: a TPA that names no insurer stays the sender', () {
      final r = _read(
        _tpa,
        'Claim outcome',
        'Dear Member,\n\nYour outpatient claim 55120931 under policy '
            'MD/77/2026/41120 for AED 640.00 has been approved.',
      );
      expect(r?.insurer, 'NEXtCARE');
    });

    test('a settlement letter with deductions is paid, net amount', () {
      final r = _read(
        _india,
        'Settlement advice',
        'Claim settlement letter\n\nPolicy 66120934\nGross claim     '
            'Rs. 40,000\nLess: Deductible  Rs. 5,000\nNet amount paid   '
            'Rs. 35,000\n\nSample General Insurance',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.claimAmountMinor, 3500000);
    });

    test('guard: money the patient paid does not make a claim paid', () {
      final r = _read(
        _india,
        'Claim registered',
        'Your claim CLM-7712093 has been registered under policy 66120934. '
            'Claimed amount: Rs. 18,000. Amount paid by you at the hospital: '
            'Rs. 2,000.',
      );
      expect(r?.claimStatus, ClaimStatus.submitted);
    });

    test('a takaful claim billed in rupees and paid in dirhams', () {
      final r = _read(
        'Sample Takaful <claims@sampletakaful.ae>',
        'Claim reimbursed',
        'Dear Participant,\n\nYour claim for treatment in India has been '
            'reimbursed.\n\nCertificate: STK66120413\nBill amount: INR '
            '45,000.00\nReimbursed to you: AED 1,987.40\n\nSample Takaful',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.claimAmountMinor, 198740);
      expect(r?.currency, 'AED');
      expect(r?.policyRefLast4, '0413');
    });
  });

  group('layouts', () {
    test('a text message with its fields run together', () {
      final r = _read(
        _india,
        'Premium due',
        'Policy No: 66120934. Premium: Rs. 5,400. Due Date: 18-Jan-2027. '
            'Plan: Smart Health Plus. For help call our toll free number '
            '1800 111 222.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 1, 18));
      expect(r?.premiumMinor, 540000);
      expect(r?.policyKind, PolicyKind.health);
      expect(r?.policyRefLast4, '0934');
    });

    test('plain text wrapped inside a date and a sum', () {
      final r = _read(
        _uae,
        'Payment received',
        'Dear Customer,\n\nWe confirm receipt of your premium of AED\n'
            '1,460.00 for policy SMP-77120 on 9 December\n2026, paid by '
            'card. Thank you for staying with us.\n\nSample Insurance',
      );
      expect(r?.premiumMinor, 146000);
      expect(r?.paidOn, const CalDate(2026, 12, 9));
    });

    test('a mail written in capitals', () {
      final r = _read(
        _uae,
        'RENEWAL NOTICE',
        'DEAR CUSTOMER,\n\nPOLICY NO: MTR-5512093\nRENEWAL PREMIUM: AED '
            '1,320.00\nRENEWAL DATE: 11/01/2027\n\nSAMPLE INSURANCE',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 132000);
      expect(r?.renewsOn, const CalDate(2027, 1, 11));
    });

    test('guard: a field line is not joined to the disclaimer below', () {
      final r = _read(
        _india,
        'Renewal due',
        'Policy No: 66120934\nRenewal date: 18/01/2027\nBasic premium: Rs. '
            '10,170\nGross premium (incl. taxes): Rs. 12,000\nTax benefits '
            'are subject to changes in the tax laws in force.',
      );
      expect(r?.premiumMinor, 1200000);
    });
  });

  group('a cover limit in another currency', () {
    // Changed by #761: the nineteenth held-out batch's audit settled that
    // a travel cover's "medical expenses limit" is its sum insured, in
    // whatever currency it is printed. The premium keeps its own currency,
    // and a limit that is no medical cover still is no sum insured.
    test('a travel medical limit in dollars is the sum insured', () {
      final r = _read(
        _uae,
        'Travel renewal',
        'Policy number: TRV-6612093\nMedical expenses limit: USD 100,000\n'
            'Renewal premium: AED 310\nRenewal date: 01/02/2027',
      );
      expect(r?.premiumMinor, 31000);
      expect(r?.currency, 'AED');
      expect(r?.sumInsuredMinor, 10000000);
      expect(r?.sumInsuredCurrency, 'USD');
    });

    test('a travel limit in dollars that is no medical cover is not', () {
      final r = _read(
        _uae,
        'Travel renewal',
        'Policy number: TRV-6612094\nTrip cancellation limit: USD 5,000\n'
            'Renewal premium: AED 310\nRenewal date: 01/02/2027',
      );
      expect(r?.premiumMinor, 31000);
      expect(r?.sumInsuredMinor, isNull);
    });

    test('guard: a rupee sum insured with a dirham premium stays', () {
      final r = _read(
        _india,
        'Premium debited',
        'Policy number: 66120934\nSum insured: INR 5,00,000\nRenewal '
            'premium: AED 1,200\nDue date: 05/01/2027',
      );
      expect(r?.sumInsuredMinor, 50000000);
      expect(r?.sumInsuredCurrency, 'INR');
    });
  });
}
