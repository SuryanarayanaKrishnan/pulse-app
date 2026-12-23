// Miss classes found by the third fresh held-out batch (#640), written here
// in new wording so the rules are general, not tuned to the corpus. Each
// group also holds overreach guards: mails that look close but must not
// change kind. Synthetic data only.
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
  group('a premium debit coming up is a premium due', () {
    test('deducted automatically from a saved card, in prose', () {
      final r = _read(
        _uae,
        'Your renewal is on its way',
        'Hello,\n\nThe yearly premium for policy no. HX-55120874 will be '
            'deducted automatically from your saved card on 05/02/2027.\n'
            'Amount: AED 2,345.00\n\nKind regards',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 2, 5));
      expect(r?.premiumMinor, 234500);
      expect(r?.currency, 'AED');
      expect(r?.policyRefLast4, '0874');
    });

    test('a debit date row in a plain list', () {
      final r = _read(
        _india,
        'Instalment collection scheduled',
        'Dear Policyholder,\n\nWe will collect your premium through your '
            'e-mandate as below.\n'
            'Policy No: 77031188\n'
            'Debit Date: 14 Mar 2027\n'
            'Instalment Amount: ₹ 7,450.00\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 3, 14));
      expect(r?.premiumMinor, 745000);
    });

    test('guard: an offer to set up auto debit is not a premium due', () {
      final r = _read(
        _uae,
        'Never miss a premium again',
        'Dear Customer,\n\nSet up auto debit for policy 7788123456 and your '
            'premium will be debited automatically on each due date.\n'
            'Activate it before 31/01/2027 in the app. It only takes a minute.',
      );
      expect(r, isNull);
    });

    test('guard: a receipt that says the next premium will be debited', () {
      final r = _read(
        _uae,
        'Premium received',
        'Dear Customer,\n\nWe have received your premium of AED 610.00 for '
            'policy 66120034 on 18/12/2026.\nYour next premium will be '
            'debited on 18/03/2027.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 12, 18));
      expect(r?.premiumMinor, 61000);
    });
  });

  group('a settled claim is a claim, not a premium receipt', () {
    test('paid out and credited, the figure starts its sentence', () {
      final r = _read(
        _india,
        'Update on your claim',
        'Dear Customer,\n\nGood news: your claim no. CL-2026-88410 against '
            'policy 4410098812 is closed in your favour. INR 18,250.00 has '
            'been credited to your bank account on 02/12/2026.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.claimAmountMinor, 1825000);
    });

    test('a claim number and figures between the claim and its verb', () {
      final r = _read(
        _uae,
        'Decision',
        'Dear Member,\n\nFollowing review, claim RC/2026/66012 under policy '
            'MED-55-301122 for 2,410.75 AED was declined as the treatment is '
            'not covered.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.rejected);
      expect(r?.claimAmountMinor, 241075);
      expect(r?.policyKind, PolicyKind.health);
    });

    test('guard: a premium receipt that mentions a past claim', () {
      final r = _read(
        _uae,
        'Premium payment received',
        'Dear Customer,\n\nWe have received your renewal premium of AED '
            '1,980.00 for policy MT-20-551234 on 03/12/2026.\nYour claim '
            'CLM-77120 settled earlier this year does not change this '
            'renewal.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 198000);
      expect(r?.paidOn, const CalDate(2026, 12, 3));
    });

    test('guard: the same receipt with a plain subject', () {
      final r = _read(
        _uae,
        'Policy update',
        'Dear Customer,\n\nWe have received your renewal premium of AED '
            '1,980.00 for policy MT-20-551234 on 03/12/2026.\nYour claim '
            'CLM-77120 was settled earlier this year and does not change '
            'this renewal.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 198000);
    });

    test('guard: a no claim bonus line is not a claim', () {
      final r = _read(
        _uae,
        'Renewal notice',
        'Dear Customer,\n\nYour motor policy MOT-44-120987 is due for renewal '
            'on 15/01/2027. Renewal premium: AED 1,450.00.\nYour no claim '
            'bonus of 20% has been approved and applied.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 145000);
    });
  });

  group('short one line mails', () {
    test('a policy that ceased on a day, with a refund', () {
      final r = _read(
        _uae,
        'Cancellation done',
        'Policy TRV-30-118822 ceased on 02/12/2026 after cancellation. '
            'Refund of AED 310 initiated.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.cancelled);
      expect(r?.policyRefLast4, '8822');
    });

    test('a claim logged in one line', () {
      final r = _read(
        _uae,
        'Claim logged',
        'Claim 4471-CL for AED 860 against policy MED-88-120045 has been '
            'registered. We will update you.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.submitted);
      expect(r?.claimAmountMinor, 86000);
    });

    test('guard: ended but renewable is still a premium due', () {
      final r = _read(
        _uae,
        'Your cover has stopped',
        'Your policy 1234567 ended on 30/11/2026. Renew within 30 days to '
            'restore your cover. Renewal premium AED 900.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });
  });

  group('a takaful contribution is the premium', () {
    test('contribution falls due', () {
      final r = _read(
        'Sample Takaful <care@sampletakaful.ae>',
        'Contribution reminder',
        'Your annual takaful contribution of AED 4,120.00 for certificate no. '
            'TK-2209981 falls due on 15/01/2027.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 412000);
      expect(r?.renewsOn, const CalDate(2027, 1, 15));
    });

    test('contribution received, in a table', () {
      final r = _read(
        'Sample Takaful <care@sampletakaful.ae>',
        'Thank you for your payment',
        '<html><body><p>Payment received with thanks.</p><table>'
            '<tr><td>Certificate No</td><td>TK-7781002</td></tr>'
            '<tr><td>Contribution Received</td><td>AED 950.75</td></tr>'
            '<tr><td>Payment Date</td><td>16-12-2026</td></tr>'
            '</table></body></html>',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 95075);
      expect(r?.paidOn, const CalDate(2026, 12, 16));
    });
  });

  group('dates in a paragraph', () {
    test('start of cover with effect from', () {
      final r = _read(
        _india,
        'Your policy is ready',
        'Dear Customer,\n\nPolicy 33019922 has been issued and protects you '
            'with effect from 12/01/2027. Premium paid: Rs 12,400.',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.startOn, const CalDate(2027, 1, 12));
    });

    test('cover beginning on a day', () {
      final r = _read(
        _uae,
        'Welcome',
        'Welcome aboard. Your policy H-4410-7720 is active, with cover '
            'beginning 01-Feb-2027. Premium charged: AED 1,120.00.',
      );
      expect(r?.startOn, const CalDate(2027, 2, 1));
    });

    test('a long receipt sentence still gives the paid day', () {
      final r = _read(
        _uae,
        'Thank you',
        'Thank you. A payment of AED 640.00 towards the renewal of your '
            'motor policy MOT/22/774411 was collected from your registered '
            'card on 17 Dec 2026, and your cover continues. Your next '
            'premium is due on 17 Dec 2027.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 12, 17));
      expect(r?.renewsOn, const CalDate(2027, 12, 17));
    });
  });

  group('grace notices give the printed due date', () {
    test('due date in prose, grace end kept apart', () {
      final r = _read(
        _india,
        'Premium overdue',
        'Premium of INR 9,900 for policy 6610027788 fell due on 20-10-2026. '
            'The grace period for this premium closes on 19-11-2026.',
        at: DateTime.utc(2026, 11, 2, 8),
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2026, 10, 20));
      expect(r?.graceEndsOn, const CalDate(2026, 11, 19));
      expect(r?.premiumMinor, 990000);
    });

    test('due date and grace end rows', () {
      final r = _read(
        _uae,
        'Unpaid premium',
        'Policy Number: GH-90-11873\nPremium due date: 05.12.2026\n'
            'Grace end date: 04.01.2027\nAmount due: AED 1,333.00',
      );
      expect(r?.renewsOn, const CalDate(2026, 12, 5));
      expect(r?.graceEndsOn, const CalDate(2027, 1, 4));
    });

    test('only the grace end printed: that is the date to act on', () {
      final r = _read(
        _uae,
        'Last reminder',
        'Your grace period ends on 10/01/2027. Please pay AED 700 for '
            'policy H-7781200 to keep your cover.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 1, 10));
    });
  });

  group('labels and values', () {
    test('a ":-" separator before the policy number', () {
      final r = _read(
        _india,
        'Premium receipt',
        'We have received your premium.\nPolicy No :- 50017722\n'
            'Amount Received :- Rs 8,800/-',
      );
      expect(r?.policyRefLast4, '7722');
      expect(r?.premiumMinor, 880000);
    });

    test('tab separated label and value', () {
      final r = _read(
        _india,
        'Policy issued',
        'Your policy has been issued.\nPolicy No\t55112299\n'
            'Plan\tSuper Term Cover\nPremium\tRs. 14,000',
      );
      expect(r?.policyRefLast4, '2299');
      expect(r?.policyKind, PolicyKind.lifeTerm);
    });

    test('the total with GST, not the base premium, in a header table', () {
      final r = _read(
        _india,
        'Renewal reminder',
        '<html><body><p>Your policy is due for renewal.</p><table>'
            '<tr><td>Policy No</td><td>Renewal Date</td><td>Base premium</td>'
            '<td>GST @18%</td><td>Total premium (incl. GST)</td></tr>'
            '<tr><td>4470021199</td><td>12-02-2027</td><td>Rs. 10,000.00</td>'
            '<td>Rs. 1,800.00</td><td>Rs. 11,800.00</td></tr>'
            '</table></body></html>',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 1180000);
      expect(r?.renewsOn, const CalDate(2027, 2, 12));
    });

    test('a claim figure with Indian grouping in prose', () {
      final r = _read(
        _india,
        'Documents needed',
        'We need your final hospital bill to process claim no. MC-554120 '
            'for Rs. 1,45,300.50. Please upload it in the app.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.infoRequested);
      expect(r?.claimAmountMinor, 14530050);
    });
  });

  group('why a policy ended', () {
    test('lapsed, then terminated, is lapsed', () {
      final r = _read(
        _india,
        'Policy closed',
        'Your policy 88001234 has lapsed as premiums were not paid, and it is '
            'now terminated. It cannot be revived.\nStatus :- Terminated',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
    });

    test('guard: cancelled at the holder\'s request stays cancelled', () {
      final r = _read(
        _uae,
        'Policy cancelled',
        'As requested, policy 99120034 has been cancelled at your request '
            'and is terminated from 01/12/2026. Any premium left was not '
            'allowed to lapse.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.cancelled);
    });
  });

  group('policy type from the product words', () {
    test('a product called Term in a sentence is term life', () {
      final r = _read(
        _uae,
        'Policy issued',
        'Your Secure Term Shield policy 77100234 has been issued. Premium '
            'charged: AED 3,100.00.',
      );
      expect(r?.policyKind, PolicyKind.lifeTerm);
    });

    test('a claim for a clinic visit is health', () {
      final r = _read(
        _uae,
        'Claim approved',
        'Claim CL-90012 for patient visit at City Clinic under policy '
            'GM-22-77031 has been approved for AED 480.',
      );
      expect(r?.policyKind, PolicyKind.health);
    });
  });

  group('insurer names', () {
    test('a known insurer by its sender domain, not the domain word', () {
      final r = _read(
        'Policy Desk <no-reply@fpinternational.com>',
        'Premium due',
        'Your premium of AED 2,000 for policy L5501234 is due on 10/01/2027.',
      );
      expect(r?.insurer, 'Friends Provident International');
    });

    test('a known insurer named in the signature', () {
      final r = _read(
        'Customer Care <care@mailer-service.example>',
        'Premium due',
        'Your premium of AED 2,000 for policy L5501234 is due on 10/01/2027.'
            '\n\nRegards,\nFriends Provident International',
      );
      expect(r?.insurer, 'Friends Provident International');
    });
  });
}
