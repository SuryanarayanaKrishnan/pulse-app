// Mail reader classes found on a real mailbox (#692), tested in new wording.
// The real mails were read once, labelled by hand and never kept: every
// mail here is synthetic, with made-up names and numbers, and none copies a
// real mail's wording.
//
// Insurance: a surrender paid or processed ends the policy (reason
// surrendered); a surrender request only received or acknowledged does not
// (the policy stays in force until the insurer processes it, so the reader
// leaves it alone); an out-of-office auto reply and a one-time code mail are
// never insurance events, whatever policy or claim number they quote.
//
// Fixed deposits: a public sector bank's one-line alerts ("will be rolled
// over on maturity", "TD A/C ... closed", "opened your NRI deposit"), often
// beside a Hindi line; "account/deposit" alone names no deposit.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/insurance_mail.dart';
import 'package:pulse/core/engine/mail_noise.dart';
import 'package:pulse/core/engine/mail_wealth.dart';

InsuranceMailResult? _ins(String from, String subject, String body) =>
    detectInsuranceMail(
      from: from,
      subject: subject,
      body: body,
      receivedAt: DateTime.utc(2026, 12, 20, 6),
    );

DepositAdvice? _dep(String from, String subject, String body) =>
    detectDepositAdvice(from: from, subject: subject, body: body);

void _ended(InsuranceMailResult? r, String last4) {
  expect(r, isNotNull);
  expect(r!.kind, InsuranceMailKind.policyEnded);
  expect(r.endReason, PolicyEndReason.surrendered);
  expect(r.policyRefLast4, last4);
  // An ended policy's mail carries no premium or renewal date.
  expect(r.premiumMinor, isNull);
  expect(r.renewsOn, isNull);
}

const _sbi = 'SBI <donotreply.alerts@alerts.sbi.bank.in>';
const _pnb = 'PNB <alerts@pnb.bank.in>';
const _bob = 'Bank of Baroda <alerts@bankofbaroda.bank.in>';
const _canara = 'Canara Bank <alerts@canarabank.bank.in>';
const _indian = 'Indian Bank <alerts@indianbank.bank.in>';
const _union = 'Union Bank <alerts@unionbankofindia.bank.in>';

ManualHolding _fd(String id, String bank, int principal) => ManualHolding(
  id: id,
  kind: DepositMeta.kind,
  name: bank,
  currency: 'INR',
  meta: DepositMeta(
    bank: bank,
    principalMinor: principal,
    rateBps: 700,
    startOn: const CalDate(2025, 12, 1),
    maturesOn: const CalDate(2027, 6, 1),
  ).toJson(),
);

