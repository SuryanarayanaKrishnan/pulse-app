// Miss classes found by the eighth fresh held-out batch (#680), written
// here in new wording so the rules are general capabilities, not patches
// tuned to the corpus: a receipt that also names the next due date; a
// surrender paid out; a policy that lapsed and terminated or was cancelled
// with a residence visa; a broker's renewal that lists other insurers'
// prices; one-row pipe tables, lakh written "Lacs", a currency named only
// in a column header and "Prem" in a text message; claims administrators
// (TPAs): paid by transfer, never the insurer, a member ID is no policy
// number; policy numbers with a short last group and a new number printed
// under the previous one; quotes. One structural rule: disclaimers and
// conditional sentences ("may", "is subject to", "in case of", "only
// after", "quotation only") never decide what a mail is. And when two
// values are equally likely the field is left empty rather than guessed.
// Each group also holds overreach guards. Synthetic data only.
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

const _lifeIn = 'Sample Life <care@samplelife.co.in>';
const _generalIn = 'Sample General Insurance <service@samplegeneral.co.in>';
const _uae = 'Sample Insurance <care@sampleinsure.ae>';
const _brokerAe = 'Policy Desk <renew@insurancemarket.ae>';
const _brokerIn = 'Policy Desk <renew@policybazaar.com>';
const _tpaKnown = 'NEXtCARE Claims <claims@nextcarehealth.com>';
const _tpaOther = 'Sample TPA <claims@sampletpa.com>';

