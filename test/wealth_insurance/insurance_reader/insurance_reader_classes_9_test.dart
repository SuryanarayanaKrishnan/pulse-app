// Miss classes found by the ninth fresh held-out batch (#688), written
// here in new wording so the rules are general capabilities, not patches
// tuned to the corpus: a claims administrator's (TPA's) cashless approval
// for an insurer it names; a policy a bank sold for a named insurer; a
// policy cancelled after a mortgage closed or because the cover was a
// duplicate; "your insurance is live"; a life premium acknowledgement and
// an instalment receipt; claim letters that state the money paid, that
// authorise treatment, or that only acknowledge; a receipt whose renewed
// papers come later; a lapse after the grace period ran out; premiums
// under "(Amounts in Rs.)", in a member table, as "premium + tax = total",
// in "Renew now for", and a card charge converted from the premium; the
// policy kind in brackets, a policy number with a short last group in a
// sentence, a bilingual label and Zurich Kotak. Extended warranties and
// device protection memberships are never insurance. Each group also holds
// overreach guards. Synthetic data only.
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
const _tpaIn = 'Sample Health TPA <cashless@samplehealthtpa.com>';
const _tpaAe = 'Sample Claims Administrator <approvals@sampleclaims.ae>';
const _bankAe = 'ADCB <insurance@adcb.com>';
const _bankAe2 = 'Emirates NBD <homecover@emiratesnbd.com>';

