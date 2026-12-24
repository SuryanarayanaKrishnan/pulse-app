// Miss classes found by the sixth fresh held-out batch (#646), written here
// in new wording so the rules are general capabilities, not patches tuned
// to the corpus: employer group cover announced by HR (insurer or TPA and a
// group policy number), UAE motor "your policy is ready", takaful
// contribution receipts, online renewal payments whose renewed policy is
// still to come, "From 00:00 hrs of ... to midnight of ..." periods, due
// dates printed without a year, a premium printed only in the subject, a
// slashed policy number wrapped over a line, airline and baggage claims
// that are never insurance, and the brand a footer says the mail goes by.
// Each group also holds overreach guards: mails that look close but must
// not change kind or must stay unread. Synthetic data only.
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

const _hr = 'People Desk <people@samplelogistics.com>';
const _uae = 'Sample Insurance <care@sampleinsure.ae>';
const _india = 'Sample General <service@samplegeneral.co.in>';

void main() {
  group('employer group cover announced by HR', () {
    test('table layout: insurer, TPA, group policy number, cover start', () {
      final r = _read(
        _hr,
        'Your 2027 medical cover is live',
        'Dear colleagues,\n\n'
            'The company group health insurance for 2027 has now been '
            'arranged with our new insurer.\n\n'
            'Insurer            Orient Insurance\n'
            'TPA                Sample Care Administrators\n'
            'Group policy no.   GHP/27/004512\n'
            'Employee code      SL00981\n'
            'Cover start date   01/01/2027\n\n'
            'Nothing is deducted from your salary for your own cover.\n\n'
            'Regards,\nPeople Desk',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.insurer, 'Orient Insurance');
      expect(r?.policyKind, PolicyKind.health);
      expect(r?.startOn, const CalDate(2027, 1, 1));
      expect(r?.policyRefLast4, '4512');
    });

    test('bullets with a floater sum insured in rupees', () {
      final r = _read(
        _hr,
        'GMC renewal - cards inside',
        'Hello all,\n\nOur GMC for the new policy year is in place. Health '
            'cards are attached for you and your dependants.\n\n'
            '• Insurer: Sample Assurance Co. Ltd.\n'
            '• TPA: Sample Health TPA Pvt. Ltd.\n'
            '• Group policy number: GMC-2027-118823\n'
            '• Cover start date: 1st April 2027\n'
            '• Floater sum insured: Rs. 3,00,000\n\n'
            'HR Team',
        at: DateTime.utc(2027, 3, 25, 6),
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyKind, PolicyKind.health);
      expect(r?.startOn, const CalDate(2027, 4, 1));
      expect(r?.sumInsuredMinor, 30000000);
      expect(r?.currency, 'INR');
      expect(r?.policyRefLast4, '8823');
    });

    test(
      'a member certificate number printed beside the group number wins',
      () {
        final r = _read(
          _hr,
          'Group medical insurance - your certificate',
          'Team,\n\nThe group medical insurance cover has been placed.\n'
              'Insurer: Orient Insurance\n'
              'Group policy number: GRP-772001\n'
              'Certificate no.: CRT-55190344\n'
              'Cover start date: 01 Jan 2027',
        );
        expect(r?.kind, InsuranceMailKind.policyIssued);
        expect(r?.policyRefLast4, '0344');
      },
    );

    test('guard: open enrolment with no policy number is not a policy', () {
      final r = _read(
        _hr,
        'Reminder: choose your medical plan',
        'Hi all,\n\nEnrolment for next year\'s group medical insurance '
            'closes on 10 December 2026. Pick a plan or add dependants:\n'
            '- Insurer: Orient Insurance\n'
            '- Top-up cover AED 100,000: AED 410 a year\n'
            'Please choose in the HR portal.',
      );
      expect(r, isNull);
    });

    test('guard: a hospital pre-authorisation naming insurer and TPA', () {
      final r = _read(
        'Insurance Desk <tpa.desk@samplehospital.in>',
        'Cashless request sent',
        'Dear Sir/Madam,\n\nWe have sent the cashless request to your '
            'insurer\'s TPA.\n'
            '- Patient: A Sample\n'
            '- Insurer / TPA: Sample General / Sample Health TPA\n'
            '- Planned admission: 04.01.2027\n'
            '- Estimated cost: Rs. 1,20,000.00\n',
      );
      expect(r, isNull);
    });

    test('guard: a card\'s complimentary cover under a master policy', () {
      final r = _read(
        'Sample Bank Cards <offers@samplecards.com>',
        'Travel worry free',
        'Your card comes with complimentary travel insurance.\n'
            'Insurer: Sample General\nMaster policy no. 55120934.\n'
            'Cardholders enjoy cover of up to AED 250,000.',
      );
      expect(r, isNull);
    });
  });

  group('UAE motor policy ready', () {
    test('text layout with IDV and VAT lines', () {
      final r = _read(
        'Motor Desk <motor@sampleinsure.ae>',
        'Your car insurance',
        'Dear Customer,\n\nYour car insurance policy is ready and the '
            'insurance details have been linked with the traffic authority.\n\n'
            'Policy No: MTR/SHJ/27/0045123\n'
            'Vehicle: Sample SUV 2024\n'
            'Period of cover: 02 Jan 2027 - 01 Jan 2028\n'
            'Insured value: AED 98,000\n'
            'Premium: AED 2,380.95\nVAT 5%: AED 119.05\n'
            'Total Premium: AED 2,500.00',
        at: DateTime.utc(2027, 1, 1, 6),
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyKind, PolicyKind.motor);
      expect(r?.startOn, const CalDate(2027, 1, 2));
      expect(r?.premiumMinor, 250000);
      expect(r?.currency, 'AED');
      expect(r?.policyRefLast4, '5123');
    });

    test('subject names the policy number before "issued"', () {
      final r = _read(
        'Motor Desk <motor@sampleinsure.ae>',
        'Motor policy AUH/MC/27/66120 issued',
        'Dear Customer,\n\nPlease find your motor policy details.\n'
            'Policy No: AUH/MC/27/66120\n'
            'Insurance period: 15/01/2027 - 14/01/2028\n'
            'Total Premium: AED 1,890',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.startOn, const CalDate(2027, 1, 15));
    });

    test('guard: a renewal quote that "is ready for renewal" stays due', () {
      final r = _read(
        'Motor Desk <motor@sampleinsure.ae>',
        'Motor renewal',
        'Dear Customer,\n\nYour motor policy is ready for renewal.\n'
            'Policy No: MTR/DXB/26/0099812\nExpiry date: 05/01/2027\n'
            'Renewal premium: AED 2,145.00',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 1, 5));
    });

    test('guard: the traffic authority\'s registration reminder', () {
      final r = _read(
        'RTA <noreply@sampleroads.ae>',
        'Registration expiring',
        'Dear Vehicle Owner,\n\nYour vehicle registration expires on '
            '14/01/2027. Make sure your vehicle has valid insurance before '
            'you renew.',
      );
      expect(r, isNull);
    });
  });

  group('takaful contributions', () {
    test('contribution acknowledged with thanks, two digit year', () {
      final r = _read(
        'Sample Takaful <service@sampletakaful.ae>',
        'Contribution received',
        'Dear Participant,\n\nWe acknowledge with thanks the receipt of your '
            'contribution of AED 2,410.50 towards takaful certificate '
            'TKF-HL-27-000771 on 18/12/26.\n\nYour certificate remains in '
            'force.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 241050);
      expect(r?.currency, 'AED');
      expect(r?.paidOn, const CalDate(2026, 12, 18));
      expect(r?.policyRefLast4, '0771');
    });

    test('guard: a contribution still due is not a receipt', () {
      final r = _read(
        'Sample Takaful <service@sampletakaful.ae>',
        'Contribution due',
        'Dear Participant,\n\nYour contribution of AED 2,410.50 for takaful '
            'certificate TKF-HL-27-000771 is due on 05/01/2027. We will '
            'acknowledge receipt once it is paid.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 1, 5));
    });
  });

  group('online renewal payment with the policy still to come', () {
    test('renewed policy "will be emailed": a receipt with its paid date', () {
      final r = _read(
        _india,
        'Transaction successful',
        'Payment received!\n\nThanks, we have received your payment for '
            'renewing your policy.\n\n'
            'Policy No.: 33017720018\n'
            'Amount Paid: Rs. 18,240.00\n'
            'Date and Time: 16-12-2026 21:05\n\n'
            'Your renewed policy schedule will be emailed to you within 2 '
            'working days.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 12, 16));
      expect(r?.premiumMinor, 1824000);
    });

    test('guard: a renewal that says it is done stays issued', () {
      final r = _read(
        _india,
        'Policy renewed',
        'Dear Customer,\n\nYour policy 33017720018 has been renewed. The '
            'printed copy will be sent by courier.\n'
            'Period: 20/12/2026 to 19/12/2027\nPremium: Rs. 18,240.00',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.startOn, const CalDate(2026, 12, 20));
    });

    test('guard: "will be issued once paid" is not an issued policy', () {
      final r = _read(
        _india,
        'Complete your renewal',
        'Dear Customer,\n\nYour renewal premium of Rs. 18,240.00 for policy '
            '33017720018 is due on 28/12/2026. Your policy will be issued '
            'once the payment is received.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });
  });

  group('dates: periods by the hour and due dates with no year', () {
    test('From 00:00 hrs of ... to midnight of ...', () {
      final r = _read(
        _uae,
        'Policy schedule',
        'Your policy has been issued.\nPolicy Number: HM-27-004410\n'
            'Period of Insurance: From 00:00 hrs of 3rd Feb 2027 to '
            'midnight of 2nd Feb 2028\nTotal Premium: AED 1,050.00',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.startOn, const CalDate(2027, 2, 3));
    });

    test('"12:00 noon on" and a two digit year spelling', () {
      final r = _read(
        _india,
        'Policy issued',
        'Your policy is now active.\nPolicy No: 90012233\n'
            'Cover: From 12:00 hrs on 05 Jan\'27 to midnight on 04 Jan\'28\n'
            'Premium: Rs. 7,400',
      );
      expect(r?.startOn, const CalDate(2027, 1, 5));
    });

    test('a December mail: "due on 9 February" is the coming February', () {
      final r = _read(
        _india,
        'Premium reminder',
        'Dear Customer,\n\nThe premium of Rs. 6,210.00 for policy 70451198 '
            'is due on 9 February. Please pay on time.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 2, 9));
    });

    test('month first with an ordinal: "falls due January 3rd"', () {
      final r = _read(
        _india,
        'Auto debit ahead',
        'Your premium of Rs. 4,100.00 for policy 70451198 falls due '
            'January 3rd and will be debited from your account.',
      );
      expect(r?.renewsOn, const CalDate(2027, 1, 3));
    });

    test('a past day with no year stays in the past', () {
      final r = _read(
        _india,
        'Premium receipt',
        'We have received your premium of Rs. 6,210.00 for policy 70451198 '
            'on 14 Dec. Thank you.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 12, 14));
    });

    test('guard: no mail date, no year: no date is made up', () {
      final r = detectInsuranceMail(
        from: _india,
        subject: 'Premium reminder',
        body:
            'The premium of Rs. 6,210.00 for policy 70451198 is due on 9 '
            'February.',
      );
      expect(r?.renewsOn, isNull);
    });

    test('guard: "May" in a sentence is not a date', () {
      final r = _read(
        _india,
        'Premium reminder',
        'The premium of Rs. 6,210.00 for policy 70451198 is due on '
            '28/12/2026. You may 2 times retry the auto debit.',
      );
      expect(r?.renewsOn, const CalDate(2026, 12, 28));
    });
  });

  group('subject only facts and wrapped numbers', () {
    test('premium and due date only in the subject, "Dhs." spelling', () {
      final r = _read(
        _uae,
        'Renewal reminder | Policy 66120934 | Premium Dhs. 1,204.75 | Due 30/01/27',
        '<html><body><p>Dear Customer,</p><p>Your renewal notice is '
            'attached.</p></body></html>',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 120475);
      expect(r?.currency, 'AED');
      expect(r?.renewsOn, const CalDate(2027, 1, 30));
    });

    test('a PDF line ends on "policy" and the number starts the next', () {
      final r = _read(
        _uae,
        'Policy terminated',
        'Page 1 of 1\nDear Policyholder,\n\nAs the premium due on 2 November '
            '2026 for the policy\nLIF/DXB/26/7712093 was not paid within the '
            'grace period, the policy has lapsed and the cover has ceased.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.policyRefLast4, '2093');
    });

    test('a slashed number cut after a slash', () {
      final r = _read(
        _uae,
        'Policy cancelled',
        'Dear Customer,\nYour policy number HME/26/\n004417 has been '
            'cancelled at your request.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.policyRefLast4, '4417');
    });
  });

  group('claims that are not insurance', () {
    test('guard: an airline\'s baggage compensation', () {
      final r = _read(
        'Baggage Services <baggage@sampleair.com>',
        'Delayed bag compensation',
        'We are sorry your suitcase was delayed. Reference DXBSA77120.\n'
            'An interim payment of AED 350.00 has been approved. This is not '
            'an insurance claim.',
      );
      expect(r, isNull);
    });

    test('guard: a lost bag claim from an airport handler', () {
      final r = _read(
        'Lost and Found <claims@sampleairport.ae>',
        'Your claim update',
        'Your claim CLM-882301 for the lost bag has been approved for '
            'AED 900.00. Please share your bank details.',
      );
      expect(r, isNull);
    });

    test('keeps: a travel insurer paying a baggage delay claim', () {
      final r = _read(
        'Claims <claims@sampleinsure.ae>',
        'Claim settled',
        'Dear Customer,\n\nYour claim CLM-4410982 under travel insurance '
            'policy TRV-26-008812 for baggage delay has been settled for '
            'AED 750.00.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.claimAmountMinor, 75000);
    });
  });

  group('the brand a footer names', () {
    test('"used by Sample Shield under licence" names an unknown insurer', () {
      final r = _read(
        'Policy Desk <policy@mailer-sample.com>',
        'Premium receipt',
        'Received with thanks the premium for policy SH-77120934.\n'
            'Amount: Rs. 5,400.00\nReceipt date: 12/12/2026\n\n'
            '----------------------------------------\n'
            'Trade logo displayed above belongs to the respective owner and '
            'is used by Sample Shield under licence.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'Sample Shield');
    });
  });
}
