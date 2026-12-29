// Miss classes found by the fifth fresh held-out batch (#644), written here
// in new wording so the rules are general capabilities, not patches tuned
// to the corpus: HTML entities, PDF text with labels broken over lines,
// footers and disclaimers full of numbers, quoted replies and forwards,
// "INR." and "Dec'27", receipts and claim letters in new layouts, and
// refund claims from airlines and shops that are never insurance. Each
// group also holds overreach guards: mails that look close but must not
// change kind or must stay unread. Synthetic data only.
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
// A known insurer's own address, for mails that print no number at all.
const _ergo = 'HDFC ERGO Care <care@mailer.hdfcergo.com>';
const _gig = 'GIG Gulf Service <service@gig-gulf.com>';

const _indiaFooter =
    '\n\n-----------------------------------------\n'
    'For help call our 24x7 toll free number 1800 000 1111.\n'
    'Sample Life | IRDAI Registration No. 199 | CIN: U66010MH2001PLC123456\n'
    'UIN: 199N001V01 | Regd. Office: 1, Sample Road, Pune 411001.\n'
    'Download our app: 4.8 rating, 2 Crore+ downloads.\n'
    'You can download your premium paid certificate for income tax purposes '
    'from the portal.\n'
    '© 2026 Sample Life. All rights reserved.';

const _uaeFooter =
    '\n\n_______________________________\n'
    'Call us 24/7 on 800 0000 or WhatsApp +971 50 000 0000.\n'
    'Sample Insurance is licensed by the Central Bank of the UAE, '
    'registration no. 99. P.O. Box 1234, Dubai.\n'
    'Commercial Registration 123456 | Paid up capital AED 300,000,000.\n'
    'This e-mail is confidential and intended solely for the addressee.';

