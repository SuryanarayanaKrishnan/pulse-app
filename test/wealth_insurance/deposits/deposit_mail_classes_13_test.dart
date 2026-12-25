import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/deposit_banks.dart';
import 'package:pulse/core/engine/deposit_mail.dart';

/// FD advice classes from the thirteenth unseen batch (#741), written as
/// fresh variants in new wording (not copies of the batch): app booking
/// cards with the amount, "You will get" and the maturity on lines of their
/// own; corporate FD acceptance letters with a periodic payout; bilingual
/// SMS in Hindi, Malayalam and Arabic, with or without an English half;
/// replies quoting a bank's placement; terse "FD of X booked. Rate Y.
/// Matures Z" alerts; India Post time deposit account numbers; "renewed
/// ... p.a. until DATE"; and SMS signed with a short brand ("-Unity Bank").
/// Each class has an overreach guard where one applies. Synthetic only:
/// made-up names, numbers and amounts.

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
  group('app booking cards: amount, "You will get" and maturity on lines of their own', () {
    test('labels over values, maturity under its own label', () {
      final a = _read(
        'Jana Small Finance Bank <fd@janabank.com>',
        'FD booked',
        'Your Fixed Deposit is now active\n\nAmount invested\n₹2,50,000\n\nInterest rate\n8.25% p.a.\n\nMaturity amount\n₹2,95,120.40\n\nMaturity date\n12 Jan 2029\n\nFD number ••••7711',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Jana Small Finance Bank|IN|INR|25000000|825|null|2029-01-12|29512040|7711',
      );
    });
    test('"You invested", "You\'ll receive" over "on DATE", facts split by bullets', () {
      final a = _read(
        'ESAF Small Finance Bank <care@esafbank.com>',
        'Your FD is live',
        'Your FD is live!\nYou invested\n₹40,000.00\nYou\'ll receive\n₹45,880.00\non 3 March 2028\nRate 7.75% p.a. • Started 3 Sep 2026 • FD ••••2290',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|ESAF Small Finance Bank|IN|INR|4000000|775|2026-09-03|2028-03-03|4588000|2290',
      );
    });
    test('"by DATE" under the amount, the rate on a short line', () {
      final a = _read(
        'Suryoday Small Finance Bank <hello@suryodaybank.com>',
        '🎉 FD created',
        'Woohoo! Your FD is up and running.\n\nInvested\nRs. 1,20,000\n\nYou will get\nRs. 1,41,006.10\nby 15 Jun 2028\n\nBooked on 15 Dec 2026 • FD no. XX4420\nGrowing at 8.10% p.a.',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Suryoday Small Finance Bank|IN|INR|12000000|810|2026-12-15|2028-06-15|14100610|4420',
      );
    });
    test('guard: a rate promotion laid out like a card', () {
      expect(
        _read(
          'Unity Bank <hello@theunitybank.com>',
          'FD rates are live',
          'Our FD rates are live! Earn up to 9.00% p.a.\nInvested\n₹1,00,000\nYou will get\n₹1,30,000\non maturity\nBook your FD now in the app.',
        ),
        isNull,
      );
    });
  });
  group(
    'corporate FD acceptance letters and receipts with periodic payout',
    () {
      test('"We have accepted your deposit" with half yearly payout', () {
        final a = _read(
          'Bajaj Finance <fd@bajajfinserv.in>',
          'Deposit acceptance advice',
          'Dear Customer,\nWe have accepted your deposit with Bajaj Finance Limited.\nFDR No.: 40017755\nDeposit amount: Rs. 3,00,000.00\nRate of interest: 8.35% p.a. (Half yearly payout)\nDeposit date: 10-11-2026\nMaturity date: 10-11-2029\nRegards',
        );
        expect(a, isNotNull);
        expect(
          _fields(a!),
          'opened|Bajaj Finance|IN|INR|30000000|835|2026-11-10|2029-11-10|null|7755',
        );
      });
      test('"We accepted your fixed deposit", a dashed receipt number', () {
        final a = _read(
          'Shriram Finance <deposits@shriramfinance.in>',
          'Fixed Deposit receipt',
          'Thank you. We accepted your fixed deposit.\nReceipt no. SFL-88231945\nPrincipal: Rs. 50,000\nInterest: 8.60% (Monthly payout)\nStart: 01/12/2026\nMaturity: 01/12/2028',
        );
        expect(a, isNotNull);
        expect(
          _fields(a!),
          'opened|Shriram Finance|IN|INR|5000000|860|2026-12-01|2028-12-01|null|1945',
        );
      });
      test('guard: an application accepted, still waiting on funds', () {
        expect(
          _read(
            'Bajaj Finance <fd@bajajfinserv.in>',
            'Application received',
            'We have accepted your deposit application. Your FD will be booked once the funds are realised.',
          ),
          isNull,
        );
      });
    },
  );
  group('bilingual SMS: the English or number tokens decide', () {
    test('Hindi then English', () {
      final a = _read(
        'AD-SBIINB',
        '',
        'आपकी सावधि जमा XX4471 Rs. 2,00,000.00 7.10% ब्याज पर खोली गई। परिपक्वता 05/06/2028। / Your FD XX4471 for Rs. 2,00,000.00 at 7.10% opened, maturity 05/06/2028. -SBI',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|State Bank of India|IN|INR|20000000|710|null|2028-06-05|null|4471',
      );
    });
    test('Arabic then English', () {
      final a = _read(
        'ENBD',
        '',
        'تم فتح وديعتك الثابتة رقم XXXX8812 بمبلغ 100,000 درهم. / Your Fixed Deposit XXXX8812 of AED 100,000.00 at 4.25% p.a. booked, maturing on 20-03-2027. -Emirates NBD',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Emirates NBD|AE|AED|10000000|425|null|2027-03-20|null|8812',
      );
    });
    test('Malayalam then English, "booked;"', () {
      final a = _read(
        'VM-FEDBNK',
        '',
        'നിങ്ങളുടെ FD XX3390 Rs.75,000 7.40% / Your FD XX3390 for Rs.75,000 at 7.40% booked; matures 11/11/2027 -Federal Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Federal Bank|IN|INR|7500000|740|null|2027-11-11|null|3390',
      );
    });
    test('Hindi only, "खोली गई"', () {
      final a = _read(
        'AD-SBIINB',
        '',
        'आपकी FD XX1234 Rs. 50,000.00 @ 7.10% पर खोली गई, परिपक्वता 12/12/2027 -SBI',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|State Bank of India|IN|INR|5000000|710|null|2027-12-12|null|1234',
      );
    });
    test('Hindi only, "बुक की गई" with "परिपक्वता तिथि"', () {
      final a = _read(
        'JD-PNBSMS',
        '',
        'प्रिय ग्राहक, सावधि जमा (FD) खाता XX5566 Rs.1,25,000 7.00% पर बुक की गई। परिपक्वता तिथि 01-01-2029. -PNB',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Punjab National Bank|IN|INR|12500000|700|null|2029-01-01|null|5566',
      );
    });
    test('Arabic only, "تم فتح وديعة ثابتة"', () {
      final a = _read(
        'Emirates NBD <alerts@emiratesnbd.com>',
        'وديعة ثابتة',
        'تم فتح وديعة ثابتة رقم XXXX1234 بمبلغ AED 50,000.00 بنسبة 4.00% تاريخ الاستحقاق 12/12/2027',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Emirates NBD|AE|AED|5000000|400|null|2027-12-12|null|1234',
      );
    });
    test('Malayalam only, "ആരംഭിച്ചു"', () {
      final a = _read(
        'JD-SIBSMS',
        '',
        'നിങ്ങളുടെ FD XX7788 Rs.2,00,000 7.25% പലിശയിൽ ആരംഭിച്ചു. കാലാവധി 10/10/2028. -South Indian Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|South Indian Bank|IN|INR|20000000|725|null|2028-10-10|null|7788',
      );
    });
    test('guard: a Hindi rate promotion', () {
      expect(
        _read('AD-SBIINB', '', 'FD दरें अब 7.25% तक! आज ही FD खोलें। -SBI'),
        isNull,
      );
    });
    test('guard: a bilingual request not yet booked', () {
      expect(
        _read(
          'AD-SBIINB',
          '',
          'आपकी FD का अनुरोध प्राप्त हुआ / Your FD request XX4471 for Rs. 2,00,000 is received and will be booked once funds are realised. -SBI',
        ),
        isNull,
      );
    });
  });
  group('replies quoting a bank\'s placement', () {
    test('a customer\'s reply quoting a co-operative bank', () {
      final a = _read(
        'Ramesh K <ramesh.k@gmail.com>',
        'Re: FD placement',
        'Got it, thanks!\n\nOn Dec 2, 2026 at 10:02 AM, Cosmos Co-operative Bank wrote:\n> We confirm placement of Fixed Deposit No. 0031200098812 for Rs. 2,00,000/- for 2 years at 7.60% p.a. from 01.12.2026, maturing on 01.12.2028.\n> Cosmos Co-operative Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Cosmos Co-operative Bank|IN|INR|20000000|760|2026-12-01|2028-12-01|null|8812',
      );
    });
    test('guard: a reply quoting a rate notice', () {
      expect(
        _read(
          'Friend <f@gmail.com>',
          'Re: FD?',
          'Should I open an FD? The rate is 7.5% and it matures in 2028.\n\nOn Dec 2, 2026, Saraswat Co-operative Bank wrote:\n> Our new FD rates: 7.60% p.a. for 2 years. Visit your branch.',
        ),
        isNull,
      );
    });
  });
  group('terse one-line openings', () {
    test('"FD of X booked. Rate Y. Matures Z"', () {
      final a = _read(
        'JD-HDFCBK',
        '',
        'FD of Rs 1,50,000 booked. Rate 7.25%. Matures 09/09/2027. FD ending 1180. -HDFC Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|HDFC Bank|IN|INR|15000000|725|null|2027-09-09|null|1180',
      );
    });
    test('"FD for INR X placed. ROI Y. Maturity Z"', () {
      final a = _read(
        'AX-ICICIB',
        '',
        'Done! FD for INR 80,000 placed. ROI 7.10%. Maturity 15-01-2028. FD XX6621 -ICICI Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|ICICI Bank|IN|INR|8000000|710|null|2028-01-15|null|6621',
      );
    });
    test('guard: "can be opened in minutes"', () {
      expect(
        _read(
          'JD-SBIINB',
          '',
          'Your FD can be opened in minutes. Book now at 7.10% p.a. -SBI',
        ),
        isNull,
      );
    });
    test('guard: an FD calculator SMS', () {
      expect(
        _read(
          'JD-UNITYB',
          '',
          'Unity Bank: FD calculator — invest ₹1,00,000 at 8.75%, get ₹1,19,000 in 2 years. Open now. -Unity Bank',
        ),
        isNull,
      );
    });
  });
  group('post office time deposit account numbers', () {
    test('the term in brackets before "account"', () {
      final a = _read(
        'India Post <noreply@indiapost.gov.in>',
        'TD account opened',
        'Your Post Office Time Deposit (3 Year TD) account 1199887766 has been opened on 02-12-2026 for Rs. 1,00,000.00.\nRate of interest: 7.10% p.a.\nMaturity date: 02-12-2029',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|India Post|IN|INR|10000000|710|2026-12-02|2029-12-02|null|7766',
      );
    });
    test('"(1-year) account no."', () {
      final a = _read(
        'India Post <noreply@indiapost.gov.in>',
        'TD account opened',
        'Your Post Office Time Deposit (1-year) account no. 5544332211 has been opened on 05-12-2026 for Rs. 20,000.00. Interest 6.90% p.a. Maturity date: 05-12-2027',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|India Post|IN|INR|2000000|690|2026-12-05|2027-12-05|null|2211',
      );
    });
  });
  group('renewed "... p.a. until DATE"', () {
    test('a UAE SMS that ends on a helpline', () {
      final a = _read(
        'ADCB',
        '',
        'Your Term Deposit ending 3301 was renewed for AED 75,000.00 at 4.10% p.a. until 02-Feb-2027. For help call 600 50 2030.',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'renewed|ADCB|AE|AED|7500000|410|null|2027-02-02|null|3301',
      );
    });
    test('a UAE SMS with a sign off', () {
      final a = _read(
        'Mashreq',
        '',
        'Fixed Deposit XXXX4420 renewed for AED 120,500 at 3.95% p.a. until 18 May 2027. Thank you for banking with us.',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'renewed|Mashreq|AE|AED|12050000|395|null|2027-05-18|null|4420',
      );
    });
  });
  group('short brand SMS signatures', () {
    test('"-Suryoday Bank" on a matured SMS', () {
      final a = _read(
        'JD-SURYDY',
        '',
        'FD A/c XX7781 matured on 10-Dec-26. Maturity amount INR 2,10,400.00 credited to your SB A/c XX0091. -Suryoday Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'matured|Suryoday Small Finance Bank|IN|INR|0|null|null|2026-12-10|21040000|7781',
      );
    });
    test('"-Utkarsh SFB"', () {
      final a = _read(
        'VK-UTKSFB',
        '',
        'FD XX2201 of Rs 60,000.00 opened at 8.50% p.a., maturity 12-12-2028. -Utkarsh SFB',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'opened|Utkarsh Small Finance Bank|IN|INR|6000000|850|null|2028-12-12|null|2201',
      );
    });
    test('"-Saraswat Co-op Bank"', () {
      final a = _read(
        'BZ-SARASW',
        '',
        'TD A/c XX5512 of Rs.1,00,000 renewed till 14/12/2027 at 7.25%. -Saraswat Co-op Bank',
      );
      expect(a, isNotNull);
      expect(
        _fields(a!),
        'renewed|Saraswat Co-operative Bank|IN|INR|10000000|725|null|2027-12-14|null|5512',
      );
    });
  });

  group('short brand names map only to one listed bank of that kind', () {
    test('brand plus "Bank", "SFB" or "Co-op Bank"', () {
      expect(
        depositBankForName('Unity Bank')?.name,
        'Unity Small Finance Bank',
      );
      expect(
        depositBankForName('Equitas SFB')?.name,
        'Equitas Small Finance Bank',
      );
      expect(
        depositBankForName('Cosmos Co-op Bank')?.name,
        'Cosmos Co-operative Bank',
      );
    });

    test('guard: a generic or unlisted brand names no bank', () {
      expect(depositBankForName('India Bank'), isNull);
      expect(depositBankForName('City Bank'), isNull);
      expect(depositBankForName('Nova Bank'), isNull);
      expect(depositBankForName('The Bank'), isNull);
    });

    test('guard: an unlisted signature leaves the bank empty', () {
      final a = detectDepositAdvice(
        from: 'JD-NOVABK',
        subject: '',
        body:
            'FD XX4410 of Rs 30,000.00 opened at 7.20% p.a., maturity '
            '12-12-2027. -Nova Bank',
      );
      expect(a, isNotNull);
      expect(a!.bank, isNot(contains('Small Finance')));
      expect(a.bank, isNot(contains('Co-operative')));
    });
  });
}
