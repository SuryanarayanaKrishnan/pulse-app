// Structural fixes after the eighteenth fresh held-out batch (#760),
// written in new wording so they test capabilities, not the corpus:
// the kind as one scored decision over signals (tense of expiry and lapse,
// a policy only described as "issued by" its insurer, a premium figure
// alone never deciding); masked policy numbers in any form bound to the
// policy label, never the claim number or a card; an ended policy's
// premium owed and its currency from the refund or surrender; PDF
// schedules with label and value columns under uppercase headings; short
// text message premium reminders, WhatsApp renewals naming only the
// product, app digest receipts and a short reply quoting the insurer; a
// shop's or maker's warranty claim is no insurance. Each group holds
// overreach guards.
// Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/insurance_mail.dart';
import 'package:pulse/core/engine/mail_noise.dart';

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

const _life = 'Sample Life <service@hdfclife.com>';
const _health = 'Sample Health <care@nivabupa.com>';
const _motorUae = 'Sample Motor <motor@orientinsurance.ae>';

void main() {
  group('kind: one scored decision over signals (table)', () {
    const k = InsuranceKindSignals.new;
    final rows = <(String, InsuranceKindSignals, InsuranceMailKind?)>[
      ('nothing at all', k(), null),
      (
        'future expiry alone',
        k(expiryAhead: true),
        InsuranceMailKind.renewalDue,
      ),
      (
        'future expiry over policy papers',
        k(expiryAhead: true, papersMentioned: true),
        InsuranceMailKind.renewalDue,
      ),
      (
        'an issued event over a future expiry (the new term ends later)',
        k(issuedEvent: true, expiryAhead: true, renewalAsk: true),
        InsuranceMailKind.policyIssued,
      ),
      (
        'a past lapse with a general revival offer ends the policy',
        k(endedPast: true, lapsedNow: true, revivalOffered: true),
        InsuranceMailKind.policyEnded,
      ),
      (
        'a past lapse with a dated revival deadline is a premium due',
        k(
          endedPast: true,
          lapsedNow: true,
          revivalOffered: true,
          revivalDated: true,
          renewalAsk: true,
        ),
        InsuranceMailKind.renewalDue,
      ),
      (
        'a cancellation with a way back is still due',
        k(endedPast: true, revivalOffered: true, renewalAsk: true),
        InsuranceMailKind.renewalDue,
      ),
      (
        'no revival possible ends the policy whatever is offered',
        k(
          endedPast: true,
          revivalOffered: true,
          revivalClosed: true,
          renewalAsk: true,
        ),
        InsuranceMailKind.policyEnded,
      ),
      (
        'expired and not renewed ends the policy',
        k(expiredUnrenewed: true, renewalAsk: true),
        InsuranceMailKind.policyEnded,
      ),
      (
        'a lapse with a premium still owed ends the policy',
        k(endedPast: true, lapsedNow: true, premiumAsk: true, renewalAsk: true),
        InsuranceMailKind.policyEnded,
      ),
      (
        'claim news over an end mentioned with a claim',
        k(claimNews: true, claimMention: true, endedPast: true),
        InsuranceMailKind.claimUpdate,
      ),
      (
        'a receipt that leads beats claim words',
        k(
          claimNews: true,
          claimMention: true,
          receiptLeads: true,
          paidEvidence: 2,
        ),
        InsuranceMailKind.premiumPaid,
      ),
      (
        'a payout alone is no premium event',
        k(payout: true, renewalAsk: true),
        null,
      ),
      (
        'a payout with a premium asked for is due',
        k(payout: true, premiumAsk: true, renewalAsk: true),
        InsuranceMailKind.renewalDue,
      ),
      (
        'a paid premium over renewal words',
        k(paidEvidence: 2, renewalAsk: true, expiryAhead: true),
        InsuranceMailKind.premiumPaid,
      ),
      (
        'an issued event over a plain receipt',
        k(issuedEvent: true, paidEvidence: 2),
        InsuranceMailKind.policyIssued,
      ),
      (
        'a receipt only, no issued word, beats the issued event',
        k(issuedEvent: true, paidEvidence: 2, receiptOnly: true),
        InsuranceMailKind.premiumPaid,
      ),
      (
        'a weak paid line in a service notice is nothing',
        k(paidEvidence: 1, service: true),
        null,
      ),
      ('a statement is no receipt', k(paidEvidence: 2, statement: true), null),
      (
        'a statement with papers is still no issued policy',
        k(statement: true, papersMentioned: true),
        null,
      ),
      (
        'a lone renew button under papers is the issued policy',
        k(renewButtonOnly: true, papersMentioned: true, renewalMention: true),
        InsuranceMailKind.policyIssued,
      ),
      (
        'a debit still to come is due',
        k(debitAhead: true),
        InsuranceMailKind.renewalDue,
      ),
      (
        'many weak renewal words never outvote one issued event',
        k(
          issuedEvent: true,
          renewalMention: true,
          expiryAhead: true,
          renewalAsk: true,
          papersMentioned: true,
        ),
        InsuranceMailKind.policyIssued,
      ),
      (
        'a premium figure alone (premium asked, no tense) decides nothing',
        k(premiumAsk: true),
        null,
      ),
    ];
    for (final (name, s, want) in rows) {
      test(name, () => expect(decideInsuranceKind(s), want));
    }
  });

  group('kind: signals read from text', () {
    test('"issued by" is a description, "is issued by" an event', () {
      expect(
        insuranceKindSignals(
          'the home policy issued by sample general will expire on 03-feb-2027.',
        ).issuedEvent,
        isFalse,
      );
      expect(
        insuranceKindSignals(
          'your motor policy 77120044 is issued by sample general.',
        ).issuedEvent,
        isTrue,
      );
    });

    test('tense: will expire is ahead, expired on is past', () {
      expect(
        insuranceKindSignals('your cover will expire on 2 feb 2027.')
            .expiryAhead,
        isTrue,
      );
      expect(
        insuranceKindSignals('your cover expired on 2 oct 2026.').expiryAhead,
        isFalse,
      );
    });

    test('a lapse said as a state, with a bullet', () {
      final s = insuranceKindSignals('• status: lapsed\npolicy no: 55120871');
      expect(s.endedPast, isTrue);
      expect(s.lapsedNow, isTrue);
    });

    test('a dated way back and an undated one', () {
      expect(
        insuranceKindSignals(
          'you can revive it by paying rs 4,100 before 30/04/2027.',
        ).revivalDated,
        isTrue,
      );
      expect(
        insuranceKindSignals(
          'you may revive it within 3 years by paying the dues.',
        ).revivalDated,
        isFalse,
      );
    });
  });

  group('kind: end to end', () {
    test('a renewal notice naming the insurer that issued the policy', () {
      final r = _read(
        _health,
        'Your health cover renews soon',
        'Dear Member,\n\nThis is to remind you that the family health policy '
            'issued by Sample Health will expire on 14/02/2027.\n\nPolicy '
            'No: 88120934\nRenewal premium: Rs 18,240.00\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 2, 14));
      expect(r?.premiumMinor, 1824000);
    });

    test('a renewed policy that says when the new term will expire', () {
      final r = _read(
        _health,
        'Policy renewed',
        'Your policy 88120934 has been renewed. The renewed policy will '
            'expire on 14/02/2028. Premium paid: Rs 18,240.00.',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });

    test('a lapse with a general revival offer and a status row', () {
      final r = _read(
        _life,
        'Lapse intimation',
        'Dear Customer,\n\nAs the premium was not paid, your savings plan has '
            'lapsed. You may revive it within 3 years by paying the dues.\n\n'
            'Policy No: 22019934\nStatus: Lapsed\nPremium due: Rs 42,000.00\n',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
      expect(r?.premiumMinor, 4200000);
      expect(r?.currency, 'INR');
    });

    test('guard: a reminder that the policy will lapse stays due', () {
      final r = _read(
        _life,
        'Premium reminder',
        'Your premium of Rs 9,800.00 for policy 22019934 is due on '
            '05/01/2027. Pay before the grace period ends or the policy will '
            'lapse.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 980000);
    });

    test('guard: a lapse with a dated revival deadline stays due', () {
      final r = _read(
        _life,
        'Revive your policy',
        'Your policy 22019934 has lapsed. Revive it by paying Rs 9,800.00 '
            'on or before 31/03/2027.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });
  });

  group('masked policy numbers in any form', () {
    test('collapseMaskedDigits joins the mask groups', () {
      expect(
        collapseMaskedDigits('Policy: XXXX XXXX 4417'),
        'Policy: XXXXXXXX4417',
      );
      expect(collapseMaskedDigits('no. xxxx-xxxx-0912'), 'no. xxxxxxxx0912');
      expect(collapseMaskedDigits('•••• 7731 due'), '••••7731 due');
      expect(collapseMaskedDigits('**** **** 2210'), '********2210');
      expect(
        collapseMaskedDigits('Amount 1,200 on 12/01'),
        'Amount 1,200 on 12/01',
      );
    });

    for (final (label, line) in [
      ('grouped mask', 'Policy Number: XXXX XXXX 6610'),
      ('dotted mask with a space', 'Policy No: •••• 6610'),
      ('ending after a colon', 'Policy No.: ending 6610'),
      ('ending after a dash', 'Policy Number - ending with 6610'),
      ('last 4 digits in brackets', 'Policy number (last 4 digits): 6610'),
      ('last four digits', 'Contract no: last four digits 6610'),
    ]) {
      test('a receipt with $label', () {
        final r = _read(
          _life,
          'Premium receipt',
          'Dear Customer,\n\nWe have received your premium of Rs 12,400.00 '
              'on 02/12/2026.\n\n$line\nReceipt No: RC77120934\n',
        );
        expect(r?.kind, InsuranceMailKind.premiumPaid);
        expect(r?.policyRefLast4, '6610');
      });
    }

    test('a claim keeps its own number apart from the masked policy', () {
      final r = _read(
        'Sample TPA <claims@nextcarehealth.com>',
        'Claim CL-HS77120998 update',
        'We have received your claim intimation (CL-HS77120998).\n\n'
            'Claim No. - CL-HS77120998\nPolicy No. - XXXX XXXX 4410\n'
            'Claimed amount - AED 2,300\n\nThis claim is processed on behalf '
            'of Sample Takaful (Salama Islamic Arab Insurance).',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.policyRefLast4, '4410');
    });

    test('guard: a card ending is never the policy number', () {
      final r = _read(
        _life,
        'Payment successful',
        'We have received your premium of Rs 5,400.00 on 02/12/2026 for '
            'policy 33120871.\nPaid by: card ending 9921\n',
      );
      expect(r?.policyRefLast4, '0871');
    });

    test('guard: a claim ending is never the policy number', () {
      final r = _read(
        _motorUae,
        'Claim settled',
        'We have paid your claim ending 7741 by bank transfer.\n\nClaim No. '
            'MOT-55120887741\nPolicy No. ending 2290\nAmount paid AED 900\n'
            'Status Settled',
      );
      expect(r?.policyRefLast4, '2290');
    });
  });

  group('an ended policy: premium owed and currency', () {
    test('a cancellation with only a refund in dollars', () {
      final r = _read(
        'Sample General <care@royalsundaram.in>',
        'Cancellation of your travel cover',
        'As requested, your travel insurance has been cancelled with effect '
            'from 04/11/2026.\n\nPlan : Travel Insurance\nStatus : Cancelled\n'
            'Refund amount : \$140.00\n',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.cancelled);
      expect(r?.currency, 'USD');
      expect(r?.premiumMinor, isNull);
    });

    test('a surrender paid in rupees', () {
      final r = _read(
        _life,
        'Surrender processed',
        'Your policy 44120893 has been surrendered. The surrender value of '
            'Rs. 2,10,400.00 has been credited to your bank account.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.surrendered);
      expect(r?.currency, 'INR');
      expect(r?.premiumMinor, isNull);
    });

    test('a lapse that owed a base premium, tax and a total', () {
      final r = _read(
        _life,
        'Your policy has lapsed',
        'Your policy 44120893 has lapsed as the premium was not paid.\n\n'
            'Base premium: Rs 10,000.00\nGST: Rs 1,800.00\nTotal premium: '
            'Rs 11,800.00\nStatus: Lapsed\n',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.premiumMinor, 1180000);
    });

    test('guard: two premiums with no total leave it empty', () {
      final r = _read(
        _life,
        'Your policy has lapsed',
        'Your policy 44120893 has lapsed.\nPremium (old): Rs 9,000.00\n'
            'Premium (revised): Rs 9,600.00\n',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.premiumMinor, isNull);
    });
  });

  group('PDF schedules with label and value columns', () {
    test('uppercase headings, page breaks and no policy number', () {
      final r = _read(
        'Sample Health <noreply@careinsurance.com>',
        'Your policy schedule',
        'Dear Customer,\n\nPlease find your document attached.\n\n'
            '--- Attachment: Schedule.pdf ---\n\nSAMPLE HEALTH INSURANCE\n'
            'POLICY SCHEDULE\n\nInsurer                    Care Health Insurance\n'
            'Product                    family floater\nStart date             '
            '    :   02/12/26\nPolicy end date            :   01.12.2027\n\n'
            'Page 1 of 2\n\nWelcome. We are pleased to issue your family '
            'floater.',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.startOn, const CalDate(2026, 12, 2));
      expect(r?.renewsOn, const CalDate(2027, 12, 1));
    });

    test('a column schedule with its number and premium', () {
      final r = _read(
        _motorUae,
        'Motor policy schedule',
        '--- Attachment: Motor_Schedule.pdf ---\n\nMOTOR POLICY SCHEDULE\n\n'
            'Policy No.            MOT/2026/7712093\nPeriod from           '
            '10/12/2026\nPeriod to             09/12/2027\nSum insured           '
            'AED 64,000.00\nTotal premium         AED 2,310.00\n\nYour motor '
            'policy has been issued.',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyRefLast4, '2093');
      expect(r?.premiumMinor, 231000);
      expect(r?.sumInsuredMinor, 6400000);
    });

    test(
      'guard: a schedule from someone who is not the insurer, no number',
      () {
        final r = _read(
          'Sample Planner <hello@planner.example.com>',
          'Your plan schedule',
          'PLAN SCHEDULE\n\nStart date      02/12/26\nEnd date        '
              '01/12/2027\n\nWe are pleased to issue your savings plan.',
        );
        expect(r, isNull);
      },
    );
  });

  group('short messages, digests and replies', () {
    test('"Premium for Pol … due on" with no figure', () {
      final r = _read(
        'VM-NIVABU',
        '',
        'Reminder: Premium for Pol 31A770120934 due on 09-Jan-2027. Ignore '
            'if paid. Niva Bupa (health insurance)',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 1, 9));
      expect(r?.policyRefLast4, '0934');
    });

    test('guard: a premium for a policy that was received is no reminder', () {
      final r = _read(
        'VM-NIVABU',
        '',
        'Premium of Rs 7,400.00 for Pol 31A770120934 received on '
            '09-Dec-2026. Thank you. Niva Bupa',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
    });

    test('a WhatsApp renewal naming only the product, with its IDV', () {
      final r = _read(
        'Orient Insurance via WhatsApp <whatsapp-noreply@orient.example>',
        '',
        '*Orient Insurance*\n\nHello 👋\n\nYour insurance policy expires on '
            '12 Jan, 2027. Renew now to keep your no claim discount.\n\n'
            '*Product:* Motor Shield\n▪️ Due date: 12 Jan, 2027\n▪️ IDV: '
            '58,000.00 AED\n\nReply STOP to opt out.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 1, 12));
      expect(r?.sumInsuredMinor, 5800000);
    });

    test('guard: a WhatsApp offer with no due day of its own', () {
      final r = _read(
        'Orient Insurance via WhatsApp <whatsapp-noreply@orient.example>',
        '',
        '*Orient Insurance*\n\nGet 20% off on new motor insurance this '
            'month! Buy now and save. Cover up to AED 100,000.\n\nReply STOP '
            'to opt out.',
      );
      expect(r, isNull);
    });

    test('an app digest premium receipt with a two letter mask', () {
      final r = _read(
        'Sample App <digest@app.example>',
        'You have new notifications',
        'Notification summary for 20 Dec 2026\n\n[09:10] Sample App: We have '
            'received Rs 2,104.50 towards your Health Insurance no xx7731 on '
            '18 Dec 2026. Receipt TX77120934. -Niva Bupa\n[08:02] Food: 30% '
            'off tonight\n',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.policyRefLast4, '7731');
      expect(r?.premiumMinor, 210450);
      expect(r?.paidOn, const CalDate(2026, 12, 18));
    });

    test('an issued digest line with its start and sum insured', () {
      final r = _read(
        'Sample Bank <digest@emiratesnbd.example>',
        'Your updates',
        'Notification summary\n\n• Sample Bank: Welcome to Methaq! Policy no. '
            'HLT/2026/771209 generated, start 03-Dec-2026. SI Dh 250,000.00. '
            '(Health cover)  (10:03)\n',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.startOn, const CalDate(2026, 12, 3));
      expect(r?.sumInsuredMinor, 25000000);
    });

    test('a short reply over the insurer\'s quoted mail', () {
      final r = _read(
        'A Person <a.person@mailbox.example>',
        'Re: Your travel insurance is now active',
        'Thanks, got it.\n\nOn 18/12/2026 10:02 AM, Orient Insurance '
            '<care@orientinsurance.ae> wrote:\n> Your travel insurance is now '
            'active.\n>\n> Policy period: 2nd January 2027 to 1-Jan-2028\n> '
            'Premium (incl. VAT): Dh 410.00\n',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.startOn, const CalDate(2027, 1, 2));
      expect(r?.premiumMinor, 41000);
      expect(r?.currency, 'AED');
    });

    test('guard: an insurer\'s long answer quoting the person stays theirs', () {
      final r = _read(
        'Sample Motor <claims@orientinsurance.ae>',
        'RE: Claim payment',
        'Hi,\n\nThank you for writing.\nYour claim amount was credited via '
            'bank transfer. Amount of Dhs. 1,200.00 has been paid.\nThank you '
            'for choosing us.\n\nOn Friday, 11 December 2026 at 9:21, A Person '
            '<a.person@mailbox.example> wrote:\n> Please confirm the status.\n',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.insurer, isNot(contains('Person')));
    });
  });

  group('a warranty claim is no insurance', () {
    test('a shop\'s warranty claim for a phone repair', () {
      final r = _read(
        'Sample Electronics <care@electronics.example>',
        'Warranty claim registered',
        'Dear Customer,\n\nYour warranty claim WC-55120934 for a laptop '
            'keyboard repair has been registered. Our engineer will call '
            'you.\n\nProduct: Laptop 14\nPlan: Care 2 years\nStatus: '
            'Registered',
      );
      expect(r, isNull);
    });

    test('a maker\'s claim under the manufacturer warranty', () {
      final r = _read(
        'Sample Appliances <service@appliances.example>',
        'Service request update',
        'Your claim under the manufacturer warranty (ref SR-7712093) for '
            'the washing machine has been approved. A technician visits on '
            '22/12/2026.',
      );
      expect(r, isNull);
    });

    test(
      'guard: an insurer\'s motor claim that mentions a warranty add-on',
      () {
        final r = _read(
          _motorUae,
          'Claim update',
          'Your motor insurance claim MC-7712093 under policy MOT/2026/55120 '
              'has been approved. Amount approved: AED 3,400.00. Your extended '
              'warranty add-on is not affected.',
        );
        expect(r?.kind, InsuranceMailKind.claimUpdate);
        expect(r?.claimAmountMinor, 340000);
      },
    );
  });
}
