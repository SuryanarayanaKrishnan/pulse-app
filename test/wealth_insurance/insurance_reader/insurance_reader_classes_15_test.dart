// Miss classes found by the fifteenth fresh held-out batch (#749),
// written here in new wording so the rules are general capabilities, not
// patches tuned to the corpus: every channel read as one plain text
// (WhatsApp *bold* marks, emoji and arrows; an HTML mail's Outlook
// comments, styles and hidden preheader; side by side table cells; one
// line text messages with bar separated fields, dotted masks and short
// words, from bare UAE sender IDs); kind precedence (expired unrenewed
// against renewal due, "now cancelled / closed" against issued, an advance
// auto-debit notice against paid, a paid claim against a premium paid);
// the insurer from the text's brand over a loose sender match, WhatsApp
// business names, Bajaj Life and ABSLI; four wheeler cover as motor;
// gateway receipts laid out as cards; other ISO currencies; government
// scheme debits. Each group also holds overreach guards.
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

String? _iso(dynamic d) => d == null
    ? null
    : '${d.year}-${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';

String _outlook(String inner) =>
    '<!DOCTYPE html><html><head><meta charset="utf-8">'
    '<style>td{padding:2px}.x{color:#333}</style></head><body>\n'
    '<div style="display:none;max-height:0">Your account update</div>\n'
    '<!--[if mso]><table width="640"><tr><td><![endif]-->\n'
    '$inner\n'
    '<!--[if mso]></td></tr></table><![endif]-->\n'
    '<p style="font-size:10px">Manage preferences | Privacy</p>'
    '</body></html>';

