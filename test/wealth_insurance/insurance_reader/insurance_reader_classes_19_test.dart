// Structural fixes after the nineteenth fresh held-out batch (#761),
// written in new wording so they test capabilities, not the corpus: a
// text message's short words written out once (Pol, Prem, SI, Clm, Appr,
// Amt, exp / ends before a date, @ before a figure) and its run-together
// fields read one label to a line; short renewal reminders; a claims
// administrator's cashless decision with the insurer mid-sentence; group
// health enrolment for the person and family; a UAE app digest's claim
// line naming the administrator and the insurer; a travel certificate's
// medical expenses limit as its sum insured; a family takaful protection
// plan as life cover; changes to a policy's records (nominee, address,
// contact details) are servicing, never a policy issued. Each group holds
// overreach guards.
// Synthetic data only.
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
  receivedAt: at ?? DateTime.utc(2027, 1, 10, 8),
);

InsuranceMailResult? _sms(String from, String body, {DateTime? at}) =>
    _read(from, '', body, at: at);

void main() {
  group('text message: short words and fields by label position', () {
    test('a terse field run reads one label to a line', () {
      final l = insuranceSmsLines(
        'Pol 40917733 Prem Rs.6,410.50 Due 14-Feb-2027 SI Rs.3,00,000',
      );
      expect(l.split('\n'), [
        'Policy No: 40917733',
        'Premium: Rs.6,410.50',
        'Due Date: 14-Feb-2027',
        'Sum Insured: Rs.3,00,000',
      ]);
    });

    test('the opening sentence and the sign-off stay apart from fields', () {
      final l = insuranceSmsLines(
        'Prem recd. Pol 52201948 Paid on 03.01.2027 Prem INR 9,120.00 '
        'Due 03.01.2028 -Sample Life',
      );
      expect(l.split('\n'), [
        'Premium recd.',
        'Policy No: 52201948',
        'Paid on: 03.01.2027',
        'Premium: INR 9,120.00',
        // A due day after the payment it reports is the next one.
        'Next Due Date: 03.01.2028',
        '-Sample Life',
      ]);
    });

    test('a bracket after a value stays with it', () {
      final l = insuranceSmsLines(
        'Pol 77120456 (Health Plus Plan) Prem AED 1,210.00 (incl. VAT) '
        'Start 02.02.2027 -Sample Takaful',
      );
      expect(l, contains('Policy No: 77120456 (Health Plus Plan)'));
      expect(l, contains('Premium: AED 1,210.00 (incl. VAT)'));
      expect(l, contains('Start Date: 02.02.2027'));
    });

    test('guard: a sentence is never cut at its label words', () {
      const s =
          'Premium Rs.18,400.00 received for policy 61190327 on 05/01/2027. '
          'Next due 05/04/2027. -Sample Life';
      expect(insuranceSmsLines(s), isNot(contains('Policy No:')));
      expect(insuranceSmsLines(s), isNot(contains('Premium:')));
    });

    test('guard: two labels are no field run', () {
      const s = 'Pol 61190327 Prem Rs.18,400.00 is now active.';
      expect(insuranceSmsLines(s).contains('\n'), isFalse);
    });

    test('guard: SI before no figure is a standing instruction', () {
      final l = insuranceSmsLines(
        'SI registered for Pol 61190327. Prem Rs.2,000 will be debited monthly.',
      );
      expect(l, isNot(contains('Sum Insured')));
    });

    test("guard: a short word's full stop that ends a sentence stays", () {
      final l = insuranceSmsLines(
        'Your motor Ins Pol. Pol MT-55012 Start 01.03.2027 Prem AED 980',
      );
      expect(l, startsWith('Your motor insurance Policy.'));
    });

    test('guard: a long mail is no text message', () {
      final long = List.filled(30, 'Pol 1234567 Prem Rs.10').join(' ');
      expect(insuranceSmsLines(long), long);
      const twoCol = 'Policy    40917733\nPremium   Rs.6,410.50';
      expect(insuranceSmsLines(twoCol), twoCol);
    });

    test('a terse premium receipt reads its payment and next due day', () {
      final r = _sms(
        'VM-SMPLIF',
        'Prem recd - thank you. Pol 52201948 Prem INR 9,120.00 '
            'Paid on 03.01.2027 Due 03.01.2028 -HDFC Life',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 912000);
      expect(r?.paidOn, CalDate(2027, 1, 3));
      expect(r?.renewsOn, CalDate(2028, 1, 3));
      expect(r?.policyRefLast4, '1948');
    });

    test('a terse certificate reads its start and sum insured', () {
      final r = _sms(
        'VM-SUKOON',
        'Your motor Ins certificate. Start 9th Jan 2027 Pol MC/27/0448123 '
            'SI AED 88,000.00 -Sukoon Insurance',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.startOn, CalDate(2027, 1, 9));
      expect(r?.sumInsuredMinor, 8800000);
      expect(r?.policyRefLast4, '8123');
    });
  });

  group('short renewal reminders', () {
    test('"ends DATE. Renew @ Rs" reads as a renewal due', () {
      final r = _sms(
        'VM-CAREHL',
        'Alert: Health insurance ****4471 with Care Health ends 18/03/2027. '
            'Renew @ Rs 12,340 today. T&C apply.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, CalDate(2027, 3, 18));
      expect(r?.premiumMinor, 1234000);
      expect(r?.currency, 'INR');
      expect(r?.policyRefLast4, '4471');
      expect(r?.policyKind, PolicyKind.health);
    });

    test('"exp DATE" and a short premium word', () {
      final r = _sms(
        'VM-GODIGT',
        'Car Pol XXXX8812 with Digit exp 05-Feb-2027. Renew for Prem '
            'Rs.4,120.40 & keep your NCB.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, CalDate(2027, 2, 5));
      expect(r?.premiumMinor, 412040);
      expect(r?.policyKind, PolicyKind.motor);
    });

    test('guard: a membership that ends is no insurance', () {
      expect(
        _sms(
          'VM-FITGYM',
          'Reminder! Your gym membership 0042 ends 04-May-2027. '
              'Renew @ Rs 2,000.',
        ),
        isNull,
      );
    });

    test('guard: an offer that ends is no renewal', () {
      final r = _sms(
        'VM-SMPINS',
        'Get health cover from Rs 499/month. Offer ends 31-Jan-2027. '
            'Buy now at exmpl.in',
      );
      expect(r, isNull);
    });
  });

  group("a claims administrator's cashless decision", () {
    test('the insurer named mid-sentence, the decision a bare word', () {
      final r = _sms(
        'AD-MDINDA',
        'MDIndia TPA: Pre-auth request PA77120 (policy XXXXX7781, insurer '
            'Star Health) APPROVED for Rs.48,200.00. Final bill as per terms.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.insurer, 'Star Health');
      expect(r?.claimStatus, ClaimStatus.approved);
      expect(r?.claimAmountMinor, 4820000);
      expect(r?.policyRefLast4, '7781');
    });

    test('a rejection reads as rejected', () {
      final r = _sms(
        'VM-RAKSHA',
        'Raksha TPA: Cashless request CL55102 (policy XXXX2210, insurer '
            'Niva Bupa) REJECTED. Reason sent to your e-mail.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.rejected);
    });

    test('guard: a network list is no decision', () {
      expect(
        _sms(
          'VM-MDINDA',
          'Cashless facility is available at 9,000 approved hospitals. '
              'Download the app to find one near you.',
        ),
        isNull,
      );
    });
  });

  group('group health enrolment', () {
    const body =
        'Dear Asha,\n\n'
        'You and your family have been enrolled under the group health '
        'insurance of Contoso Analytics Pvt Ltd.\n\n'
        'Insurer        : Star Health and Allied Insurance\n'
        'Policy number  : 7712/55019283/00/000\n'
        'Policy period  : 01.04.2027 to 31.03.2028\n'
        'Sum insured    : Rs. 3 Lakh (floater)\n\n'
        'Download your e-card from the app.\n\nHR Team';

    test('from the employer: insurer by its label, period, cover', () {
      final r = _read(
        'Contoso HR <benefits@contoso.example.in>',
        'Group health insurance enrolment confirmed',
        body,
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.insurer, contains('Star Health'));
      expect(r?.startOn, CalDate(2027, 4, 1));
      expect(r?.renewsOn, CalDate(2028, 3, 31));
      expect(r?.sumInsuredMinor, 30000000);
      expect(r?.currency, 'INR');
      expect(r?.policyKind, PolicyKind.health);
    });

    test('guard: an invitation to enrol is no enrolment', () {
      final r = _read(
        'Contoso HR <benefits@contoso.example.in>',
        'Enrol your dependants',
        'Dear Asha,\n\nYou can enrol your spouse and children in the group '
            'health insurance before 31 Jan 2027. Reply to this mail with '
            'their details.\n\nHR Team',
      );
      expect(r, isNull);
    });
  });

  group("a UAE app digest's claim line", () {
    test('administrator then insurer: the insurer carries the policy', () {
      final r = _read(
        'Notification summary <digest@device.local>',
        'Notification summary',
        'Notifications (3)\n'
            'Nextcare · Claim R55120931 on Orient policy HC-2027-1140022: '
            'approved for AED 1,150.00.\n'
            'Careem · Your ride is arriving\n'
            'Noon · Deals end tonight',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.insurer, 'Orient Insurance');
      expect(r?.claimStatus, ClaimStatus.approved);
      expect(r?.claimAmountMinor, 115000);
      expect(r?.currency, 'AED');
      expect(r?.policyRefLast4, '0022');
    });

    test('guard: "Orient" inside a longer word is no insurer', () {
      final r = _read(
        'Sample Health <claims@nivabupa.com>',
        'Claim update',
        'Your claim CLM-77120 under policy 31409912 for Rs.12,000 has been '
            'approved. Orientation session details are in the app.',
      );
      expect(r?.insurer, isNot('Orient Insurance'));
    });
  });

  group("a travel certificate's medical expenses limit", () {
    test('a foreign limit beside a premium in dirhams is the sum insured', () {
      final r = _read(
        'Sample Travel <travel@sukoon.com>',
        'Your travel certificate',
        'Your single trip travel insurance is confirmed.\n\n'
            'Certificate no.: TRV2710442\n'
            'Cover from: Mar 3, 2027\n'
            'Cover to: Mar 12, 2027\n'
            'Medical expenses limit: EUR 30,000\n'
            'Premium: AED 188.00',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.sumInsuredMinor, 3000000);
      expect(r?.sumInsuredCurrency, 'EUR');
      expect(r?.premiumMinor, 18800);
      expect(r?.currency, 'AED');
    });

    test('guard: a baggage limit is no sum insured', () {
      final r = _read(
        'Sample Travel <travel@sukoon.com>',
        'Your travel certificate',
        'Your single trip travel insurance is confirmed.\n\n'
            'Certificate no.: TRV2710443\n'
            'Cover from: Mar 3, 2027\n'
            'Cover to: Mar 12, 2027\n'
            'Baggage delay limit: USD 500\n'
            'Premium: AED 188.00',
      );
      expect(r?.sumInsuredMinor, isNull);
    });
  });

  group('family takaful protection plan', () {
    test('is life cover', () {
      final r = _read(
        'Sample Takaful <certificates@takafulemarat.com>',
        'Your takaful certificate TKF-201-55012',
        'We are pleased to confirm that your family takaful protection '
            'plan has been issued.\n\nCertificate number: TKF-201-55012\n'
            'Commencement date: Feb 1, 2027\nCover amount: AED 750,000\n'
            'Contribution: AED 410.00 (monthly)',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyKind, PolicyKind.lifeTerm);
    });

    test('guard: a family takaful savings plan is not term cover', () {
      final r = _read(
        'Sample Takaful <certificates@takafulemarat.com>',
        'Your takaful certificate TKF-201-55013',
        'We are pleased to confirm that your family takaful savings plan '
            'has been issued.\n\nCertificate number: TKF-201-55013\n'
            'Commencement date: Feb 1, 2027\n'
            'Contribution: AED 900.00 (monthly)',
      );
      expect(r?.policyKind, isNot(PolicyKind.lifeTerm));
    });
  });

  group("changes to a policy's records are servicing", () {
    for (final (name, body) in [
      (
        'nominee change processed',
        'Your request for change of nominee under policy 7701552891 has '
            'been processed. The updated details are in the policy document.',
      ),
      (
        'address updated',
        'Your communication address has been updated for policy '
            '7701552891. The policy schedule will show the new address.',
      ),
      (
        'mobile number updated',
        'Update of mobile number in policy 7701552891 has been completed '
            'successfully. Refer to your policy certificate for details.',
      ),
    ]) {
      test(name, () {
        expect(
          _read(
            'Sample General <service@royalsundaram.in>',
            'Your request for policy XXXXXX2891 is complete',
            body,
          ),
          isNull,
        );
      });
    }

    test('guard: a renewal notice that asks to update contacts is due', () {
      final r = _read(
        'Sample General <renewals@royalsundaram.in>',
        'Renewal reminder',
        'Your motor policy 7701552891 is due for renewal on 20/02/2027.\n'
            'Renewal premium: Rs. 8,450.00\n'
            'Please update your mobile number if it has changed.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });

    test('guard: a new policy that prints its nominee is issued', () {
      final r = _read(
        'Sample Life <newbusiness@hdfclife.com>',
        'Policy issued',
        'Your policy 55120931 has been issued.\n'
            'Nominee: Spouse\nDate of commencement: 05 Jan 2027\n'
            'Annual premium: Rs. 24,000.00',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });
  });
}