void main() {
  group('a TPA approves cashless treatment for an insurer', () {
    test('final approval of a hospital stay names the insurer', () {
      final r = _read(
        _tpaIn,
        'Final approval for your hospital stay',
        'Dear Customer,\n\nSample Health TPA has granted the final approval '
            'for your hospitalisation on behalf of The Oriental Insurance '
            'Company Limited.\n\nPolicy No.          : 41022019887766554433\n'
            'CCN                 : SH77120045\nFinal approved amount : '
            'Rs. 61,250.00\nHospital            : Sample Hospital, Pune\n\n'
            'Discharge may now proceed.\n\nSample Health TPA Pvt. Ltd.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.insurer, 'Oriental Insurance');
      expect(r?.claimStatus, ClaimStatus.approved);
      expect(r?.claimAmountMinor, 6125000);
      expect(r?.currency, 'INR');
      expect(r?.policyRefLast4, '4433');
    });

    test('a pre-authorisation granted for a scan', () {
      final r = _read(
        _tpaAe,
        'Pre-authorisation update',
        'Dear Member,\n\nPre-authorisation status: GRANTED\n\nSample Claims '
            'Administrator, on behalf of Sukoon Insurance PJSC\n\n'
            'Request reference : PA55001122\nMember ID         : '
            '200-551177-02\nProvider          : Sample Clinic Dubai\n'
            'Service           : CT scan of the abdomen\nApproved amount   : '
            'AED 2,340.00\n\nCo-payment applies as per your plan.\n\nSample '
            'Claims Administrator LLC',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.insurer, 'Sukoon');
      expect(r?.claimStatus, ClaimStatus.approved);
      expect(r?.claimAmountMinor, 234000);
      expect(r?.currency, 'AED');
    });

    test('a letter that authorises cashless hospitalisation', () {
      final r = _read(
        _tpaIn,
        'Cashless authorisation letter',
        'CASHLESS AUTHORISATION LETTER\n\nTo: The Medical Superintendent, '
            'Sample Hospital\n\nSample Health TPA Pvt. Ltd., on behalf of '
            'The New India Assurance Co. Ltd.\n\nClaim / CCN No.   : '
            'SH55190023\nPolicy No.        : 12030034110000005521\n'
            'Date of admission : 11/12/2026\n\nWe hereby authorise cashless '
            'hospitalisation for an amount of Rs. 45,500.00 (initial '
            'approval) subject to the policy terms.\n\nAuthorised signatory',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.insurer, 'New India Assurance');
      expect(r?.claimStatus, ClaimStatus.approved);
      expect(r?.claimAmountMinor, 4550000);
    });

    test('guard: a TPA network list with cashless facility is no claim', () {
      final r = _read(
        _tpaIn,
        'New hospitals in your cashless network',
        'Dear Member,\n\nCashless facility is now available at three more '
            'network hospitals in Pune on behalf of The Oriental Insurance '
            'Company Limited. Please carry your e-card at admission.\n\n'
            'Sample Health TPA Pvt. Ltd.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.claimUpdate));
    });

    test(
      'guard: an underwriter\'s final approval of a proposal is no claim',
      () {
        final r = _read(
          _lifeIn,
          'Your proposal is approved',
          'Dear Customer,\n\nYour proposal 7700123456 has received final '
              'approval from our underwriting team. Your policy will be issued '
              'once the first premium is realised.\n\nSample Life Insurance '
              'Co. Ltd',
        );
        expect(r?.kind, isNot(InsuranceMailKind.claimUpdate));
      },
    );

    test('guard: a pre-approved loan offer is not read', () {
      final r = _read(
        'Sample Bank <offers@samplebank.example>',
        'You are pre-approved',
        'Dear Customer, you are pre-approved for a personal loan of AED '
            '50,000 at a special rate. Apply in two taps.',
      );
      expect(r, isNull);
    });
  });

  group('a policy a bank sold for a named insurer', () {
    test('a bank\'s home cover renewal underwritten by an insurer', () {
      final r = _read(
        _bankAe,
        'Home cover renewal reminder',
        'Dear Customer,\n\nYour home insurance, arranged through ADCB and '
            'underwritten by Sukoon Insurance PJSC, ends on 18 January 2027.'
            '\n\nPolicy number        : HOM-22-410077\nContents sum insured '
            ': AED 150,000\nAnnual premium (incl. VAT) : AED 642.60\n\nThe '
            'renewal premium will be charged to your card on file unless you '
            'tell us otherwise.\n\nADCB acts as an insurance agent for Sukoon '
            'Insurance PJSC.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.insurer, 'Sukoon');
      expect(r?.policyKind, PolicyKind.home);
      expect(r?.renewsOn, const CalDate(2027, 1, 18));
      expect(r?.premiumMinor, 64260);
      expect(r?.sumInsuredMinor, 15000000);
      expect(r?.policyRefLast4, '0077');
    });

    test('a bank names the insurer on its own line', () {
      final r = _read(
        _bankAe2,
        'Your home insurance renewal',
        'Dear Customer,\n\nYour home contents policy HC-7781204 expires on '
            '05/02/2027. Renewal premium: AED 910.00.\n\nInsurer: GIG Gulf\n\n'
            'Emirates NBD Bancassurance',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.insurer, 'GIG Gulf');
      expect(r?.premiumMinor, 91000);
    });

    test('guard: a bank\'s offer naming an insurer has no policy of yours', () {
      final r = _read(
        _bankAe,
        'Protect your home today',
        'Dear Customer,\n\nGet home insurance underwritten by Sukoon '
            'Insurance PJSC from AED 300 a year. Get a quote in minutes.\n\n'
            'ADCB',
      );
      expect(r, isNull);
    });

    test('guard: a card benefits mail naming the insurer is not read', () {
      final r = _read(
        _bankAe2,
        'Changes to your card benefits',
        'Dear Cardholder,\n\nFrom 1 February 2027 the complimentary travel '
            'insurance on your card will be provided by AXA. Your card '
            'number ending 1234 stays the same.\n\nEmirates NBD',
      );
      expect(r, isNull);
    });
  });

  group('bank mail that is not about a bank-sold policy', () {
    test('guard: a debit alert to an insurer is no policy news', () {
      final r = _read(
        _bankAe2,
        'Debit alert',
        'Dear Customer, AED 1,250.00 has been debited from your account '
            'ending 4421 towards Sukoon Insurance on 14/12/2026. Available '
            'balance AED 8,410.22.',
      );
      expect(r, isNull);
    });

    test('guard: a loan statement naming the property insurer', () {
      final r = _read(
        _bankAe,
        'Your home finance statement',
        'Dear Customer,\n\nYour home finance statement for November is '
            'ready. Outstanding principal: AED 812,400.00. Next instalment: '
            'AED 6,210.00 on 01/01/2027.\n\nProperty insurer: Sukoon '
            'Insurance PJSC\n\nADCB',
      );
      expect(r, isNull);
    });
  });

  group('a policy cancelled after a loan closed or as a duplicate', () {
    test('mortgage closed, bank-sold home policy terminated', () {
      final r = _read(
        _bankAe,
        'Home insurance closed',
        'Dear Customer,\n\nAs your home finance is fully repaid, the home '
            'insurance policy HOM-33-880145 linked to ADCB has been '
            'terminated with effect from 02 December 2026.\n\nInsurer: '
            'Sukoon Insurance PJSC\n\nADCB Bancassurance',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.insurer, 'Sukoon');
      expect(r?.policyRefLast4, '0145');
      expect(r?.endReason, PolicyEndReason.cancelled);
    });

    test('a duplicate car cover cancelled by the insurer', () {
      final r = _read(
        _generalIn,
        'Cancellation of duplicate cover',
        'Dear Customer,\n\nWe have cancelled your two wheeler insurance '
            'policy 3366MC00451209 since the vehicle is already covered by '
            'another insurer. The premium will be refunded within 10 working '
            'days.\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.policyRefLast4, '1209');
      expect(r?.endReason, PolicyEndReason.cancelled);
    });

    test('a cancellation stated after the policy\'s number', () {
      final r = _read(
        _uae,
        'Policy cancelled',
        'Dear Customer,\n\nYour motor policy MT-2026-118844 issued to you '
            'last year has been cancelled at your request from 10/12/2026.\n\n'
            'Sample Insurance PSC',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.cancelled);
    });

    test('guard: a policy purchase cancelled is no policy ended', () {
      final r = _read(
        _generalIn,
        'Your purchase was not completed',
        'Dear Customer,\n\nYour policy purchase QT-551200 has been cancelled '
            'as the payment did not go through. You can buy again any '
            'time.\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });

    test('guard: auto renewal switched off is no policy ended', () {
      final r = _read(
        _uae,
        'Auto renewal turned off',
        'Dear Customer,\n\nThe auto-renewal on your policy MT-2026-118844 '
            'has been cancelled as you asked. Your cover continues until '
            '14/03/2027.\n\nSample Insurance PSC',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });

    test('guard: a change request cancelled is no policy ended', () {
      final r = _read(
        _uae,
        'Request update',
        'Dear Customer,\n\nYour policy address change request for '
            'MT-2026-118844 has been cancelled.\n\nSample Insurance PSC',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });
  });

  group('a policy that is live or whose papers are attached', () {
    test('"your cover is now live" with its dates', () {
      final r = _read(
        _generalIn,
        'Welcome aboard',
        'Hi,\n\nYour travel insurance is now live!\n\nPolicy No: '
            'TR88120044\nValid: 22 Dec 2026 - 05 Jan 2027\nPremium: Rs. '
            '1,180.00 (incl. GST)\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.startOn, const CalDate(2026, 12, 22));
      expect(r?.premiumMinor, 118000);
      expect(r?.policyKind, PolicyKind.travel);
    });

    test('policy document attached', () {
      final r = _read(
        _generalIn,
        'Your home policy',
        'Hi,\n\nThanks for choosing us.\n\nPolicy No: HM55001290\nPeriod: '
            '01 Jan 2027 to 31 Dec 2027\nPremium: Rs. 3,210.00\n\nYour policy '
            'document is attached.\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.startOn, const CalDate(2027, 1, 1));
    });

    test('guard: an offer that is live is not a policy', () {
      final r = _read(
        _generalIn,
        'Sale is live',
        'Hi,\n\nOur year end offer is live! Get 20% off on home insurance '
            'this week only.\n\nSample General Insurance Co. Ltd',
      );
      expect(r, isNull);
    });
  });

  group('a life premium acknowledgement or an instalment receipt', () {
    test('a premium table with tax and the total received', () {
      final r = _read(
        _lifeIn,
        'Premium acknowledgement',
        'Dear Customer,\n\nPremium acknowledgement\n\nPolicy number : '
            '55120987\n\nPremium        : Rs. 24,000.00\nGST            : Rs. '
            '540.00\nTotal received : Rs. 24,540.00\nReceived on    : '
            '02-Dec-2026\n\nSample Life Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 2454000);
      expect(r?.paidOn, const CalDate(2026, 12, 2));
      expect(r?.policyRefLast4, '0987');
    });

    test('a half-yearly instalment received', () {
      final r = _read(
        _generalIn,
        'Instalment received',
        'Dear Customer,\n\nWe have received your half-yearly instalment '
            'premium of Rs. 6,412.30 on 08/12/2026 for your health insurance '
            'policy HL/2026/7781203.\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 641230);
      expect(r?.paidOn, const CalDate(2026, 12, 8));
    });

    test('thanks for paying the monthly premium', () {
      final r = _read(
        _lifeIn,
        'Thank you',
        'Dear Customer,\n\nThank you for paying your monthly premium of '
            'Rs. 2,150.00 on 01/12/2026 for policy 44001288.\n\nSample Life '
            'Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 215000);
    });

    test('guard: an instalment that is still due stays due', () {
      final r = _read(
        _generalIn,
        'Instalment due',
        'Dear Customer,\n\nYour quarterly instalment premium of Rs. 4,000.00 '
            'for policy HL/2026/7781203 is due on 15/01/2027. Please pay to '
            'keep your cover.\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });

    test('guard: a mandate registered is no receipt', () {
      final r = _read(
        _lifeIn,
        'Mandate registered',
        'Dear Customer,\n\nYour e-NACH mandate for policy 44001288 has been '
            'registered successfully. Future premiums will be debited on the '
            'due date.\n\nSample Life Insurance Co. Ltd',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });
  });

  group('what a claim letter says happened', () {
    test('amount paid and the day it was paid', () {
      final r = _read(
        _tpaAe,
        'Claim settled',
        'Dear Member,\n\nWe have processed your claim on behalf of Sukoon '
            'Insurance PJSC.\n\nClaim no.     : RC-55120034\nAmount claimed '
            ': AED 1,900.00\nAmount paid    : AED 1,520.00\nPaid on        : '
            '12/12/2026\n\nSample Claims Administrator',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.claimAmountMinor, 152000);
    });

    test('an acknowledgement with the usual paperwork reminder', () {
      final r = _read(
        _tpaIn,
        'Claim registered',
        'Dear Customer,\n\nYour claim intimation has been registered.\n\n'
            'Sample Health TPA (for The Oriental Insurance Company Limited)'
            '\n\nClaim ID : SH/2026/551200\nEstimated amount : Rs. '
            '30,000.00\n\nKindly send all original bills within 15 days of '
            'discharge.\n\nSample Health TPA',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.submitted);
    });

    test('a receipt that only offers to get in touch if needed', () {
      final r = _read(
        _tpaAe,
        'Claim received',
        'Dear Member,\n\nWe have received your reimbursement claim.\n\nClaim '
            'reference : CL-88120456\nInsurer : Sukoon Insurance PJSC\n'
            'Amount claimed : AED 740.00\n\nWe will reach out to you if we '
            'need any further documents.\n\nSample Claims Administrator',
      );
      expect(r?.claimStatus, ClaimStatus.submitted);
    });

    test('guard: an acknowledgement that asks for a named paper', () {
      final r = _read(
        _tpaAe,
        'Claim received',
        'Dear Member,\n\nWe have received your claim CL-88120457 for AED '
            '740.00 on behalf of Sukoon Insurance PJSC. Please submit the '
            'discharge summary to continue.\n\nSample Claims Administrator',
      );
      expect(r?.claimStatus, ClaimStatus.infoRequested);
    });

    test('guard: amount paid by the member is no settlement', () {
      final r = _read(
        _tpaAe,
        'Claim received',
        'Dear Member,\n\nWe have received your claim CL-88120458 on behalf of '
            'Sukoon Insurance PJSC.\n\nAmount paid by you : AED 640.00\n'
            'Invoice date : 01/12/2026\n\nSample Claims Administrator',
      );
      expect(r?.claimStatus, isNot(ClaimStatus.paid));
    });
  });

  group('the kind: papers to come, a lapse with no way back', () {
    test('renewed papers emailed later: the payment is the news', () {
      final r = _read(
        _uae,
        'Payment received',
        'Dear Customer,\n\nThank you for renewing with us. We confirm the '
            'payment for your motor policy.\n\nPolicy number  : '
            'MOT-2026-551277\nAmount received: AED 1,955.00\nDate           : '
            '16 December 2026\n\nYour renewed policy schedule and insurance '
            'certificate will be sent separately once ready.\n\nSample '
            'Insurance PSC',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 195500);
    });

    test('a premium not paid in the grace period: the policy lapsed', () {
      final r = _read(
        _lifeIn,
        'Policy lapsed',
        'Dear Customer,\n\nThe premium of your term plan 66120345 due on '
            '01-Nov-2026 was not paid within the grace period. The policy '
            'has lapsed and the life cover has stopped.\n\nSample Life '
            'Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
    });

    test('guard: still in the grace period stays a premium due', () {
      final r = _read(
        _lifeIn,
        'Grace period reminder',
        'Dear Customer,\n\nThe premium of Rs. 9,100.00 for policy 66120345 '
            'fell due on 01-Nov-2026. Your policy is in its grace period, '
            'which ends on 01/12/2026. If not paid by then the policy will '
            'lapse.\n\nSample Life Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });

    test('guard: a lapsed policy that can be revived stays due', () {
      final r = _read(
        _lifeIn,
        'Revive your policy',
        'Dear Customer,\n\nYour policy 66120345 has lapsed as the premium was '
            'not paid within the grace period. You can revive it by paying '
            'Rs. 9,100.00 with interest before 30/04/2027.\n\nSample Life '
            'Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });
  });

  group('the premium', () {
    test('figures under "(Amounts in Rs.)" take rupees', () {
      final r = _read(
        _lifeIn,
        'Renewal premium receipt',
        'Renewal Premium Receipt\n\nReceipt No.     : 99001122\nDate of '
            'receipt : 03/12/2026\nPolicy No.      : 551200987\n(Amounts in '
            'Rs.)\nInstalment Premium: 18,400.00\nGST             : 414.00\n'
            'Total Amount    : 18,814.00\n\nComputer generated receipt.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 1881400);
      expect(r?.currency, 'INR');
    });

    test('a member table under a currency heading takes the total', () {
      final r = _read(
        _uae,
        'Your health renewal terms',
        'Dear Customer,\n\nYour health policy HL/2027/551288 expires on '
            '20/01/2027. Your renewal premium is below.\n\nMember      '
            'Category     Premium (AED)\nPrincipal   Employee     3,100.00\n'
            'Spouse      Dependent    2,450.00\n----------------------------'
            '\nSub total                5,550.00\nVAT 5%                   '
            '277.50\nTotal renewal premium    5,827.50\n\nSample Insurance PSC',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 582750);
      expect(r?.currency, 'AED');
    });

    test('"premium + tax = total" takes the total', () {
      final r = _read(
        _generalIn,
        'Your bike insurance expires soon',
        'Hi,\n\nYour bike insurance expires on 02 January 2027.\n\nPolicy No: '
            'BK55120098\nPremium: Rs. 1,500.00 + GST Rs. 270.00 = Rs. '
            '1,770.00\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.premiumMinor, 177000);
    });

    test('"Renew now for Rs.9999" in a text message', () {
      final r = _read(
        _generalIn,
        'Expiring soon',
        'Dear Customer, your health policy 77120055 expires on 30-Dec-26. '
            'Renew today for Rs.9120 and stay covered -Sample General',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 912000);
    });

    test('"Renew now at ... (inclusive of taxes)"', () {
      final r = _read(
        _generalIn,
        'Your car insurance renewal',
        'Dear Customer,\n\nYour car insurance policy 5501MT00451277 expires '
            'on 9th Jan.\n\nRenew now at Rs. 10,450.40 (inclusive of taxes) '
            'and keep your NCB.\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.premiumMinor, 1045040);
    });

    test('an overseas card charge is a conversion, not the premium', () {
      final r = _read(
        _lifeIn,
        'Premium paid',
        'Dear Customer,\n\nThank you for paying the premium for your savings '
            'plan from abroad.\n\nPolicy number  : 77120988\nPremium        : '
            'Rs. 50,000.00\nAmount charged : AED 2,180.10 on your card (as '
            'converted by your card issuer)\nDate           : 11 December '
            '2026\n\nSample Life Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 5000000);
      expect(r?.currency, 'INR');
    });

    test('guard: a sum that does not add up is not called a total', () {
      final r = _read(
        _generalIn,
        'Your bike insurance expires soon',
        'Hi,\n\nYour bike insurance expires on 02 January 2027.\n\nPolicy No: '
            'BK55120098\nPremium: Rs. 1,500.00 + GST Rs. 270.00 = Rs. '
            '9,999.00 savings this year\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.premiumMinor, isNot(999900));
    });
  });

  group('policy kind, number and insurer', () {
    test('the kind in brackets after the product name', () {
      final r = _read(
        _lifeIn,
        'Premium received',
        'Dear Customer,\n\nWe have received Rs. 30,000.00 on 05/12/2026 for '
            'your Sample Secure Future (savings plan), policy 88120456.\n\n'
            'Sample Life Insurance Co. Ltd',
      );
      expect(r?.policyKind, PolicyKind.lifeSavings);
    });

    test('a number with a short last group, then "is issued"', () {
      final r = _read(
        _generalIn,
        'Your Policy No. 5501 2299 3388 4410 000 is issued',
        'Dear Customer,\n\nYour car insurance policy has been issued.\n\n'
            'Period of Insurance : 10/12/2026 to 09/12/2027\nTotal Premium : '
            'Rs. 12,400.00\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.policyRefLast4, '0000');
    });

    test('a bilingual policy number label', () {
      final r = _read(
        _uae,
        'Renewal reminder / تذكير بالتجديد',
        'Dear Customer,\n\nPolicy No. / رقم الوثيقة: SMP-MT-5512098\nExpiry '
            'date / تاريخ الانتهاء: 28/12/2026\nRenewal premium: AED 1,200.00'
            '\n\nSample Insurance PSC',
      );
      expect(r?.policyRefLast4, '2098');
      expect(r?.renewsOn, const CalDate(2026, 12, 28));
    });

    test('Zurich Kotak is its own insurer, not Zurich', () {
      final r = _read(
        'Zurich Kotak General Insurance <care@zurichkotak.com>',
        'Renewal due',
        'Dear Customer,\n\nYour car insurance policy 8801MT00551277 with '
            'Zurich Kotak General Insurance expires on 14th Jan.\n\n'
            'Zurich Kotak General Insurance Company (India) Limited',
      );
      expect(r?.insurer, 'Zurich Kotak');
    });

    // #715 decided that Zurich International Life is its own insurer: its
    // own name as the sender, on Zurich's shared domain, names it.
    test('guard: Zurich International Life is named in full', () {
      final r = _read(
        'Zurich International Life <service@zurich.ae>',
        'Premium received',
        'Dear Customer,\n\nWe have received your premium of USD 500.00 on '
            '01/12/2026 for policy ZI-5512098.\n\nZurich International Life '
            'Limited',
      );
      expect(r?.insurer, 'Zurich International Life');
    });
  });

  group('warranties and device protection are not insurance', () {
    test('an extended warranty registration from a shop', () {
      final r = _read(
        'Sample Electronics <care@sampleelectronics.ae>',
        'Extended warranty registered',
        'Dear Customer,\n\nYour extended warranty (3 years) for the Sample '
            'refrigerator is registered.\n\nCertificate no.: EW55120098\n'
            'Amount paid: AED 299.00\nValid till: 10/12/2029\n\nSample '
            'Electronics',
      );
      expect(r, isNull);
    });

    test('a device protection membership', () {
      final r = _read(
        'Sample Care <hello@samplecare.in>',
        'Welcome to Sample Care',
        'Your phone protection plan is now active.\n\nDevice: Sample phone '
            '12\nPlan: accidental and liquid damage, 12 months\nAmount: Rs. '
            '2,499.00\nMembership ID: SC55120098\n\nSample Care Pvt. Ltd.',
      );
      expect(r, isNull);
    });

    test('an appliance care plan renewal', () {
      final r = _read(
        'Sample Care <hello@samplecare.in>',
        'Renew your appliance protection plan',
        'Your appliance protection plan SC55120099 expires on 05/01/2027. '
            'Renew for Rs. 1,299.00 to keep free repairs.\n\nSample Care',
      );
      expect(r, isNull);
    });

    test('guard: a motor policy listing an extended warranty add-on', () {
      final r = _read(
        _generalIn,
        'Your car insurance renewal',
        'Dear Customer,\n\nYour car insurance policy 5501MT00451299 expires '
            'on 15/01/2027.\n\nRenewal premium: Rs. 14,200.00\n\nAdd-ons you '
            'can choose: zero depreciation, engine protect, extended '
            'warranty cover.\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 1420000);
    });

    test('guard: mobile insurance an insurer calls insurance is read', () {
      final r = _read(
        _generalIn,
        'Your mobile protection insurance policy',
        'Dear Customer,\n\nYour mobile protection insurance policy '
            'MP55120098 is issued.\n\nPeriod: 12/12/2026 to 11/12/2027\n'
            'Premium: Rs. 1,099.00\n\nSample General Insurance Co. Ltd',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });
  });
}