void main() {
  group('insurance: surrender paid or processed ends the policy', () {
    test('payout for surrender credited to an account', () {
      _ended(
        _ins(
          'HDFC Life <service@hdfclife.com>',
          'Payout update for your policy',
          'Dear Policyholder,\n\nWe are glad to let you know that a payout of '
              'INR 2,345.67 for Surrender has been credited to your account '
              'ending 9182 against Policy No. 61728394.\n\nWarm regards,\n'
              'Customer Service',
        ),
        '8394',
      );
    });

    test('surrender payout transferred by NEFT', () {
      _ended(
        _ins(
          'SBI Life <info@sbilife.co.in>',
          'Surrender payout',
          'Dear Customer, the surrender payout of Rs. 48,210.50 against your '
              'policy 70415523 has been transferred to your bank account '
              'XXXX6610 by NEFT on 05-12-2026. UTR N340000000123.',
        ),
        '5523',
      );
    });

    test('surrender amount was credited, rupee sign', () {
      _ended(
        _ins(
          'Axis Max Life <care@maxlifeinsurance.com>',
          'Policy 80223917',
          'Hi,\nYour surrender amount of ₹ 71,005.00 for policy number '
              '80223917 was credited to your registered bank account on '
              '06-Dec-2026.\nThank you for being with us.',
        ),
        '3917',
      );
    });

    test('surrender of the policy processed, "no." inside the sentence', () {
      _ended(
        _ins(
          'LIC <noreply@licindia.com>',
          'Surrender of policy',
          'Dear Policyholder, Surrender of your policy no. 908172635 has been '
              'processed. Amount Rs 1,12,000.00 paid by NEFT to your account '
              'XXXX4401.',
        ),
        '2635',
      );
    });

    test('insurer credited money towards the surrender', () {
      _ended(
        _ins(
          'Kotak Life <service@kotaklife.com>',
          'Your policy 40096621',
          'Dear Customer,\nWe have credited Rs. 39,800.00 towards the '
              'surrender of your policy 40096621 to your bank account ending '
              '7302.',
        ),
        '6621',
      );
    });

    test('a headline with no verb before it', () {
      _ended(
        _ins(
          'Tata AIA <noreply@tataaia.com>',
          'Policy U55102938',
          'Surrender proceeds credited to your account XXXX1188 for policy '
              'U55102938: INR 22,400.00.',
        ),
        '2938',
      );
    });

    test('surrender request for a policy processed', () {
      _ended(
        _ins(
          'PNB MetLife <care@pnbmetlife.com>',
          'Service request update',
          'Dear Customer, your surrender request for policy 21009876 has been '
              'processed and the amount will reach your account in 2 working '
              'days.',
        ),
        '9876',
      );
    });
  });

  group('insurance: surrender only asked for or quoted is not read', () {
    // A request only acknowledged ends nothing yet: the policy stays in
    // force until the insurer processes it, and the processed or paid mail
    // that follows is what ends it. Reading the acknowledgement as ended
    // would stop a live policy's reminders too early.
    for (final (name, subject, body) in [
      (
        'request acknowledged with a processing time',
        'Surrender request',
        'Dear Policyholder,\nWe acknowledge your request to surrender your '
            'policy 61728394; processing takes 7 working days.\nRegards',
      ),
      (
        'request received with a service request number',
        'Service request registered',
        'Dear Customer, we have received your surrender request for policy no. '
            '70415523. Service request ID SR55001234. It will be processed '
            'within 10 working days.',
      ),
      (
        'request registered and under process',
        'Request for surrender of policy 80223917',
        'Your request for surrender of policy 80223917 has been registered and '
            'is under process. We will update you once it is completed.',
      ),
      (
        'request received with the value still to be paid',
        'We have your request',
        'Dear Customer, we have received your request to surrender policy '
            '40096621. The surrender value of Rs 41,000.00 will be credited '
            'within 7 working days after processing.',
      ),
    ]) {
      test(name, () {
        expect(_ins('HDFC Life <service@hdfclife.com>', subject, body), isNull);
      });
    }

    test('a surrender value quote is no surrender', () {
      final r = _ins(
        'SBI Life <info@sbilife.co.in>',
        'Surrender value',
        'Dear Customer, as requested, the surrender value of your policy '
            '70415523 as on today is Rs. 48,210.50. You may submit a surrender '
            'request at any branch.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });

    test('a partial surrender (a withdrawal) keeps the policy', () {
      for (final body in [
        'Dear Customer, your partial surrender of INR 50,000.00 from policy '
            'U55102938 has been credited to your account XXXX1188.',
        'Your partial surrender request for policy U55102938 has been '
            'processed. Amount INR 50,000.00 paid to your account.',
        'We have credited INR 50,000.00 towards the partial surrender of '
            'your policy U55102938.',
      ]) {
        final r = _ins('Tata AIA <noreply@tataaia.com>', 'Withdrawal', body);
        expect(r?.kind, isNot(InsuranceMailKind.policyEnded), reason: body);
      }
    });
  });

  group('insurance: auto replies are never read', () {
    for (final (name, from, subject, body) in [
      (
        'automatic reply quoting a claim number',
        'Claims Officer <c.officer@orientinsurance.ae>',
        'Automatic reply: RE: Claim CLM-552211 motor claim',
        'I am out of the office until 28 December with limited access to '
            'email. For urgent matters on your claim CLM-552211 please contact '
            'the claims desk.\nPolicy 7432MT00112233',
      ),
      (
        'out of office quoting a renewal and its premium',
        'Renewals <r.agent@hdfcergo.com>',
        'Out of Office: Policy renewal 2311200099887',
        'Thank you for your email. I am currently out of office and will be '
            'back on 2 January. Your policy renewal premium of INR 12,400.00 '
            'is due on 10/01/2027.',
      ),
      (
        'auto-reply that repeats a claim approval',
        'Claims <claims.team@sukoon.com>',
        'Auto-Reply: Claim 88-12-0099 approved',
        'This is an automatic reply. I will be out of the office from 20 '
            'December to 3 January.\nYour claim 88-12-0099 for AED 2,300.00 '
            'has been approved.',
      ),
      (
        'autoreply quoting a cancellation',
        'Agent <a.agent@tataaig.com>',
        'Autoreply: Re: Policy 0123498765 cancellation',
        "I'm away from the office on annual leave and have limited access to "
            'email.\nPolicy 0123498765 has been cancelled.',
      ),
      (
        'plain subject, body opens with an away message',
        'Desk <s.desk@orientinsurance.ae>',
        'RE: Claim CLM-552211',
        'Hello,\n\nI am on annual leave until 5 January and will reply on my '
            'return.\nClaim CLM-552211 has been approved for AED 1,800.00.',
      ),
    ]) {
      test(name, () => expect(_ins(from, subject, body), isNull));
    }

    test('an insurer notice that says it is automated is still read', () {
      final r = _ins(
        'HDFC Life <service@hdfclife.com>',
        'Premium receipt for policy 61728394',
        'Dear Customer, we have received your premium of INR 12,000.00 for '
            'policy 61728394 on 12/12/2026. Next due date 12/12/2027.\n'
            'This is an auto-generated mail, please do not reply.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r!.premiumMinor, 1200000);
    });

    test('a person who mentions leave after the news is still read', () {
      final r = _ins(
        'Claims <claims@orientinsurance.ae>',
        'Claim CLM-552211 approved',
        'Dear Customer,\nYour claim CLM-552211 under policy 7432MT00112233 '
            'has been approved for AED 1,800.00.\nThe amount will be paid in 5 '
            'working days.\nI will be on leave next week; my colleague will '
            'follow up.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
    });
  });

  group('insurance: one-time code mails are never read', () {
    for (final (name, from, subject, body) in [
      (
        'OTP for policy continuation with the policy table',
        'Tata AIA <noreply@tataaia.com>',
        'OTP for policy continuation',
        'Dear Customer,\nYour OTP for policy continuation is 482913. It is '
            'valid for 10 minutes. Do not share it with anyone.\n'
            'Policy No | Plan | Premium\nU55102938 | Smart Life | INR 12,000.00\n'
            'Due date: 15/01/2027',
      ),
      (
        'one time password to verify a request',
        'ICICI Pru <alerts@iciciprulife.com>',
        'Your request',
        'One Time Password (OTP) to verify your request for policy 70415523 is '
            '112233. Premium due INR 8,500.00 on 20-01-2027.',
      ),
      (
        'verification code for a premium payment',
        'Daman <noreply@damanhealth.ae>',
        'Payment',
        'Your verification code is 556677. Use it to complete your premium '
            'payment of AED 1,200.00 for policy 1234-5678-9012.',
      ),
      (
        'code first, then the renewal',
        'HDFC ERGO <care@hdfcergo.com>',
        'Login',
        '778899 is your one-time code to log in. Policy 2311200099887 renewal '
            'premium Rs. 9,999 due 01/02/2027.',
      ),
      (
        'use OTP to confirm a revival',
        'SBI Life <info@sbilife.co.in>',
        'Revival of policy 70415523',
        'Use OTP 334455 to confirm the revival of your policy 70415523. '
            'Revival amount Rs. 14,300.00 due by 31/12/2026.',
      ),
    ]) {
      test(name, () => expect(_ins(from, subject, body), isNull));
    }

    test('a receipt that warns never to share an OTP is still read', () {
      final r = _ins(
        'SBI Life <info@sbilife.co.in>',
        'Premium received for policy 70415523',
        'Dear Customer, we have received your premium of Rs. 8,500.00 for '
            'policy 70415523 on 15/12/2026. Next premium due on 15/12/2027.\n'
            'Never share your OTP or password with anyone; for help call our '
            'toll free no: 1800 267 9090.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r!.premiumMinor, 850000);
    });

    test('a password protected policy schedule is no code mail', () {
      expect(
        isOneTimeCodeMail('Your policy document (password protected)', [
          'Open it with your date of birth as the password.',
        ]),
        isFalse,
      );
    });
  });

  group('deposits: will be rolled over on maturity is a renewal notice', () {
    for (final (name, from, body, last4) in [
      (
        'TDR/STDR one-liner',
        _sbi,
        'Dear Customer, your TDR/STDR XXXX5512 will be rolled over on '
            'maturity. -SBI',
        '5512',
      ),
      (
        'bilingual alert, Hindi line first',
        _pnb,
        'प्रिय ग्राहक, आपकी सावधि जमा XXXX7034 परिपक्वता पर नवीकृत की जाएगी। '
            'Dear Customer, your STDR A/c XXXX7034 shall be rolled over on '
            'maturity for the same period. -PNB',
        '7034',
      ),
      (
        'TD A/c renewed on maturity by standing instruction',
        _bob,
        'Your TD A/c no. XX8821 maturing on 15-01-2027 will be renewed on '
            'maturity as per standing instruction.',
        '8821',
      ),
      (
        'TDR auto renewed on maturity',
        _canara,
        'TDR No. XXXXXXX4402 shall be auto renewed on maturity for a further '
            'period of 1 year.',
        '4402',
      ),
    ]) {
      test(name, () {
        final a = _dep(from, 'Alert', body);
        expect(a, isNotNull);
        expect(a!.kind, DepositAdviceKind.renewed);
        expect(a.renewalNotice, isTrue);
        expect(a.canAddHolding, isFalse);
        expect(a.last4, last4);
        expect(a.currency, 'INR');
        expect(a.country, 'IN');
      });
    }
  });

  group('deposits: TD A/C closed is a closure', () {
    for (final (name, from, body, last4, paid) in [
      (
        'closed, proceeds by banker\'s cheque',
        _sbi,
        "Dear Customer, TD A/C XXXX6620 closed. Proceeds paid by banker's "
            'cheque. -SBI',
        '6620',
        null,
      ),
      (
        'closed prematurely, credited to savings',
        _canara,
        'Your TDR A/c no XXXXXX2391 has been closed prematurely on 10-12-2026 '
            'and the proceeds credited to SB A/c XXXX9876.',
        '2391',
        null,
      ),
      (
        'STDR closed with a pay order and a Hindi line',
        _indian,
        'STDR XX7710 closed on 03/12/2026. Amount Rs 1,05,000.00 paid through '
            'pay order no 448812. प्रिय ग्राहक, आपका जमा खाता बंद कर दिया गया है।',
        '7710',
        10500000,
      ),
      (
        'term deposit closed prematurely, DD or BC',
        _union,
        'Term Deposit A/c XXXX3364 closed prematurely. Proceeds paid by DD/BC.',
        '3364',
        null,
      ),
      (
        'fixed deposit closed with proceeds by pay order',
        _bob,
        'Your Fixed Deposit No. XXXXXX9012 has been closed on 18-12-2026 and '
            'the proceeds of Rs 2,04,500.00 have been paid by pay order.',
        '9012',
        20450000,
      ),
    ]) {
      test(name, () {
        final a = _dep(from, 'Alert', body);
        expect(a, isNotNull);
        expect(a!.kind, DepositAdviceKind.closed);
        expect(a.last4, last4);
        expect(a.currency, 'INR');
        // What was paid out is never the amount placed.
        expect(a.principal, isNull);
        expect(a.maturityAmountMinor, paid);
        expect(a.canAddHolding, isFalse);
      });
    }

    test('a closure alert closes the saved deposit with that number', () {
      final a = _dep(
        _sbi,
        'Alert',
        "Dear Customer, TD A/C XXXX6620 closed. Proceeds paid by banker's "
            'cheque. -SBI',
      )!;
      final held = _fd('h1', 'State Bank of India', 10000000);
      final other = _fd('h2', 'State Bank of India', 20000000);
      final plan = planDepositAdvice(
        a,
        [held, other],
        {'state bank of india|6620': 'h1'},
        received: const CalDate(2026, 12, 20),
      );
      expect(plan, isA<DepositCloseOffer>());
      expect((plan as DepositCloseOffer).holding.id, 'h1');
      // Without a saved deposit under that number, nothing happens.
      expect(
        planDepositAdvice(
          a,
          [other],
          const {},
          received: const CalDate(2026, 12, 20),
        ),
        isA<NoDepositAction>(),
      );
    });

    test('closed on maturity is a maturity, not a closure', () {
      final a = _dep(
        _sbi,
        'Alert',
        'TD A/C XXXX6620 closed on maturity. Proceeds credited to SB A/c '
            'XXXX1144.',
      );
      expect(a?.kind, isNot(DepositAdviceKind.closed));
    });

    test('a loan or overdraft against a deposit closed is no closure', () {
      for (final body in [
        'Your loan account against TDR XXXX6620 has been closed. -SBI',
        'Overdraft against TD A/C XXXX6620 closed on 12/12/2026.',
      ]) {
        expect(_dep(_sbi, 'Alert', body), isNull, reason: body);
      }
    });

    test('a closure only requested or to come is no closure', () {
      for (final body in [
        'Your request for closure of TD A/c XXXX6620 has been received and '
            'will be processed in 2 working days.',
        'TD A/C XXXX6620 will be closed on 20/12/2026 as per your request.',
      ]) {
        expect(
          _dep(_sbi, 'Alert', body)?.kind,
          isNot(DepositAdviceKind.closed),
          reason: body,
        );
      }
    });

    test('a savings account closed is no deposit', () {
      expect(
        _dep(
          _sbi,
          'Alert',
          'Dear Customer, your savings account XXXX1144 has been closed. -SBI',
        ),
        isNull,
      );
    });
  });

  group('deposits: opened your NRI deposit needs a deposit word', () {
    for (final (name, from, body, last4) in [
      (
        'NRE term deposit opened',
        _sbi,
        'Dear Customer, We have opened your NRE term deposit XXXX4455 for Rs '
            '5,00,000.00. -SBI',
        '4455',
      ),
      (
        'NRO FD A/c opened',
        _pnb,
        'Your NRO FD A/c XXXX5678 has been opened on 11-12-2026.',
        '5678',
      ),
      (
        'account/deposit with the kind named after it',
        _sbi,
        'Dear Customer, We have opened your NRI account/deposit XXXX3021 (NRE '
            'Term Deposit). -SBI',
        '3021',
      ),
      (
        'FCNR deposit opened',
        _bob,
        'We have opened your FCNR deposit XXXX6677 for USD 10,000.00.',
        '6677',
      ),
    ]) {
      test(name, () {
        final a = _dep(from, 'Alert', body);
        expect(a, isNotNull);
        expect(a!.kind, DepositAdviceKind.opened);
        expect(a.last4, last4);
      });
    }

    for (final (name, body) in [
      (
        'account/deposit and nothing else',
        'Dear Customer, We have opened your NRI account/deposit XXXX0410. -SBI',
      ),
      (
        'account or deposit with an amount',
        'We have opened your NRI account or deposit XXXX0411 with Rs '
            '5,00,000.00. -SBI',
      ),
      (
        'account/deposit that is a savings account',
        'Dear Customer, We have opened your NRI account/deposit XXXX9988 (NRO '
            'savings). -SBI',
      ),
      (
        'an NRI account',
        'Dear Customer, We have opened your NRI account XXXX1111 (NRE '
            'Savings). -SBI',
      ),
      (
        'a savings account',
        'Dear Customer, we have opened your savings account XXXX2211. -SBI',
      ),
    ]) {
      test('not read: $name', () => expect(_dep(_sbi, 'Alert', body), isNull));
    }

    test('account/deposit that rolls over is still a deposit', () {
      final a = _dep(
        _sbi,
        'Alert',
        'Dear Customer, your NRI account/deposit XXXX3021 will be rolled over '
            'on maturity. -SBI',
      );
      expect(a?.kind, DepositAdviceKind.renewed);
      expect(a?.renewalNotice, isTrue);
    });
  });

  group('deposits: auto replies and code mails are no advice', () {
    test('OTP for a deposit booking', () {
      expect(
        _dep(
          _pnb,
          'Fixed deposit',
          'OTP for booking your fixed deposit of Rs 2,00,000.00 is 445566. '
              'Valid for 5 minutes.',
        ),
        isNull,
      );
    });

    test('verification code subject over an opened deposit', () {
      expect(
        _dep(
          _sbi,
          'Verification code',
          'Your FD XXXX4455 of Rs 1,00,000.00 has been opened. Code 901234.',
        ),
        isNull,
      );
    });

    test('auto reply quoting an FD number', () {
      expect(
        _dep(
          'Officer <a.officer@sbi.co.in>',
          'Automatic reply: FD XXXX1234 closure',
          'I am out of the office until 5 January. Your fixed deposit XXXX1234 '
              'has been closed and Rs 1,00,000.00 credited.',
        ),
        isNull,
      );
    });

    test('out of office reply with a renewal quoted', () {
      expect(
        _dep(
          'Officer <a.officer@pnb.co.in>',
          'RE: TDR XXXX7034',
          'Thank you for your message.\nI am currently out of the office and '
              'will be back on 2 January.\nYour TDR XXXX7034 has been renewed '
              'on 12/12/2026 for Rs 1,10,000.00 @ 7.10% upto 12/12/2027.',
        ),
        isNull,
      );
    });

    test('a booking advice that mentions OTP without a code is read', () {
      final a = _dep(
        _pnb,
        'Fixed deposit booked',
        'Your Fixed Deposit XXXX9090 of Rs 1,50,000.00 has been booked '
            'successfully on 12/12/2026 at 7.00% p.a., maturing on '
            '12/12/2027. Never share your OTP with anyone; customer care: '
            '1800-180-2222.',
      );
      expect(a?.kind, DepositAdviceKind.opened);
      expect(a?.principalMinor, 15000000);
    });
  });

  group('shared rules', () {
    test('auto reply subjects in several forms', () {
      for (final s in [
        'Automatic reply: Claim 123',
        'RE: Auto-Reply: your mail',
        '[Out of Office] Policy 1234',
        'Out of office reply',
        'Autoreply: RE: FD',
        'Abwesenheitsnotiz: Ihre Police',
      ]) {
        expect(isAutoReplyMail(s, const []), isTrue, reason: s);
      }
      for (final s in [
        'Your policy is out for renewal',
        'Reply to your claim',
        'Automated premium receipt',
      ]) {
        expect(isAutoReplyMail(s, const []), isFalse, reason: s);
      }
    });

    test('a code in groups like a phone number is no code', () {
      expect(
        isOneTimeCodeMail('Receipt', [
          'Do not reveal your OTP; helpline: 1800 209 8800.',
        ]),
        isFalse,
      );
      expect(isOneTimeCodeMail('Receipt', ['Your OTP: 902211']), isTrue);
    });
  });
}
