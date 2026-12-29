import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the sixteenth unseen batch (#752), written as
/// fresh variants in new wording (not copies of the batch): HTML advices
/// laid out as definition lists, or as a heading row over a value row with
/// one cell per source line, under a hidden preheader; Islamic deposits
/// (Murabaha, Wakala, Tawarruq) in SMS, WhatsApp and HTML lists; rates with
/// a space before "%", three decimals or a "p.a." label; deposit numbers as
/// "TD/1234/5678", bullet masks, "Contract No." and "Deal Reference";
/// upper case DD-MON-YYYY dates in bar-joined SMS fields; net proceeds
/// after TDS in a PDF's two-column rows; renewal-by-default notices; a
/// chat number's country; and a bare last four under a number label. Each
/// class has an overreach guard. Synthetic only: made-up names, numbers
/// and amounts.

DepositAdvice? _read(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

/// The fields as "kind|bank|country|currency|principal|rate|start|maturity|
/// maturity amount|last4", null for a field the advice leaves empty.
String _fields(DepositAdvice a) => [
  a.kind.name,
  a.bank,
  a.country,
  a.currency,
  a.principalMinor,
  a.rateBps,
  a.startOn,
  a.maturesOn,
  a.maturityAmountMinor,
  a.last4,
].map((v) => v?.toString() ?? 'null').join('|');

void main() {
  group('HTML definition lists and heading rows', () {
    test('a closure advice as a <dl>, terms over their values', () {
      final a = _read(
        'Bajaj Finance <fd.updates@bajajfinserv.in>',
        'Deposit closure advice',
        '<html><body><p>Dear Customer,</p>'
            '<p>Your FD was closed prematurely on 03-DEC-2026 at your '
            'request.</p>\n<dl>\n  <dt>Deposit No.</dt>\n'
            '  <dd>40021187730041</dd>\n  <dt>Original Principal</dt>\n'
            '  <dd>INR 3,10,000</dd>\n  <dt>Opened On</dt>\n'
            '  <dd>11-AUG-2026</dd>\n  <dt>Net Proceeds</dt>\n'
            '  <dd>INR 3,14,882.40</dd>\n</dl></body></html>',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'closed|Bajaj Finance|IN|INR|31000000|null|2026-08-11|null|'
        '31488240|0041',
      );
    });

    test('a matured advice as a heading row over a value row, one cell '
        'per source line, under an insurance-worded hidden preheader', () {
      final a = _read(
        'Mashreq <alerts@mashreq.com>',
        'Maturity proceeds credited',
        '<html><head><style>td{padding:4px}</style></head><body>\n'
            '<div style="display:none;max-height:0;overflow:hidden">'
            'Important information about your cover</div>\n'
            '<p>Your Time Deposit has matured and the proceeds were '
            'credited.</p>\n<table><tr>\n<th>Deposit Account</th>\n'
            '<th>Deposit Amount</th>\n<th>Rate</th>\n<th>Maturity Date</th>\n'
            '<th>Amount Credited</th>\n</tr><tr>\n<td>****5521</td>\n'
            '<td>AED 210,000.00</td>\n<td>3.875%</td>\n'
            '<td>14 December 2026</td>\n<td>AED 218,137.50</td>\n'
            '</tr></table></body></html>',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'matured|Mashreq|AE|AED|21000000|388|null|2026-12-14|21813750|5521',
      );
    });

    test('guard: a rates table in a <dl> is no advice', () {
      final a = _read(
        'Mashreq <offers@mashreq.com>',
        'New deposit rates this week',
        '<html><body><p>Book a fixed deposit today.</p><dl>'
            '<dt>3 months</dt><dd>4.10%</dd><dt>12 months</dt>'
            '<dd>4.35%</dd></dl></body></html>',
      );
      expect(a, isNull);
    });
  });

  group('Islamic deposits in every channel', () {
    test('a Murabaha deposit opened, by SMS with ";" fields', () {
      final a = _read(
        'AjmanBank',
        '',
        'Dear Customer, your Murabaha Deposit is now active. Deal '
            'Reference: xxxx-xxxx-4410; Investment Amount: AED150,000.00; '
            'Profit Rate: 4.10% p.a.; Value Date: 02/12/2026; Maturity On: '
            '02/12/2027; Expected Maturity Amount: AED156,150.00 - Ajman Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Ajman Bank|AE|AED|15000000|410|2026-12-02|2027-12-02|'
        '15615000|4410',
      );
    });

    test('a Wakala deposit renewed, by WhatsApp with bold labels', () {
      final a = _read(
        'Al Hilal Bank <whatsapp:+97142000000>',
        '',
        '*Wakala Deposit Renewed* 🏦\nYour Wakala Deposit matured and has '
            'been renewed automatically.\n\n*Contract No.:* 7300418827123\n'
            '*Amount Deposited:* AED 88,000.00\n• Profit Rate: 3.60% p.a.\n'
            '• Tenure: 365 days\n- Al Hilal Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'renewed|Al Hilal Bank|AE|AED|8800000|360|null|null|null|7123',
      );
    });

    test('a Tawarruq deposit notice as an HTML list with dashes', () {
      final a = _read(
        'Dubai Islamic Bank <deposits@dib.ae>',
        'Your deposit is maturing soon',
        '<html><body><p>Your Tawarruq Deposit is maturing soon and will be '
            'renewed automatically for the same tenure unless you instruct '
            'us otherwise.</p><ul><li>Deposit Number &ndash; <span>'
            'xxxx-xxxx-9031</span></li><li>Investment Amount &ndash; <span>'
            'Dhs 61,000</span></li><li>Profit Rate &ndash; <span>4.25% p.a.'
            '</span></li><li>Maturity Date &ndash; <span>20-JAN-2027</span>'
            '</li></ul></body></html>',
      );
      expect(a, isNotNull);
      expect(a!.renewalNotice, isTrue);
      expect(
        _fields(a),
        'renewed|Dubai Islamic Bank|AE|AED|6100000|425|null|2027-01-20|'
        'null|9031',
      );
    });

    test('guard: a Murabaha home finance mail is no deposit', () {
      final a = _read(
        'Ajman Bank <alerts@ajmanbank.ae>',
        'Murabaha home finance instalment',
        'Your Murabaha home finance instalment of AED 6,200.00 is due on '
            '05/01/2027. Finance account xxxx-xxxx-7712.',
      );
      expect(a, isNull);
    });
  });

  group('rates, numbers and dates', () {
    test('"Interest rate p.a." over "4.750%", "TD/0049/5445" number', () {
      final a = _read(
        'Punjab National Bank <alerts@pnb.co.in>',
        'Term Deposit opened',
        'Your Term Deposit has been opened.\n\n'
            'Deposit No.\tTD/0081/7310\n'
            'Principal: Rs 2,40,000\n'
            'Interest rate p.a.\t6.750 %\n'
            'Deposit Date: 2026-12-04\n'
            'Maturity Date: 2027-12-04\n',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Punjab National Bank|IN|INR|24000000|675|2026-12-04|'
        '2027-12-04|null|7310',
      );
    });

    test('guard: a penalty rate p.a. is never the deposit rate', () {
      final a = _read(
        'Punjab National Bank <alerts@pnb.co.in>',
        'Term Deposit opened',
        'Your Term Deposit has been opened.\n\n'
            'Deposit No.: TD/0081/7310\n'
            'Principal: Rs 2,40,000\n'
            'Penalty rate p.a.: 1.00%\n'
            'Deposit Date: 2026-12-04\n',
      );
      expect(a, isNotNull);
      expect(a!.rateBps, isNull);
    });

    test('guard: a date written with slashes is no deposit number', () {
      final a = _read(
        'Punjab National Bank <alerts@pnb.co.in>',
        'Term Deposit opened',
        'Your Term Deposit of Rs 50,000 has been opened on 15/12/2026.',
      );
      expect(a?.last4, isNull);
    });

    test('bar-joined SMS fields with upper case DD-MON-YYYY and a '
        'footer glued to the last one', () {
      final a = _read(
        'AX-UTKSFB',
        '',
        'Utkarsh Small Finance Bank: your Fixed Deposit will mature shortly '
            'and will roll over on maturity as per your instructions. '
            'Receipt No. xxxx-xxxx-2207 | Amount INR 1,50,000 | Rate (p.a.) '
            '8.85% p.a. | Start Date 10-JUN-2025 | Maturity On 10-JAN-2027 '
            'T&C apply',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'renewed|Utkarsh Small Finance Bank|IN|INR|15000000|885|'
        '2025-06-10|2027-01-10|null|2207',
      );
    });

    test('guard: a bar row of bare cells stays one line', () {
      final a = _read(
        'CBI <alerts@cbiuae.com>',
        '',
        'Your deposit matures on 7th Jan 2027.\n\n'
            'Deposit XXXXXXXX5150 | Dhs. 60,000.00 | current rate 4.00% p.a.'
            '\n\nIf we don\'t hear from you, it will be rolled over for another '
            '6 months.\n\nCommercial Bank International',
      );
      expect(a, isNotNull);
      expect(a!.principalMinor, 6000000);
      expect(a.last4, '5150');
    });
  });

  group('PDF two-column field rows and net proceeds after TDS', () {
    test('"Label : value Label : value" rows read one field each', () {
      final a = _read(
        'Shriram Finance <fd@shriramfinance.in>',
        'Deposit confirmation',
        'DEPOSIT CONFIRMATION\nYour new Corporate Fixed Deposit has been '
            'created.\nTD Account No : TD/5120/0083 Amount : INR 4,20,000.00\n'
            'Interest Rate : 8.150% Start Date : 09Dec2026\n'
            'Tenure : 36 Months Debited from A/c : XXXX7720\n',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Shriram Finance|IN|INR|42000000|815|2026-12-09|null|null|0083',
      );
    });

    test('net proceeds after a TDS figure on the same PDF row', () {
      final a = _read(
        'Bajaj Finance <fd@bajajfinserv.in>',
        'Maturity advice',
        'MATURITY ADVICE\nYour Fixed Deposit reached maturity and was paid '
            'out.\nFD Number: ****6620\n'
            'Original Principal INR 5,00,000 Rate of Interest 8.25% per annum\n'
            'Value Date 2024-06-01 Matured On 2026-12-01\n'
            'TDS Deducted INR 8,421.10 Net Proceeds INR 5,81,220.75\n',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'matured|Bajaj Finance|IN|INR|50000000|825|2024-06-01|2026-12-01|'
        '58122075|6620',
      );
    });

    test('guard: a TDS certificate mail is no advice', () {
      final a = _read(
        'Bajaj Finance <fd@bajajfinserv.in>',
        'TDS certificate for your Fixed Deposit',
        'Please find attached the TDS certificate (Form 16A) for FD '
            '****6620. TDS Deducted INR 8,421.10.',
      );
      expect(a, isNull);
    });
  });

  group('renewal-by-default notices', () {
    test('"maturing soon ... unless you instruct us otherwise" is a '
        'renewal notice', () {
      final a = _read(
        'Standard Chartered <alerts@sc.com>',
        'Your deposit is maturing soon',
        'Your Fixed Deposit is maturing soon and will be renewed '
            'automatically for the same tenure unless you instruct us '
            'otherwise.\n\nTD Account No: xxxx-xxxx-3381\n'
            'Investment Amount: AED 75,000.00\nInterest Rate: 4.00%\n'
            'Due Date: 30 Dec 2026\n',
      );
      expect(a, isNotNull);
      expect(a!.renewalNotice, isTrue);
      expect(
        _fields(a),
        'renewed|Standard Chartered|AE|AED|7500000|400|null|2026-12-30|'
        'null|3381',
      );
    });

    test('guard: a reminder that asks for instructions stays out', () {
      final a = _read(
        'Standard Chartered <alerts@sc.com>',
        'Reminder: your deposit is maturing soon',
        'Your Fixed Deposit xxxx-xxxx-3381 of AED 75,000.00 is maturing '
            'soon. Kindly submit your maturity instructions. If no '
            'instruction is received it will be renewed automatically.',
      );
      expect(a, isNull);
    });
  });

  group('a chat number\'s country and a bare last four', () {
    test('a global bank on WhatsApp from +971 is a UAE deposit', () {
      final a = _read(
        'Standard Chartered <whatsapp:+97143000000>',
        '',
        '*Deposit Matured* 💰\nYour Term Deposit reached maturity and was '
            'paid out.\nContract Reference: WK-8820017755\n'
            'Principal - *US\$ 40,000.00*\nROI - *3.10 %*\n'
            'Matured On:* 01-12-2026\nNet Amount Paid:* US\$ 41,240.00\n',
      );
      expect(a, isNotNull);
      expect(a!.country, 'AE');
      expect(a.currency, 'USD');
      expect(a.rateBps, 310);
      expect(a.last4, '7755');
    });

    test('guard: another country\'s chat number names no country', () {
      final a = _read(
        'Standard Chartered <whatsapp:+442070000000>',
        '',
        'Your Term Deposit reached maturity and was paid out.\n'
            'Contract Reference: WK-8820017755\nPrincipal: US\$ 40,000.00\n'
            'Matured On: 01-12-2026\nNet Amount Paid: US\$ 41,240.00\n',
      );
      expect(a, isNotNull);
      expect(a!.country, '');
    });

    test('"FD A/c No." over "3368": the last four', () {
      final a = _read(
        'Bajaj Finance <fd@bajajfinserv.in>',
        'Maturity proceeds credited',
        'Your Corporate Fixed Deposit reached maturity and was paid out.\n'
            'FD A/c No.\n4471\nPrincipal\nRs.2,00,000.00\nMatured On\n'
            '1st December 2026\nNet Proceeds\nRs.2,16,420.00\n',
      );
      expect(a, isNotNull);
      expect(a!.last4, '4471');
    });

    test('guard: a bare four-digit branch code is no last four', () {
      final a = _read(
        'Bajaj Finance <fd@bajajfinserv.in>',
        'Maturity proceeds credited',
        'Your Corporate Fixed Deposit reached maturity and was paid out.\n'
            'Branch Code\n4471\nPrincipal\nRs.2,00,000.00\nMatured On\n'
            '1st December 2026\nNet Proceeds\nRs.2,16,420.00\n',
      );
      expect(a?.last4, isNull);
    });
  });
}