void main() {
  group('entities, digits, money and date spellings', () {
    test('numeric and named entities in a text body', () {
      final r = _read(
        _india,
        'Premium reminder',
        'Dear Customer,\n\nYour premium of &#8377;&nbsp;9,450.00 for policy '
            'no.&nbsp;77120934 falls due on 14&#x2F;02&#x2F;2027.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 945000);
      expect(r?.currency, 'INR');
      expect(r?.renewsOn, const CalDate(2027, 2, 14));
    });

    test('an entity in an HTML cell and a double escaped one', () {
      final r = _read(
        _india,
        'Renewal notice',
        '<html><body><p>Your policy is due for renewal.</p><table>'
            '<tr><td>Policy No</td><td>88019327</td></tr>'
            '<tr><td>Renewal Premium</td><td>&amp;#8377; 12,600.00</td></tr>'
            '<tr><td>Due Date</td><td>05 Mar&rsquo;27</td></tr>'
            '</table></body></html>',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 1260000);
      expect(r?.currency, 'INR');
      expect(r?.renewsOn, const CalDate(2027, 3, 5));
    });

    test('Arabic-Indic digits are read as figures', () {
      final r = _read(
        _uae,
        'Renewal reminder',
        'Your motor policy MT-٥٥٠١٢٨٧ is due for renewal.\n'
            'Renewal premium: AED ١,٢٤٠.٠٠\n'
            'Due date: ٢٨/٠١/٢٠٢٧',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyRefLast4, '1287');
      expect(r?.premiumMinor, 124000);
      expect(r?.renewsOn, const CalDate(2027, 1, 28));
    });

    test('"INR." before a figure, "/-" after it and "Dec 3rd, 2026"', () {
      final r = _read(
        _india,
        'Premium received',
        'We have received your premium.\n'
            'Policy No: 61209948\n'
            'Amount Received: INR. 7,315/-\n'
            'Received on: Dec 3rd, 2026',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 731500);
      expect(r?.paidOn, const CalDate(2026, 12, 3));
    });

    test('a two digit year after an apostrophe', () {
      final r = _read(
        _india,
        'Your premium is due',
        'Policy 30418876: the premium of Rs 4,100 falls due on 19 Jan\'27.',
      );
      expect(r?.renewsOn, const CalDate(2027, 1, 19));
    });
  });

  group('PDF text with labels broken over lines', () {
    test('a value with the end of its label on the next line', () {
      final r = _read(
        _india,
        'Your policy schedule',
        'Please find the schedule.\n\n'
            '               POLICY SCHEDULE\n\n'
            'Policy       : 72/551908/01/4410\n'
            'No.\n'
            'Sum          : INR 4,00,000.00\n'
            'Insured\n'
            'Premium      : Rs 8,812.00\n'
            'Paid\n'
            'Start        : 01-Feb-2027\n'
            'Date\n',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyRefLast4, '4410');
      expect(r?.sumInsuredMinor, 40000000);
      expect(r?.premiumMinor, 881200);
      expect(r?.startOn, const CalDate(2027, 2, 1));
    });

    test('a label over an indented value and a split label head', () {
      final r = _read(
        _uae,
        'Premium receipt',
        'Attachment text follows.\n\n'
            '               PREMIUM RECEIPT\n\n'
            'Policy\n'
            '                    HL/22/2026/661840\n'
            'Premium\n'
            'Amount         AED 2,105.50\n'
            'Paid\n'
            'on      09 December 2026\n'
            'Next\n'
            'Premium Due       09.03.2027\n',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.policyRefLast4, '1840');
      expect(r?.premiumMinor, 210550);
      expect(r?.paidOn, const CalDate(2026, 12, 9));
      expect(r?.renewsOn, const CalDate(2027, 3, 9));
    });

    test('guard: a sign off under a label line is not joined to it', () {
      final r = _read(
        _uae,
        'Renewal notice',
        'Your policy MD-1180445 is due for renewal.\n'
            'Renewal premium : AED 1,450.00\n'
            'Thanks\n'
            'Due date: 15/02/2027',
      );
      expect(r?.premiumMinor, 145000);
      expect(r?.renewsOn, const CalDate(2027, 2, 15));
    });
  });

  group('footers and disclaimers', () {
    test('a tax certificate line in the footer never stops a receipt', () {
      final r = _read(
        _india,
        'Payment successful',
        'Dear Customer,\n\nYour premium has been received.\n\n'
            'Policy No: 55120387\n'
            'Amount Paid: Rs 6,240.00\n'
            'Paid on: 11/12/2026$_indiaFooter',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 624000);
      // "2 Crore+ downloads" is not a cover.
      expect(r?.sumInsuredMinor, isNull);
      expect(r?.policyRefLast4, '0387');
    });

    test('paid up capital is never a claim amount', () {
      final r = _read(
        _uae,
        'Claim update',
        'Dear Member,\n\nYour claim CLM-7731902 has been registered and is '
            'under review.$_uaeFooter',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimAmountMinor, isNull);
    });

    test('a cover sold after the sign off is not the sum insured', () {
      final r = _read(
        _india,
        'Premium receipt',
        'We have received your premium of Rs 15,200 for policy 40017265.\n\n'
            'Warm regards,\nSample Life\n\n'
            'Super Top-up: cover of Rs 1 Crore starting at Rs 19/day. Offer '
            'valid till 31 Mar 2027.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.sumInsuredMinor, isNull);
      expect(r?.premiumMinor, 1520000);
    });

    test('guard: a date written 24/7/2026 is a date, not a care line', () {
      final r = _read(
        _india,
        'Policy kit',
        '<table><tr><td>Policy no.</td><td>77XB10442153</td></tr>'
            '<tr><td>Risk start date</td><td>24/7/2026</td></tr>'
            '<tr><td>Annual premium</td><td>₹ 21,000</td></tr></table>'
            '<p>Your policy kit is attached.</p>',
      );
      expect(r?.startOn, const CalDate(2026, 7, 24));
    });
  });

  group('quoted replies and forwards', () {
    test('a reply header date is not the renewal date', () {
      final r = _read(
        _uae,
        'RE: Renewal of my policy',
        'Dear Customer,\n\nYour policy no. HM-2291407 is due for renewal on '
            '20 February 2027. The renewal premium is AED 3,300.00.\n\n'
            'Regards,\nSample Insurance\n\n'
            'On Monday, 14 December 2026 at 10:02, A Customer '
            '<customer@example.com> wrote:\n'
            '> When is my renewal due?',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 2, 20));
      expect(r?.premiumMinor, 330000);
    });

    test('the facts sit in the quoted part of a reply', () {
      final r = _read(
        _uae,
        'RE: Premium due',
        'Hello, noted with thanks.\n\n'
            'On 10 Dec 2026, Sample Insurance <care@sampleinsure.ae> wrote:\n'
            '> Your contribution for certificate TK-5510932 falls due on '
            '06/01/2027.\n'
            '> Contribution due: AED 2,480.00',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 1, 6));
      expect(r?.premiumMinor, 248000);
    });

    test('a forward header date is not the paid date', () {
      final r = _read(
        'A Customer <customer@example.com>',
        'Fwd: Premium acknowledgement',
        'FYI\n\n---------- Forwarded message ---------\n'
            'From: Sample Life <service@samplelife.co.in>\n'
            'Date: 30 November 2026 at 11:20\n'
            'Subject: Premium acknowledgement\n'
            'To: customer@example.com\n\n'
            'We have received INR 18,400.00 on 28-11-2026 towards policy '
            '90112743.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 11, 28));
      expect(r?.premiumMinor, 1840000);
    });
  });

  group('receipts in new layouts', () {
    test('a one line receipt with no figures', () {
      final r = _read(
        _india,
        'Your payment was successful',
        'Thank you for your payment. Policy number 31770465. - Sample Life',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.policyRefLast4, '0465');
    });

    test('a one line receipt with a bare "Date"', () {
      final r = _read(
        _india,
        'Premium receipt',
        'Premium received. Amount: Rs.3,310.00. Policy 66201178. '
            'Date: 07-Dec-2026. - Sample Life',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 12, 7));
    });

    test('a receipt label without "has been"', () {
      final r = _read(
        _uae,
        'Auto debit confirmation',
        'Your standing instruction was processed successfully.\n'
            'Policy: XXXX7781\n'
            'Contribution Received: AED 1,212.40\n'
            'Paid on: 02/12/2026\n'
            'Next Due Date: 02-JUN-2027',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 121240);
      expect(r?.renewsOn, const CalDate(2027, 6, 2));
    });

    test('"Next Premium Due" in a receipt keeps it a receipt', () {
      final r = _read(
        _india,
        'Premium paid',
        'Thank you, your premium has been received.\n'
            'Policy No: 41887012\n'
            'Premium: Rs 9,900\n'
            'Paid on: 01/12/2026\n'
            'Next Premium Due: 01/06/2027',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.renewsOn, const CalDate(2027, 6, 1));
    });

    test('a two policy table takes the first policy, not the total', () {
      final r = _read(
        _uae,
        'Premium receipt for your policies',
        '<p>We have received your premium for the policies below.</p>'
            '<table><tr><th>Policy No.</th><th>Plan</th><th>Paid on</th>'
            '<th>Amount</th></tr>'
            '<tr><td>HL/10/2026/550031</td><td>Health Plan</td>'
            '<td>03 December 2026</td><td>AED 4,000.00</td></tr>'
            '<tr><td>MT/11/2026/550099</td><td>Motor Cover</td>'
            '<td>04 December 2026</td><td>AED 1,500.00</td></tr></table>'
            '<p>Total: AED 5,500.00</p>',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.policyRefLast4, '0031');
      expect(r?.premiumMinor, 400000);
      expect(r?.paidOn, const CalDate(2026, 12, 3));
    });

    test('a bar table without edge bars', () {
      final r = _read(
        _india,
        'Premium reminder',
        'Your premium is due.\n\n'
            'Plan        |Policy No  |Holder\n'
            '------------+-----------+---------\n'
            'Term Shield |301229871  |A Person\n\n'
            'Premium Due : Rs 12,000\n'
            'Due Date    : 10/01/2027',
      );
      expect(r?.policyRefLast4, '9871');
      expect(r?.premiumMinor, 1200000);
    });

    test('guard: a history table is still a history', () {
      final r = _read(
        _india,
        'Policy status report',
        '<p>Details of Premiums Paid</p><table>'
            '<tr><td>Receipt No</td><td>Date</td><td>Premium Paid</td></tr>'
            '<tr><td>R1</td><td>01/04/2025</td><td>Rs 10,000</td></tr>'
            '<tr><td>R2</td><td>01/04/2026</td><td>Rs 10,000</td></tr>'
            '</table><p>Policy No: 90012280. Next premium due date '
            '01/04/2027.</p>',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });

    test('guard: "once the payment is received" is not a receipt', () {
      final r = _read(
        _uae,
        'Renewal notice',
        'Your policy MD-7701126 is due for renewal on 30/01/2027. The '
            'renewal premium is AED 2,200.00. Your cover continues once the '
            'payment is received.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });

    test('guard: a schedule printing "Premium Paid" stays issued', () {
      final r = _read(
        _uae,
        'Your policy documents',
        'Please find attached your policy schedule.\n'
            'Policy Number: 05-MTR-77120\n'
            'Period of Insurance: 01/01/2027 to 31/12/2027\n'
            'Premium Paid: AED 1,880.00',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });

    test('guard: an e-mandate registration is no payment', () {
      final r = _read(
        _india,
        'e-Mandate registration successful',
        'Your auto debit mandate for policy 77120044551 has been registered. '
            'Maximum amount INR 40,000.00.',
      );
      expect(r, isNull);
    });
  });

  group('claim letters', () {
    test('a claim credited via NEFT, with a net amount transferred', () {
      final r = _read(
        _ergo,
        'Claim payment processed',
        'Reimbursement processed: the claim amount was credited via NEFT.\n\n'
            'Claim Reference\t: CLM55102938\n'
            'Policy No\t: 2211/554019/01/0071\n'
            'Billed Amount\t: ₹ 1,10,000\n'
            'Net Amount Transferred\t: ₹ 92,450.25\n',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.claimAmountMinor, 9245025);
      expect(r?.policyRefLast4, '0071');
    });

    test('a paid claim with no number from the insurer itself', () {
      final r = _read(
        _gig,
        'RE: Claim status',
        'Hi,\n\nStatus update on your claim: your claim has been paid. '
            'Amount of Dhs. 6,410.00 has been credited.\n\n'
            'On Monday, 7 December 2026 at 9:00, A Customer '
            '<customer@example.com> wrote:\n> Any update?',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.claimAmountMinor, 641000);
      expect(r?.currency, 'AED');
    });

    test('the amount reimbursed after a co-pay is the paid amount', () {
      final r = _read(
        _uae,
        'Claim settled',
        'Your claim has been settled.\n'
            'Claim ID - CL-2026-110044\n'
            'Amount Claimed - 4,000.00 AED\n'
            'Approved Amount - AED 3,800.00\n'
            'Co-payment (20%) - AED 760.00\n'
            'Amount Reimbursed - 3,040.00 AED\n',
      );
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.claimAmountMinor, 304000);
    });

    test('a deficiency letter asks for information', () {
      final r = _read(
        _ergo,
        'Query on your claim',
        'Deficiency letter: the claim cannot be processed until the '
            'following papers reach us.\n\nClaimed amount: ₹41,200.00.\n'
            'Documents Pending : Discharge summary; Final bill',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.infoRequested);
      expect(r?.claimAmountMinor, 4120000);
    });

    test('a forwarded PDF rejection with remarks', () {
      final r = _read(
        'A Customer <customer@example.com>',
        'Fwd: Update on your claim - not admissible',
        'keep\n\n---------- Forwarded message ---------\n'
            'From: noreply@starhealth.in\n'
            'Date: 9 December 2026 at 10:00\n'
            'Subject: Update on your claim - not admissible\n\n'
            '               CLAIM LETTER\n\n'
            'Claim      : 91/220041/2026\n'
            'ID\n'
            'Amount        : ₹22,180.50\n'
            'Claimed\n'
            'Remarks\n'
            '                    Waiting period not completed\n',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.rejected);
      expect(r?.claimAmountMinor, 2218050);
    });

    test('a motor claim at an authorised workshop is only registered', () {
      final r = _read(
        _uae,
        'Your claim has been submitted',
        'We have received your claim intimation.\n'
            'Claim Reference: 22/440187/2026\n'
            'Garage: Sample Authorised Workshop\n'
            'Billed Amount: AED 5,120.00',
      );
      expect(r?.claimStatus, ClaimStatus.submitted);
      expect(r?.claimAmountMinor, 512000);
    });

    test('an authorised amount on a cashless approval', () {
      final r = _read(
        _uae,
        'Pre-authorisation approval',
        'The cashless authorisation request has been approved.\n'
            'Claim Reference: CLM44012998\n'
            'Authorised Amount: AED7,450.00',
      );
      expect(r?.claimStatus, ClaimStatus.approved);
      expect(r?.claimAmountMinor, 745000);
    });

    test('guard: a newsletter citing a claim settlement ratio', () {
      final r = _read(
        _ergo,
        'Five health tips',
        'In this issue: walk more, sleep well. Claim settlement ratio of '
            '98.1% last year. Unsubscribe',
      );
      expect(r, isNull);
    });

    test('guard: a claim with no number from an unknown sender', () {
      final r = _read(
        'Helper <hello@someservice.example>',
        'Your claim has been paid',
        'Your claim has been paid. Amount of AED 300.00 has been credited.',
      );
      expect(r, isNull);
    });
  });

  group('issued policies', () {
    test('a renewal that is complete with the renewed document', () {
      final r = _read(
        _india,
        'Policy renewed',
        '<p>Congratulations, your renewal is complete. Please find the '
            'renewed policy document attached.</p><table>'
            '<tr><td>Certificate of Insurance No.</td>'
            '<td>2210/550817/11/9012</td></tr>'
            '<tr><td>Inception Date</td><td>02 Jan\'27</td></tr>'
            '<tr><td>Insured Value</td><td>Rs. 5 Lakhs</td></tr>'
            '<tr><td>Premium received on</td><td>18-Dec-2026</td></tr>'
            '</table>',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyRefLast4, '9012');
      expect(r?.startOn, const CalDate(2027, 1, 2));
      expect(r?.paidOn, const CalDate(2026, 12, 18));
      expect(r?.sumInsuredMinor, 50000000);
      expect(r?.currency, 'INR');
    });

    test('a subject only issuance mail', () {
      final r = _read(
        _india,
        'Your new policy | Policy 44120917 | effective 15-Dec-2026',
        'Dear Customer,\n\nPlease see the subject line and the attached '
            'document.\n\nRegards,\nSample Life',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyRefLast4, '0917');
      expect(r?.startOn, const CalDate(2026, 12, 15));
    });
  });

  group('policy numbers', () {
    test('"Policy/Contract No." with a letter prefixed mask', () {
      final r = _read(
        _uae,
        'Premium receipt',
        'We have received your premium.\n'
            'Policy/Contract No.     TRXXXX6620\n'
            'Amount Received: AED 990.00',
      );
      expect(r?.policyRefLast4, '6620');
    });

    test('a slashed number after a label and a dash', () {
      final r = _read(
        _india,
        'Renewal notice',
        'Your policy is due for renewal.\n'
            'Policy Number     - 5510/220981/01/7734\n'
            'Renewal Premium   - Rs 14,500\n'
            'Due Date          - 10/02/2027',
      );
      expect(r?.policyRefLast4, '7734');
    });
  });

  group('premium choice', () {
    test('"Previous Premium" is never the premium', () {
      final r = _read(
        _uae,
        'Renewal notice',
        'Your policy MT-5501207 is due for renewal on 01/02/2027.\n'
            'Previous Premium: AED 2,000.00\n'
            'Renewal Premium: AED 2,150.00',
      );
      expect(r?.premiumMinor, 215000);
    });
  });

  group('refund claims that are not insurance', () {
    test('an airline refund claim', () {
      final r = _read(
        'Sample Air <noreply@sampleair.example>',
        'Your refund claim has been approved',
        'Your refund claim for PNR QWE123 has been approved.\n'
            'Refund amount: Rs.3,200.00 will be credited in 7 working days.\n'
            'Claim reference: 551230981',
      );
      expect(r, isNull);
    });

    test('a shop refund claim', () {
      final r = _read(
        'Sample Shop <orders@sampleshop.example>',
        'Refund claim update',
        'Your refund claim for order no 40-1182290 has been approved. '
            'AED 120.00 will be credited to your card.\n'
            'Claim ID: RF7781203',
      );
      expect(r, isNull);
    });

    test('guard: a travel insurer claim for a cancelled flight stays', () {
      final r = _read(
        _uae,
        'Travel claim update',
        'Your travel insurance claim CLM-5510283 under policy TR-7720931 '
            'for the cancelled flight has been approved for AED 1,400.00.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.approved);
    });
  });
}