void main() {
  group('WhatsApp business messages', () {
    test('receipt with bold figures, emoji and no subject', () {
      final r = _read(
        'Sample Health Cover ✓ <WhatsApp Business>',
        '',
        '🙏 *Thank you, Meera!*\n\n'
            'We got *₹ 12,480.00* towards your health policy *HP55120934*.\n\n'
            '🗓️ Paid on: 02/12/2026\n\n— Care Health Insurance',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'Care Health');
      expect(r?.premiumMinor, 1248000);
      expect(r?.currency, 'INR');
      expect(r?.policyRefLast4, '0934');
      expect(_iso(r?.paidOn), '2026-12-02');
    });

    test('claim status and bare amount lines in bold', () {
      final r = _read(
        'HDFC ERGO <WhatsApp>',
        '',
        'Hello Arjun 👋\n\nYour claim on policy *2311445566778899*:\n\n'
            'Status: *approved and settled*\nAmount: *₹ 18,240.00*',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.insurer, 'HDFC ERGO');
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.claimAmountMinor, 1824000);
      expect(r?.currency, 'INR');
    });

    test('policy ready with an arrow between the two dates', () {
      final r = _read(
        'Tata AIG <WhatsApp Business>',
        '',
        '🚘 Your *bike insurance* is ready!\n\n'
            '*Policy no:* TA/2026/77410038\n'
            '*Valid:* 3 January 2027 → 2 January 2028\n\n'
            'Policy_Document_TA.pdf',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.insurer, 'Tata AIG');
      expect(r?.policyKind, PolicyKind.motor);
      expect(_iso(r?.startOn), '2027-01-03');
      expect(_iso(r?.renewsOn), '2028-01-02');
      expect(r?.policyRefLast4, '0038');
    });

    test('a bold first line reads as the subject', () {
      final r = _read(
        'Sample Takaful <WhatsApp Business>',
        '',
        '🔔 *Motor renewal due 18-Feb-2027 | Policy SKT-7730154 | AED 2,940.00*\n\n'
            'Dear customer, your renewal notice is in your inbox.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(_iso(r?.renewsOn), '2027-02-18');
      expect(r?.premiumMinor, 294000);
      expect(r?.policyRefLast4, '0154');
    });

    test('guard: an emoji promo with bold offers stays out', () {
      final r = _read(
        'Sample Insure ✓ <WhatsApp Business>',
        '',
        '🔥 *Flat 20% off* on car insurance this week!\n\n'
            'Plans *starting at ₹2,099*. Buy now 👉 sample.example/car\n\n'
            '_Reply STOP to opt out_',
      );
      expect(r, isNull);
    });

    test('guard: masks, file names and footnote stars are kept', () {
      expect(plainChannelText('policy ******6552'), 'policy ******6552');
      expect(
        plainChannelText('Policy_Schedule_2026.pdf'),
        'Policy_Schedule_2026.pdf',
      );
      expect(plainChannelText('*T&C apply'), '*T&C apply');
      expect(plainChannelText('Status: *settled*'), 'Status: settled');
    });
  });

  group('HTML shells and side by side cells', () {
    test('Outlook comment wrapper, styles and preheader are not the mail', () {
      final r = _read(
        'Sample Life <service@samplelife.co.in>',
        'Your policy has lapsed',
        _outlook(
          '<p>Dear customer,</p><p>The premium of ₹14,200.50 due on '
          '05.09.2026 for policy 55102318 was not paid within the grace '
          'period. Your policy has now lapsed.</p><p>Sample Life</p>',
        ),
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
      expect(r?.policyRefLast4, '2318');
    });

    test('label and value cells with no colon', () {
      final r = _read(
        'Sample Insurance <care@sampleinsure.ae>',
        'Premium received',
        _outlook(
          '<p>We confirm receipt of your premium.</p><table>'
          '<tr><td>Policy number</td><td>HM-26-0049917</td></tr>'
          '<tr><td>Amount received</td><td>AED 1,105.00</td></tr>'
          '<tr><td>Received on</td><td>14/12/2026</td></tr></table>',
        ),
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 110500);
      expect(r?.policyRefLast4, '9917');
      expect(_iso(r?.paidOn), '2026-12-14');
    });

    test('"Label | value" field rows inside HTML paragraphs', () {
      final r = _read(
        'Sample Life <welcome@samplelife.co.in>',
        'Welcome to Sample Life',
        _outlook(
          '<p>Welcome aboard. Your savings plan has been issued.</p>'
          '<p>Policy No. | 880014562271</p>'
          '<p>Date of commencement | 02-Dec-2026</p>'
          '<p>Annual premium | INR 60,000.00</p>',
        ),
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyRefLast4, '2271');
      expect(r?.premiumMinor, 6000000);
    });

    test('guard: an HTML promo in the same shell stays out', () {
      final r = _read(
        'Sample Insure <offers@sampleinsure.ae>',
        'Protect your family today',
        _outlook(
          '<p>Plans starting at AED 99 a month. Get a free quote now.</p>'
          '<p>Limited time offer, buy online today.</p>',
        ),
      );
      expect(r, isNull);
    });
  });

  group('text messages', () {
    test('bar separated fields from a bare UAE sender ID', () {
      final r = _read(
        'SAMPLEINS',
        '',
        'Reminder: Salama motor Pol ...4471 | Due 09-Mar-2027 | Amt AED 1,830 | '
            'Renew: sample.example/renew',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.insurer, 'Salama');
      expect(r?.policyRefLast4, '4471');
      expect(_iso(r?.renewsOn), '2027-03-09');
      expect(r?.premiumMinor, 183000);
      expect(r?.currency, 'AED');
    });

    test('a dotted mask before the last digits', () {
      final r = _read(
        'ADNIC',
        '',
        'Your policy ...8820 with ADNIC has been cancelled w.e.f. '
            '02/12/2026. Refund of Dhs 410 will follow.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.policyRefLast4, '8820');
      expect(r?.endReason, PolicyEndReason.cancelled);
    });

    test('claim "is paid" is the claim, not a premium', () {
      final r = _read(
        'VM-SAMPLE',
        '',
        'Claim 5501928374 under policy XXXX3310 is paid for ₹21,500.00. '
            '-Star Health',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.claimAmountMinor, 2150000);
    });

    test('a government scheme debit names its insurer', () {
      final r = _read(
        'VM-SBANKS',
        '',
        'Rs 20.00 debited from a/c XX7710 on 01-06-2026 towards PMSBY '
            'renewal, insurer The New India Assurance Co. Ltd. -Sample Bank',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'New India Assurance');
      expect(r?.premiumMinor, 2000);
      expect(_iso(r?.paidOn), '2026-06-01');
    });

    test('a broker text signed with its brand', () {
      final r = _read(
        'VM-PLCYBZ',
        '',
        'We have received Rs. 4,210.00 on 3 Dec 2026 for your ICICI Lombard '
            'car insurance purchase. Your policy will be issued shortly. '
            '-Team Policybazaar',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'ICICI Lombard');
      expect(r?.premiumMinor, 421000);
    });

    test('guard: a lone "Label | value" row and a pipe table stay tables', () {
      expect(splitBarFields('Premium | Rs 4,000'), 'Premium | Rs 4,000');
      const table =
          'Policy No | Plan | Premium\n55001234 | Health Plus | Rs 4,000';
      expect(splitBarFields(table), table);
      expect(
        splitBarFields('Pol XXXX1234 | Due 01-Jan-2027 | Amt Rs 900'),
        'Pol XXXX1234\nDue 01-Jan-2027\nAmt Rs 900',
      );
    });

    test('guard: a dotted leader before a figure is no mask', () {
      final t = plainChannelText('Premium payable ...... 1500');
      expect(t, 'Premium payable ...... 1500');
      expect(plainChannelText('Call us... 1800 200'), 'Call us... 1800 200');
    });

    test('guard: a promo text from a bare sender ID stays out', () {
      final r = _read(
        'SAMPLEINS',
        '',
        'Car insurance from AED 650 | Get a free quote | Offer valid till 31 Jan',
      );
      expect(r, isNull);
    });
  });

  group('kind precedence', () {
    test('expired and not renewed has ended, with its expiry date', () {
      final r = _read(
        'Sample General Insurance <service@samplegeneral.co.in>',
        'Your policy has expired',
        'Dear customer,\n\nYour motor policy 44120098 with Sample General '
            'expired on 30 November 2026 and was not renewed. You are '
            'currently not covered.\n\nRenew online to restore cover.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(_iso(r?.renewsOn), '2026-11-30');
      // Expiry is neither a cancellation, a lapse nor a surrender.
      expect(r?.endReason, isNull);
    });

    test('guard: a policy that will expire is a renewal due', () {
      final r = _read(
        'Sample General Insurance <service@samplegeneral.co.in>',
        'Renewal reminder',
        'Your motor policy 44120098 will expire on 30 January 2027. If you '
            'do not renew, you are not covered after that day. Renewal '
            'premium: Rs 7,200.00',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(_iso(r?.renewsOn), '2027-01-30');
    });

    test('"under cancellation and now closed" has ended', () {
      final r = _read(
        'Sample Insurance <care@sampleinsure.ae>',
        'Policy cancellation',
        'The Home policy HOM/2026/551902 issued by Sample Insurance is '
            'under cancellation and now closed effective 01-Dec-2026.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.cancelled);
    });

    test('guard: a mandate that is now cancelled ends no policy', () {
      final r = _read(
        'Sample Life <service@samplelife.co.in>',
        'Mandate update',
        'The auto debit mandate for your policy 66120045 is now cancelled. '
            'Your next premium of Rs 3,100.00 is due on 10/01/2027.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });

    test('an advance auto-debit notice is a renewal due', () {
      final r = _read(
        'Sample Life <service@samplelife.co.in>',
        'Upcoming premium debit',
        'Your renewal premium for policy 77120556 will be auto-debited '
            'through e-NACH.\nPremium amount: INR 9,450.00\n'
            'Due date: 12th January 2027',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(_iso(r?.renewsOn), '2027-01-12');
      expect(r?.premiumMinor, 945000);
    });

    test('guard: a debit that went through e-NACH is paid', () {
      final r = _read(
        'Sample Life <service@samplelife.co.in>',
        'Premium received',
        'Your renewal premium of INR 9,450.00 for policy 77120556 was '
            'debited through e-NACH on 12/01/2027.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
    });
  });

  group('insurer and cover names', () {
    test('Bajaj Life and ABSLI by their own short names', () {
      final a = _read(
        'Service <service@lifemail.example>',
        'Premium receipt',
        'Bajaj Life acknowledges your premium of Rs 5,400.00 for policy '
            '41022018, received on 01/12/2026.',
      );
      expect(a?.insurer, anyOf('Bajaj Allianz Life', 'Bajaj Life'));
      final b = _read(
        'ABSLI <welcome@lifeinsurance.adityabirlacapital.com>',
        'Policy issued',
        'Your savings plan from ABSLI has been issued.\n'
            'Policy no: 5520117734',
      );
      expect(b?.insurer, 'Aditya Birla Sun Life Insurance');
    });

    test('the text names the insurer over a loosely fitting header', () {
      final r = _read(
        'VM-INSURA',
        '',
        'Great news! Al Sagr National Insurance has issued your car '
            'insurance policy P/06/2026/551102. Cover starts: 4 Jan 2027.',
      );
      expect(r?.insurer, 'Al Sagr');
    });

    test('four wheeler cover is motor', () {
      final r = _read(
        'Sample General Insurance <service@samplegeneral.co.in>',
        'Payment received',
        'We have received ₹8,100.00 for your four wheeler insurance policy '
            '7710055123 on 01/12/2026.',
      );
      expect(r?.policyKind, PolicyKind.motor);
    });

    test('guard: a four wheeler loan is no insurance', () {
      final r = _read(
        'Sample Bank <alerts@samplebank.example>',
        'EMI due',
        'Your four wheeler loan EMI of ₹18,000 is due on 05/01/2027.',
      );
      expect(r, isNull);
    });
  });

  group('gateway receipts, currencies', () {
    test('figure over "Paid to <insurer>" in a card layout', () {
      final r = _read(
        'Sample Pay <no-reply@samplepay.example>',
        'Payment successful',
        '<html><body><div><div>Payment Successful</div></div>'
            '<div><div>Rs 9,300.00</div><div>Paid to Star Health and Allied '
            'Insurance Co. Ltd.</div></div><div><div>Paid on</div><div>'
            '11/12/2026</div></div></body></html>',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'Star Health');
      expect(r?.premiumMinor, 930000);
    });

    test('guard: a card layout paid to a utility stays out', () {
      final r = _read(
        'Sample Pay <no-reply@samplepay.example>',
        'Payment successful',
        'Payment Successful\nRs 2,300.00\nPaid to Sample Electricity Board\n'
            'Paid on 11/12/2026',
      );
      expect(r, isNull);
    });

    test('a travel claim paid in Singapore dollars', () {
      final r = _read(
        'HDFC ERGO <claims@hdfcergo.com>',
        'Travel claim update',
        'Your claim for baggage delay under Travel policy 2317001122 has '
            'been paid.\nPaid amount: SGD 410.00 (credited as Rs 26,400 at '
            'the exchange rate on the payment date)',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.currency, 'SGD');
      expect(r?.claimAmountMinor, 41000);
    });

    test('guard: a lowercase word is no currency code', () {
      final r = _read(
        'Sample Insurance <care@sampleinsure.ae>',
        'Premium received',
        'We have received your premium of AED 500.00 for policy 99120071. '
            'Our cad 300 drawings team says hello.',
      );
      expect(r?.currency, 'AED');
      expect(r?.premiumMinor, 50000);
    });
  });
}