void main() {
  group('a receipt that names the next due date', () {
    test('auto debit receipt with the next premium date stays a receipt', () {
      final r = _read(
        _lifeIn,
        'Payment confirmation',
        'Dear Policyholder,\n\nYour premium of Rs. 18,240.50 for policy '
            'LP77120456 was collected by standing instruction on '
            '04-Dec-2026. Thank you.\n\nNext premium due date: 04-Dec-2027.\n\n'
            'Your premium paid certificate for the year is now available on '
            'the customer portal.\n\nSample Life Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 12, 4));
      expect(r?.premiumMinor, 1824050);
      expect(r?.renewsOn, const CalDate(2027, 12, 4));
      expect(r?.policyRefLast4, '0456');
    });

    test('guard: a renewal notice that recalls the last receipt stays due', () {
      final r = _read(
        _lifeIn,
        'Premium reminder',
        'Dear Policyholder,\n\nThe premium of Rs. 9,600.00 for policy '
            'LP55018832 falls due on 15/01/2027. Last premium paid on '
            '15/01/2026.\n\nSample Life Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 1, 15));
    });

    test('guard: a premium paid certificate mail is no receipt', () {
      final r = _read(
        _lifeIn,
        'Premium paid certificate for FY 2025-26',
        'Dear Policyholder,\n\nPlease find your premium paid certificate '
            'for policy LP77120456 for the financial year 2025-26. We have '
            'received premiums of Rs. 18,240.50 during the year.\n\n'
            'Sample Life Insurance Co. Ltd',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });
  });

  group('a policy that ended', () {
    test('surrender paid out ends the policy as surrendered', () {
      final r = _read(
        _lifeIn,
        'Surrender payout for policy 66120098',
        'Dear Customer,\n\nAs requested, we have completed the surrender of '
            'your savings plan.\n\nPolicy number: 66120098\nSurrender value '
            'paid: INR 1,12,400.00\nPaid on: 02/12/2026\n\nWith this payout '
            'the plan stands closed and no further benefits are due. Tax, '
            'where applicable, has been deducted at source.\n\n'
            'Sample Life Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.surrendered);
      expect(r?.policyRefLast4, '0098');
    });

    test('a request to surrender processed, value transferred', () {
      final r = _read(
        _lifeIn,
        'Your surrender request',
        'Dear Customer,\n\nWe have executed your request for surrender of '
            'policy 40028811.\nSurrender value: Rs 58,200.00 transferred by '
            'NEFT on 10-12-2026.\nWith the transfer of the surrender value, '
            'the policy has terminated.\n\nSample Life',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.surrendered);
    });

    test('guard: a surrender value quoted in a statement ends nothing', () {
      final r = _read(
        _lifeIn,
        'Your policy statement',
        'Dear Customer,\n\nPolicy number: 66120098\nPolicy status: In force\n'
            'Surrender value as on 30/11/2026: Rs 1,12,400.00\n'
            'Next premium due on 15/03/2027: Rs 24,000.00\n\nSample Life',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });

    test('status lapsed and terminated after the revival period', () {
      final r = _read(
        _lifeIn,
        'Policy status',
        'Dear Customer,\n\nPolicy Number: TL90112233\n'
            'Current status: LAPSED / TERMINATED\n\nNo premium was received '
            'within the revival period, which has now passed. The term plan '
            'has therefore terminated and no benefit is payable.\n\n'
            'Sample Life',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
      expect(r?.policyRefLast4, '2233');
    });

    test('cancellation after a residence visa was cancelled', () {
      final r = _read(
        _uae,
        'Medical cover cancelled',
        'Dear Member,\n\nWe confirm the cancellation of your medical '
            'insurance policy MED/2026/440021 with effect from 18/12/2026, '
            'as your residence visa has been cancelled.\n\nMember cards '
            'issued under this policy are no longer valid and claims after '
            'that date are not covered.\n\nSample Insurance PSC',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.cancelled);
      expect(r?.policyRefLast4, '0021');
    });

    test('guard: a warning that the policy may lapse is a premium due', () {
      final r = _read(
        _lifeIn,
        'Premium overdue',
        'Dear Customer,\n\nThe premium of Rs 7,450.00 for policy TL90112233 '
            'was due on 01/12/2026 and is still unpaid. In case of '
            'non-payment within the grace period the policy will be '
            'terminated. Please pay by 31/12/2026.\n\nSample Life',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });

    test('guard: an old card no longer valid next to a new card issued', () {
      final r = _read(
        _uae,
        'Your new medical card',
        'Dear Member,\n\nYour medical policy MED/2026/440021 has been '
            'renewed. Your new e-card is attached; the old card is no longer '
            'valid.\n\nSample Insurance PSC',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });

    test('guard: the auto debit for a policy cancelled ends nothing', () {
      final r = _read(
        _lifeIn,
        'Mandate update',
        'Dear Customer,\n\nWe confirm the cancellation of your auto debit '
            'mandate for policy LP77120456. Future premiums can be paid '
            'online.\n\nSample Life',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });
  });

  group('a broker renewal with other insurers prices', () {
    test('the held insurer price is the premium', () {
      final r = _read(
        _brokerAe,
        'Time to renew your Orient Insurance car cover',
        'Hi,\n\nYour Orient Insurance motor policy MOT-26-7731902 renews on '
            '09/01/2027.\n\nYour Orient Insurance renewal: AED 2,140.00\n'
            'Other quotes for the same car:\n* Sukoon: AED 1,980.00\n'
            '* GIG Gulf: AED 2,305.00\n\nReply to this mail to switch.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.insurer, 'Orient Insurance');
      expect(r?.premiumMinor, 214000);
      expect(r?.currency, 'AED');
      expect(r?.policyRefLast4, '1902');
    });

    test('rupee prices, held insurer listed last', () {
      final r = _read(
        _brokerIn,
        'Renewal due: ICICI Lombard health policy 4128/551200/00/000',
        'Dear Customer,\n\nYour ICICI Lombard health policy expires on '
            '22-01-2027. Compare before you renew:\n'
            'Star Health: Rs 21,450\nNiva Bupa: Rs 23,980\n'
            'Continue with ICICI Lombard: Rs 22,610\n\nTeam Policy Desk',
      );
      expect(r?.premiumMinor, 2261000);
      expect(r?.currency, 'INR');
    });

    test('guard: two prices for the held insurer leave it empty', () {
      final r = _read(
        _brokerAe,
        'Time to renew your Orient Insurance car cover',
        'Hi,\n\nYour Orient Insurance motor policy MOT-26-7731902 renews on '
            '09/01/2027.\n\nOrient Insurance comprehensive: AED 2,140.00\n'
            'Orient Insurance third party: AED 910.00\nSukoon: AED 1,980.00',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, isNull);
    });
  });

  group('tables and short forms', () {
    test('a one-row pipe table with the sum insured in Lacs', () {
      final r = _read(
        _generalIn,
        'Renewal reminder',
        'Dear Customer,\n\nYour cover is up for renewal:\n\n'
            'Policy Number | Plan | Sum Insured | Renewal Date | Premium Due\n'
            'SG/H/7781245 | Family Shield | Rs 7.5 Lacs | 12/02/2027 | '
            'Rs 16,320.00\n\nSample General Insurance',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.sumInsuredMinor, 75000000);
      expect(r?.premiumMinor, 1632000);
      expect(r?.renewsOn, const CalDate(2027, 2, 12));
      expect(r?.policyRefLast4, '1245');
    });

    test('guard: a pipe line of plain words is no table', () {
      final r = _read(
        _generalIn,
        'Renewal reminder',
        'Home | Claims | Renew | Contact\nYour policy SG/H/7781245 is due '
            'for renewal on 12/02/2027. Renewal premium: Rs 16,320.00',
      );
      expect(r?.premiumMinor, 1632000);
      expect(r?.renewsOn, const CalDate(2027, 2, 12));
    });

    test('premiums falling due listed in a table with the currency in the '
        'header', () {
      final r = _read(
        'LIC <notice@licindia.com>',
        'Premium due notice',
        'Dear Policyholder,\n\nPremiums falling due on your policies are '
            'shown below.\n\n'
            'Policy #      Due Date      Amount (Rs.)\n'
            '552100873     05/01/2027    4812.40\n'
            '552100991     19/03/2027    11005.00\n\nBranch Office',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 481240);
      expect(r?.currency, 'INR');
      expect(r?.renewsOn, const CalDate(2027, 1, 5));
      expect(r?.policyRefLast4, '0873');
    });

    test('guard: a table of premiums paid so far stays a history', () {
      final r = _read(
        'LIC <notice@licindia.com>',
        'Premium due notice',
        'Dear Policyholder,\n\nPremium due on 05/01/2027 for policy '
            '552100873: Rs. 4,812.40\n\nPremiums paid so far:\n'
            'Policy #      Paid on       Amount (Rs.)\n'
            '552100873     05/01/2026    4812.40\n'
            '552100873     05/01/2025    4650.00\n',
      );
      expect(r?.premiumMinor, 481240);
    });

    test('"Prem Rs." in a text message', () {
      final r = _read(
        'LIC <alerts@licindia.com>',
        'Due alert',
        'Prem Rs.6125.75 of Pol 600123784 due 02-JAN-2027. Ignore if paid.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 612575);
      expect(r?.currency, 'INR');
      expect(r?.renewsOn, const CalDate(2027, 1, 2));
    });

    test('a whole text message in the subject line', () {
      final r = _read(
        'LIC <alerts@licindia.com>',
        'Prem Rs.6125.75 of Pol 600123784 due 02-JAN-2027. Ignore if paid.',
        '',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 612575);
    });
  });

  group('claims administrators', () {
    test('paid by bank transfer is paid; the insurer named, not the TPA', () {
      final r = _read(
        _tpaKnown,
        'Claim processed',
        'Dear Member,\n\nYour claim is complete.\n\nClaim no: 88120044\n'
            'Member number: 302-119-55120073-01\nPolicy no: OHP-55210931\n'
            'Insurer: Orient Insurance PJSC\nAmount approved: AED 1,905.40\n'
            'Settlement status: Paid via bank transfer to IBAN ending 2271\n'
            '\nThe transfer may take up to 3 working days.\n\nNEXtCARE',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.insurer, 'Orient Insurance');
      expect(r?.policyRefLast4, '0931');
      expect(r?.claimAmountMinor, 190540);
    });

    test('a TPA claim letter with only a member ID gives no policy number', () {
      final r = _read(
        _tpaOther,
        'Claim update',
        'Dear Member,\n\nClaim no: 77120039\nMember ID: 410-552-7781-02\n'
            'Insurer: Sample Insurance PSC\nAmount approved: AED 640.00\n'
            'Payment status: Paid by bank transfer.\n',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.policyRefLast4, isNull);
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.insurer, isNot(contains('tpa')));
    });

    test(
      'guard: a TPA with no insurer named is never given as the insurer',
      () {
        final r = _read(
          _tpaOther,
          'Claim update',
          'Dear Member,\n\nClaim no: 77120039\nAmount approved: AED 640.00\n'
              'Your claim has been approved.\n',
        );
        expect(r?.insurer.toLowerCase(), isNot(contains('sampletpa')));
      },
    );

    test("guard: an insurer's own claim letter keeps its member number", () {
      final r = _read(
        _uae,
        'Claim update',
        'Dear Member,\n\nYour claim 99120871 has been approved.\n'
            'Member ID: SMP-0091-4471\nApproved amount: AED 820.00',
      );
      expect(r?.policyRefLast4, '4471');
    });

    test('guard: the excess you pay and an IBAN are no claim amount', () {
      final r = _read(
        _uae,
        'Motor claim approved',
        'Dear Customer,\n\nClaim no: MC-2026-55102\nPolicy no: MOT/26/11902\n'
            'Excess payable by you: AED 350\nRefund to IBAN ending 7712\n'
            'Approved repair cost: AED 6,410\n\nSample Insurance PSC',
      );
      expect(r?.claimAmountMinor, 641000);
    });

    test('guard: money to be transferred later is approved, not paid', () {
      final r = _read(
        _tpaKnown,
        'Claim processed',
        'Dear Member,\n\nClaim no: 88120044\nPolicy no: OHP-55210931\n'
            'Insurer: Orient Insurance PJSC\nAmount approved: AED 1,905.40\n'
            'The amount will be transferred to your account within 5 days.',
      );
      expect(r?.claimStatus, ClaimStatus.approved);
    });
  });

  group('policy numbers', () {
    test('a spaced number with a short last group', () {
      final r = _read(
        _generalIn,
        'Renewal notice',
        'Dear Customer,\n\nPolicy No.\t4410 2287 9013 5527 01\n'
            'Renewal Premium\t₹ 11,250.00\nExpiry Date\t03.02.2027\n',
      );
      expect(r?.policyRefLast4, '2701');
    });

    test('guard: a year after a spaced number is not part of it', () {
      final r = _read(
        _generalIn,
        'Renewal notice',
        'Your policy 4410 2287 9013 5527 expires on 03 Feb 2027. Renewal '
            'premium ₹ 11,250.00.',
      );
      expect(r?.policyRefLast4, '5527');
    });

    test('the new policy number, not the previous one', () {
      final r = _read(
        _generalIn,
        'Your renewed policy',
        'Dear Customer,\n\nYour health policy has been renewed.\n\n'
            'Old Policy Number: 2210/55120933/00/101\n'
            'Policy Number: 2210/66231044/00/102\n'
            'Period: 01/01/2027 to 31/12/2027\nPremium: ₹ 28,400.00',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyRefLast4, '0102');
    });

    test('guard: only a previous number printed is still read', () {
      final r = _read(
        _generalIn,
        'Renewal notice',
        'Dear Customer,\n\nPrevious Policy No: 2210/55120933/00/101 is due '
            'for renewal on 31/12/2026. Renewal premium: ₹ 28,400.00',
      );
      expect(r?.policyRefLast4, '0101');
    });

    test('a policy number wins over a member ID printed first', () {
      final r = _read(
        _uae,
        'Your medical card',
        'Your medical cover is now active.\nMember ID: 7781-0092-55\n'
            'Policy No: SMP/MED/2026/88120\nValid from 01/01/2027 to '
            '31/12/2027',
      );
      expect(r?.policyRefLast4, '8120');
    });
  });

  group('quotes, disclaimers and conditions never decide the kind', () {
    test('a quote that says the cover starts once the premium is received', () {
      final r = _read(
        _generalIn,
        'Your travel quote',
        'Dear Customer,\n\nQuote number: TQ-5512093\nPlan: Explorer Annual\n'
            'Quoted premium: Rs 6,240.00\nValid till: 05/01/2027\n\n'
            'This is a quotation only. Your cover starts only after the '
            'proposal is accepted and the premium is received.',
      );
      expect(r, isNull);
    });

    test('a quote for a policy held, mailed as a receipt look-alike', () {
      final r = _read(
        _uae,
        'Quote for policy TRV/26/551209',
        'Dear Customer,\n\nPolicy no: TRV/26/551209\nThe premium of AED '
            '310.00 has been received in our records as a quote only. This '
            'is a quotation only.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });

    test('guard: a real receipt subject to realisation stays a receipt', () {
      final r = _read(
        _lifeIn,
        'Premium receipt',
        'Dear Customer,\n\nWe have received your premium of Rs 12,000.00 for '
            'policy LP44120987 on 12/12/2026, subject to realisation of the '
            'cheque.\n\nSample Life',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 1200000);
    });

    test('guard: a receipt that says the policy may be downloaded', () {
      final r = _read(
        _lifeIn,
        'Payment received',
        'Dear Customer,\n\nYour premium of Rs 3,410.00 for policy LP44120987 '
            'has been received on 01/12/2026 and the receipt may be '
            'downloaded from our app.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 12, 1));
    });

    test('a renewal notice whose only receipt words are a condition', () {
      final r = _read(
        _generalIn,
        'Renewal notice',
        'Dear Customer,\n\nPolicy no: SG/M/5512098 expires on 28/12/2026. '
            'Renewal premium: Rs 4,120.00.\nIf the premium is received after '
            'the expiry date, an inspection of the vehicle may be needed.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });

    test('guard: "May" the month is no condition', () {
      final r = _read(
        _lifeIn,
        'Premium received',
        'Dear Customer,\n\nWe have received your premium of Rs 5,500.00 for '
            'policy LP44120987 on 4 May 2026.',
        at: DateTime.utc(2026, 5, 4, 8),
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.paidOn, const CalDate(2026, 5, 4));
    });
  });

  group('two equally likely values', () {
    test('two premiums under the same label leave the premium empty', () {
      final r = _read(
        _generalIn,
        'Renewal notice',
        'Dear Customer,\n\nPolicy no: SG/H/9912044 is due for renewal on '
            '10/02/2027.\nPremium: Rs 12,400.00\nPremium: Rs 15,100.00\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, isNull);
    });

    test('guard: a premium and its total keep the total', () {
      final r = _read(
        _generalIn,
        'Renewal notice',
        'Dear Customer,\n\nPolicy no: SG/H/9912044 is due for renewal on '
            '10/02/2027.\nPremium: Rs 12,400.00\nGST: Rs 2,232.00\n'
            'Total premium: Rs 14,632.00\n',
      );
      expect(r?.premiumMinor, 1463200);
    });
  });
}
