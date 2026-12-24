// Miss classes found by the tenth fresh held-out batch (#696) and by
// re-rendering batches 3 to 10 with new seeds, written here in new wording
// so the rules are general capabilities, not patches tuned to the corpus:
// an auto renewal scheduled with a card charge; a one-line premium due
// text message; a bank BillPay or payment gateway receipt naming the
// insurer as biller or merchant; a private insurer's maturity payout; an
// auto debit receipt whose renewed papers come later; a lapse after an
// N-day grace period; a UAE motor claim's LPO amount; a travel renewal
// priced in rupees with a dollar cover limit; Zurich International Life;
// "policy ending 0141"; a quote's own validity date; and, from the
// re-rendered batches, a plan named "Restore", a revival period that is
// over, long and masked debit notices, claim letters asking for papers,
// a reference printed beside an amount, paise in words, a wrapped
// "(incl. tax)" label, two-column tables, "16-Jan" and a policy number's
// short last group before a dash. Each group also holds overreach guards.
// Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/insurance_mail.dart';
import 'package:pulse/core/engine/mail_wealth.dart';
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

const _healthIn = 'Sample Health Insurance <care@samplehealth.co.in>';
const _lifeIn = 'Sample Life Insurance <service@samplelife.co.in>';
const _generalIn = 'Sample General Insurance <renewals@samplegeneral.co.in>';
const _uae = 'Sample Insurance <motor@sampleinsure.ae>';
const _gateway = 'PaySample Gateway <receipts@paysample-mail.in>';
const _hdfc = 'HDFC Bank Alerts <alerts@hdfcbank.net>';

void main() {
  group('an auto renewal scheduled with a card charge is a renewal due', () {
    test('set to auto-renew, the charge on an earlier day', () {
      final r = _read(
        _healthIn,
        'Your policy will renew automatically',
        'Hi Asha,\n\nYour family health policy 55120098714402 is set to '
            'auto-renew on 14 Jan 2027.\n\nWe will charge Rs. 18,240.50 to '
            'your card ending 7731 on 11 Jan 2027.\n\nTo make changes, use '
            'the app before 11 Jan 2027.\n\nSample Health Insurance',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 1, 14));
      expect(r?.premiumMinor, 1824050);
      expect(r?.currency, 'INR');
      expect(r?.policyRefLast4, '4402');
      expect(r?.policyKind, PolicyKind.health);
    });

    test('auto-renewal scheduled, the charge only', () {
      final r = _read(
        _uae,
        'Auto-renewal scheduled',
        'Dear Customer,\n\nAuto-renewal is scheduled for your motor policy '
            'MOT/26/440912. We will debit AED 2,145.00 from your registered '
            'card on 03/01/2027.\n\nSample Insurance',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 214500);
      expect(r?.currency, 'AED');
      expect(r?.renewsOn, const CalDate(2027, 1, 3));
      expect(r?.policyRefLast4, '0912');
    });

    test('a debit from an e-mandate with a masked mandate number', () {
      final r = _read(
        _generalIn,
        'Advance notice of premium debit',
        'Dear Member,\n\nWe will collect ₹12,480.00 from your e-mandate '
            '(UMRN ...4410) on 09-Feb-2027 towards the premium of your home '
            'policy 3300/77120/11/902.\n\nSample General Insurance',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 1248000);
      expect(r?.renewsOn, const CalDate(2027, 2, 9));
    });

    test('guard: a streaming plan set to auto-renew is no insurance', () {
      final r = _read(
        'StreamBox <billing@streambox.example>',
        'Your plan is set to auto-renew',
        'Your StreamBox Premium plan is set to auto-renew on 14 Jan 2027. '
            'We will charge Rs. 649.00 to your card ending 7731.',
      );
      expect(r, isNull);
    });

    test('guard: auto-renewal turned off is no renewal due', () {
      final r = _read(
        _healthIn,
        'Auto-renewal turned off',
        'Dear Asha,\n\nAs requested, auto-renewal for policy 55120098714402 '
            'has been switched off. You can renew manually from the app.\n\n'
            'Sample Health Insurance',
      );
      expect(r?.premiumMinor, isNull);
      expect(r?.renewsOn, isNull);
    });
  });

  group('a one-line premium due text message', () {
    test('premium, policy number, then due day', () {
      final r = _read(
        'LIC of India <alerts@licindia.in>',
        'Premium reminder',
        'Dear Ravi, Premium Rs.8,412.00 for Pol No 512004871 due on '
            '12-01-27. Pay via UPI or net banking. Ignore if paid. -LIC',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.insurer, 'LIC');
      expect(r?.premiumMinor, 841200);
      expect(r?.currency, 'INR');
      expect(r?.renewsOn, const CalDate(2027, 1, 12));
      expect(r?.policyRefLast4, '4871');
    });

    test('INR and "due by"', () {
      final r = _read(
        _lifeIn,
        'Premium due',
        'Premium INR 3,150 for policy 70014423 due by 05/01/2027. Pay '
            'online to keep your cover. Sample Life',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 315000);
      expect(r?.renewsOn, const CalDate(2027, 1, 5));
    });

    test('guard: a premium received one-liner is a payment', () {
      final r = _read(
        'LIC of India <alerts@licindia.in>',
        'Premium received',
        'Dear Ravi, Premium Rs.8,412.00 for Pol No 512004871 received on '
            '12-12-26. Next due 12-01-27. -LIC',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
    });

    test('guard: "due to" is no due date', () {
      final r = _read(
        _lifeIn,
        'Premium adjusted',
        'Premium Rs. 2,100 for policy 70014423 changed due to a rider '
            'removal. No action needed.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.renewalDue));
    });
  });

  group('an insurer named as biller or merchant on a payment receipt', () {
    test('a gateway receipt with "Policy/Proposal No"', () {
      final r = _read(
        _gateway,
        'Payment successful - Sample Health Insurance',
        'Payment Successful\n\nMerchant: Star Health and Allied Insurance '
            'Co. Ltd.\nAmount: ₹14,900\nPolicy/Proposal No: 77100422918\n'
            'Transaction ID: PS44120017\nDate: 02-Dec-2026 11:10',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'Star Health');
      expect(r?.premiumMinor, 1490000);
      expect(r?.paidOn, const CalDate(2026, 12, 2));
      expect(r?.policyRefLast4, '2918');
    });

    test('a bank BillPay receipt with "Consumer No. (Policy No.)"', () {
      final r = _read(
        _hdfc,
        'BillPay successful',
        'Dear Customer,\n\nYour BillPay transaction is successful.\n\n'
            'Biller: HDFC Life Insurance\nConsumer No. (Policy No.): '
            '23119876\nAmount: INR 12,006.40\nDate: 07/12/2026\nReference '
            'No: HB7712093344\n\nHDFC Bank',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'HDFC Life');
      expect(r?.premiumMinor, 1200640);
      expect(r?.policyRefLast4, '9876');
    });

    test('a payee line naming an insurer the reader does not know', () {
      final r = _read(
        _gateway,
        'Payment receipt',
        'Payment successful\nPaid to: Crescent Shield Insurance Company '
            'Limited\nPolicy No: CSI-2026-55102\nAmount paid: Rs. 4,410.00\n'
            'Date: 03/12/2026',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'Crescent Shield Insurance');
      expect(r?.premiumMinor, 441000);
    });

    test('guard: a bank BillPay to a power company is no insurance', () {
      final r = _read(
        _hdfc,
        'BillPay successful',
        'Your BillPay transaction is successful.\nBiller: Sample Power '
            'Distribution Ltd\nConsumer No.: 110044552211\nAmount: INR '
            '3,210.00\nDate: 07/12/2026',
      );
      expect(r, isNull);
    });

    test('guard: a bank BillPay to an insurer without a policy number', () {
      final r = _read(
        _hdfc,
        'Biller added',
        'You have added ICICI Prudential Life Insurance as a biller. You '
            'can now pay premiums from NetBanking.',
      );
      expect(r, isNull);
    });

    test('guard: a shop paid through a gateway is no insurer', () {
      final r = _read(
        _gateway,
        'Payment successful',
        'Payment Successful\nMerchant: Sample Electronics Pvt Ltd\nAmount: '
            '₹22,999\nOrder No: 88120044\nSee our return policy for details.',
      );
      expect(r, isNull);
    });
  });

  group('a private insurer pays a maturity benefit: the policy ended', () {
    test('matured on a day, the benefit credited', () {
      final r = _read(
        _lifeIn,
        'Your policy has matured',
        'Dear Kiran,\n\nYour policy 640219917 under Sample Assured Income '
            'Plan matured on 1 Dec 2026. The maturity benefit of ₹4,12,550.00 '
            'has been credited to your bank account.\n\nSample Life Insurance',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, isNull);
      expect(r?.policyRefLast4, '9917');
    });

    test('the maturity amount under the policy was paid', () {
      final r = _read(
        _lifeIn,
        'Maturity payout',
        'Dear Customer,\nThe maturity amount under policy 640219917 was '
            'paid to your account ending 2201 on 3 Dec 2026.\nSample Life',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, isNull);
    });

    test('no "Mark as cancelled?" offer for a matured policy', () {
      final r = _read(
        _lifeIn,
        'Your policy has matured',
        'Your policy 640219917 matured on 1 Dec 2026. The maturity benefit '
            'has been credited to your account. Sample Life Insurance',
      )!;
      const policy = InsurancePolicy(
        id: 'p1',
        insurer: 'Sample Life Insurance',
        kind: PolicyKind.lifeSavings,
        policyNumber: '640219917',
      );
      final a = planInsuranceMail(r, [
        policy,
      ], received: const CalDate(2026, 12, 20));
      expect(a, isNot(isA<PolicyEndOffer>()));
    });

    test('guard: a maturity still to come ends nothing', () {
      final r = _read(
        _lifeIn,
        'Maturity intimation',
        'Your policy 640219917 will mature on 1 Mar 2027. The maturity '
            'benefit of ₹4,12,550.00 will be credited after you submit the '
            'discharge form.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });

    test('guard: a deposit that matured is no policy', () {
      final r = _read(
        'Sample Bank <alerts@samplebank.example>',
        'Your deposit has matured',
        'Your fixed deposit 4410229 matured on 1 Dec 2026. The maturity '
            'amount of Rs 1,10,250.00 has been credited to your account.',
      );
      expect(r, isNull);
    });

    test('guard: a survival benefit paid keeps the policy going', () {
      final r = _read(
        _lifeIn,
        'Survival benefit credited',
        'The survival benefit of ₹25,000 under policy 640219917 has been '
            'credited to your account. Your policy continues.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });
  });

  group('an auto debit receipt whose renewed papers come later', () {
    test('"will reach you" is a payment', () {
      final r = _read(
        _healthIn,
        'Auto-debit successful',
        'Dear Neel,\nThe auto-debit for your health policy 88120044715 was '
            'successful.\nAmount debited: ₹19,310\nDate: 9 Dec 2026\nThe '
            'renewed policy document will reach you in 5 working days.\n'
            'Sample Health Insurance',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 1931000);
      expect(r?.paidOn, const CalDate(2026, 12, 9));
    });

    test('"should arrive in your inbox" is a payment', () {
      final r = _read(
        _healthIn,
        'Payment received',
        'We have received your renewal premium of Rs. 7,420 for policy '
            '88120044715. Your new policy schedule should arrive in your '
            'inbox shortly.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
    });

    test('guard: the renewed policy attached is the renewal', () {
      final r = _read(
        _healthIn,
        'Policy renewed',
        'Your policy 88120044715 has been renewed. The renewed policy '
            'document is attached. Premium paid: Rs. 19,310.',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });
  });

  group('a lapse after an N-day grace period ends the policy', () {
    test('"within the 30 day grace period ... has lapsed"', () {
      final r = _read(
        _healthIn,
        'Policy lapsed',
        'Your health policy 3088120044 expired on 12-Oct-2026. As the '
            'renewal premium was not received within the 30 day grace '
            'period, the policy has lapsed.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
      expect(r?.renewsOn, isNull);
    });

    test('"after the 15-day grace period"', () {
      final r = _read(
        _generalIn,
        'Cover ended',
        'Policy 4410098771 was not renewed after the 15-day grace period '
            'and has lapsed. A new policy will need fresh inspection.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
    });

    test('"Policy terminated: revival period over"', () {
      final r = _read(
        _lifeIn,
        'Policy terminated: revival period over',
        'Policy ****4471 ended on 02/12/2026 (lapsed). Sample Life',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
    });

    test('guard: pay within the 30 day grace period to keep cover', () {
      final r = _read(
        _healthIn,
        'Renewal overdue',
        'Your policy 3088120044 expired on 12-Dec-2026. Pay Rs. 9,900 '
            'within the 30 day grace period to keep your cover.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });
  });

  group('a UAE motor claim approved with an LPO', () {
    test('the LPO amount, never the excess', () {
      final r = _read(
        _uae,
        'Claim approved - MC-5510092',
        'Your motor claim MC-5510092 under policy P/02/SI/2026/71104 has '
            'been approved.\nRepair: agency\nLPO amount: AED 8,912.00\n'
            'Excess payable by you: AED 350.00\nSample Insurance',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.approved);
      expect(r?.claimAmountMinor, 891200);
      expect(r?.currency, 'AED');
    });

    test('"Local purchase order value"', () {
      final r = _read(
        _uae,
        'Repair approved',
        'Claim MC-5510093 for policy P/02/SI/2026/71105 has been approved.\n'
            'Local purchase order value: AED 3,104.50\nGarage: Sample Motors',
      );
      expect(r?.claimAmountMinor, 310450);
    });
  });

  group('a travel renewal in rupees with a dollar cover limit', () {
    test('the premium in rupees, not the limit in dollars', () {
      final r = _read(
        _generalIn,
        'Renew your travel cover',
        'Your multi-trip travel policy 4120098831 ends on 28/12/2026. Renew '
            'for another year at INR 6,540.00, the same cover of USD 100,000 '
            'per trip.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 654000);
      expect(r?.currency, 'INR');
    });

    test('no premium printed: no currency from a dollar limit', () {
      final r = _read(
        _generalIn,
        'Travel policy ending',
        'Your travel policy 4120098831 ends on 28/12/2026. Your cover of '
            'USD 100,000 per trip renews at the same terms. GST of Rs. 1,020 '
            'applies.',
      );
      expect(r?.currency, isNot('USD'));
    });

    test('guard: a premium in dollars stays in dollars', () {
      final r = _read(
        'Sample International Life <service@sampleintl.ae>',
        'Premium notice',
        'Policy number: 55120914\nPremium due date: 10 January 2027\nPremium '
            'due: US\$ 1,240.00\nSum assured: USD 500,000',
      );
      expect(r?.premiumMinor, 124000);
      expect(r?.currency, 'USD');
    });
  });

  group('Zurich International Life is not Zurich', () {
    test('by name in the mail', () {
      final r = _read(
        'Policy Service <service@sampleadviser.ae>',
        'Premium notice',
        'Insurer: Zurich International Life Limited\nPolicy number: '
            '81009912\nPremium due date: 2 January 2027\nPremium due: AED '
            '1,410.00',
      );
      expect(r?.insurer, 'Zurich International Life');
    });

    test('by its sender', () {
      final r = _read(
        'Zurich International <policyservice@zurich-intl.ae>',
        'Surrender processed',
        'We have processed your request to surrender policy 85512210. The '
            'policy has now ended.',
      );
      expect(r?.insurer, 'Zurich International Life');
      expect(r?.endReason, PolicyEndReason.surrendered);
    });

    test('guard: Zurich general insurance stays Zurich', () {
      final r = _read(
        'Zurich Insurance <motor@zurich.ae>',
        'Renewal notice',
        'Your motor policy MZ-2026-55102 expires on 9 January 2027. Renewal '
            'premium AED 2,310.00.',
      );
      expect(r?.insurer, 'Zurich');
    });
  });

  group('"policy ending 0141" gives the last four', () {
    test('a motor text message', () {
      final r = _read(
        _uae,
        'Motor renewal',
        'Sample Insurance: Your motor policy ending 7720 expires on '
            '15/01/2027. Renewal premium AED 1,210.00 incl. VAT.',
      );
      expect(r?.policyRefLast4, '7720');
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });

    test('"policy number ending with 0093"', () {
      final r = _read(
        _healthIn,
        'Renewal due',
        'Your health policy number ending with 0093 is due for renewal on '
            '04/01/2027. Premium Rs. 11,200.',
      );
      expect(r?.policyRefLast4, '0093');
    });

    test('guard: a card ending is never the policy', () {
      final r = _read(
        _healthIn,
        'Renewal due',
        'Your health policy is due for renewal on 04/01/2027. We will charge '
            'Rs. 11,200 to your card ending 3381.',
      );
      expect(r?.policyRefLast4, isNot('3381'));
    });
  });

  group("a quote's validity is never a renewal", () {
    test('"before the quote expires on"', () {
      final r = _read(
        _generalIn,
        'Your quote is valid till 15 Jan',
        'Quote reference QT-7712004\nTravel insurance for 2 travellers, 10 '
            'days\nPremium: Rs. 2,310 incl. GST\nComplete your purchase '
            'before the quote expires on 15 Jan 2027.',
      );
      expect(r, isNull);
    });

    test('"offer valid until"', () {
      final r = _read(
        _uae,
        'Get covered',
        'Home insurance from AED 450 a year. Offer valid until 31 Jan 2027.',
      );
      expect(r, isNull);
    });

    test('guard: a renewal quote keeps the policy expiry', () {
      final r = _read(
        _uae,
        'Your renewal quote',
        'Your motor policy P/01/SI/2026/44102 expires on 05/01/2027. Your '
            'renewal quote is valid till 20/01/2027.\nRenewal premium: AED '
            '1,980.00',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 1, 5));
      expect(r?.premiumMinor, 198000);
    });
  });

  group('re-rendered batches: policy end', () {
    test('a plan named "Restore" is no revival offer', () {
      final r = _read(
        _healthIn,
        'Your policy has been cancelled',
        'As requested, your policy has been cancelled.\n\nPolicy Number\t'
            '****8812\nPlan\tFamily Restore Plus\nCancellation date\t'
            '10-12-2026\nRefund amount\tINR 4,120.00',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.cancelled);
    });

    test('guard: "restore your cover" still offers a way back', () {
      final r = _read(
        _lifeIn,
        'Revive your policy',
        'Your policy 77120044 has lapsed. Pay Rs. 6,200 to restore your '
            'cover before 31/03/2027.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });
  });

  group('re-rendered batches: debit notices', () {
    test('a long sentence before "will be debited"', () {
      final r = _read(
        _uae,
        'Upcoming debit',
        'The contribution of Dhs 4,410.75 for your Family Takaful Protect '
            'policy XXXXXX0912 will be debited on 03/01/2027 from your card '
            'on file.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 441075);
      expect(r?.renewsOn, const CalDate(2027, 1, 3));
    });

    test('"is scheduled on" after a masked mandate number', () {
      final r = _read(
        _healthIn,
        'Premium collection',
        'Auto debit of Rs 2,210.40 for policy XXXXXX7741 from e-mandate '
            '(UMRN ...0091) is scheduled on 14th Jan 2027.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn, const CalDate(2027, 1, 14));
    });

    test('a yearless "16-Jan" due day', () {
      final r = _read(
        _lifeIn,
        'Upcoming premium',
        'Your premium of INR9,120.00 for policy 551200887 is due on 16-Jan. '
            'Keep enough balance for the auto debit.',
      );
      expect(r?.renewsOn, const CalDate(2027, 1, 16));
    });

    test('"next premium due" after a card ending in another sentence', () {
      final r = _read(
        'Sample Provident <service@sampleprovident.ae>',
        'Premium receipt for policy L5510092',
        'We acknowledge receipt of AED 980.50 towards premium for your '
            'policy L5510092, via card ending 4410. Your next premium is due '
            'on 16-Nov-2027.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.renewsOn, const CalDate(2027, 11, 16));
    });
  });

  group('re-rendered batches: claim letters', () {
    test('"please upload" under a claim number', () {
      final r = _read(
        _uae,
        'Action needed on claim',
        'Claim CLM881200: please upload your bank letter to continue. Amount '
            'claimed AED 2,410.00. Sample Insurance',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.infoRequested);
      expect(r?.claimAmountMinor, 241000);
    });

    test('"additional information required for your claim"', () {
      final r = _read(
        _generalIn,
        'Action required on your claim',
        'Additional information required for your claim. Claim CL-77120044, '
            'claim amount ₹48,200.00.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.infoRequested);
    });

    test('"we are reviewing your claim" and a list of papers', () {
      final r = _read(
        _uae,
        'Claim 771200: information needed',
        'We are reviewing your claim 771200 under policy HLT-5510092 for '
            'AED 610.00.\n\nPlease send us:\n- the itemised invoice\n- the '
            'medical report',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.infoRequested);
      expect(r?.claimAmountMinor, 61000);
    });

    test("a TPA approves a cashless final bill for the insurer", () {
      final r = _read(
        'Sample TPA <claims@sampletpa.com>',
        'Approval letter',
        'The cashless final bill request from the hospital has been approved '
            'on behalf of The Oriental Insurance Company Limited.\n\nPolicy '
            'No.        : 44120098771200\nAmount Approved   : Rs. 1,12,400.00',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.insurer, 'Oriental Insurance');
      expect(r?.claimStatus, ClaimStatus.approved);
      expect(r?.claimAmountMinor, 11240000);
    });

    test('guard: "get your claim-free bonus" is no claim', () {
      final r = _read(
        _uae,
        'Renewal notice',
        'Your motor policy MOT/26/55102 expires on 9 January 2027. Renewal '
            'premium AED 2,310.00. Please upload your new Mulkiya to keep '
            'your claim free discount.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });
  });

  group('re-rendered batches: figures', () {
    test('a reference in the subject is not the premium', () {
      final r = _read(
        _lifeIn,
        'Premium Paid Acknowledgement - 44120998',
        'We have received your renewal premium.\n\nPolicy No. - 44120998\n'
            'Amount Paid - Rs. 9,204.15\nPayment Date - 12-Dec-2026',
      );
      expect(r?.premiumMinor, 920415);
    });

    test('paise after the last "and" in words', () {
      final r = _read(
        _lifeIn,
        'Premium receipt',
        'Received with thanks from A. Sample the sum of Rupees Twelve '
            'Thousand Three Hundred Seven and Forty Five Paise Only towards '
            'premium for policy 44120998.',
      );
      expect(r?.premiumMinor, 1230745);
    });

    test('a wrapped "(incl. tax)" label keeps its first half', () {
      final r = _read(
        _uae,
        'Your motor insurance policy',
        'Your motor insurance policy is ready.\n\nPolicy No          '
            'MOT-2026-441029\nBasic premium      Dhs 1,800.00\nVAT 5%             '
            'Dhs 90.00\nGross  Premium\n(incl. tax)        Dhs 1,890.00',
      );
      expect(r?.premiumMinor, 189000);
    });

    test('two-column table rows after a "Plan" row', () {
      final r = _read(
        _uae,
        'Renewal Notice',
        '<p>Your cover is coming up for renewal.</p><table>'
            '<tr><td>Cover ends on</td><td>18th Jan 2027</td></tr>'
            '<tr><td>Policy number</td><td>*****4412</td></tr>'
            '<tr><td>Plan</td><td>Medical Insurance</td></tr>'
            '<tr><td>VAT 5%</td><td>AED 410.00</td></tr>'
            '<tr><td>Total payable (incl. VAT)</td><td>AED 8,610.00</td></tr>'
            '</table>',
      );
      expect(r?.premiumMinor, 861000);
    });

    test("a policy number's short last group before a dash", () {
      final r = _read(
        _generalIn,
        'Policy No. 3301 4410 5521 6612 000 - Renewal Notice',
        'Your car policy is due for renewal on 30-Dec-2026.\nRenewal '
            'Premium: Rs 12,400.00',
      );
      expect(r?.policyRefLast4, '2000');
    });
  });

  group('re-rendered batches: policy kind', () {
    test('a health schedule with a cumulative bonus is health', () {
      final r = _read(
        _generalIn,
        'Your policy document - HP55102',
        'POLICY SCHEDULE\nPolicy Number : HP5510299\nProduct : Silver Years '
            'Policy\nPeriod of Insurance : From 10/12/2026 To 09/12/2027\n'
            'Sum Insured : Rs.5,00,000\nCumulative Bonus : Nil\nTotal Premium '
            ': Rs.21,400\nPre-existing diseases are covered after 24 months.',
      );
      expect(r?.policyKind, PolicyKind.health);
    });

    test('a bulleted product label is read', () {
      final r = _read(
        _uae,
        'Your policy is expiring',
        '* Policy Number: HM-2026-55102\n* Product: Home Insurance\n* Policy '
            'Expiry Date: 08-JAN-2027\n* Gross Premium: AED 720.00\nRenew on '
            'time and keep your bonus.',
      );
      expect(r?.policyKind, PolicyKind.home);
    });

    test('a plan in brackets before "(policy 123)"', () {
      final r = _read(
        'LIC of India <autodebit@licindia.in>',
        'Premium collected',
        'Your monthly premium of INR 1,840.00 for Smart Term Shield (policy '
            '551200443) has been collected on 05-Dec-2026.',
      );
      expect(r?.policyKind, PolicyKind.lifeTerm);
    });

    test('guard: an endowment with a bonus stays savings', () {
      final r = _read(
        'LIC of India <service@licindia.in>',
        'Bonus declared',
        'A bonus of Rs 4,800 has been declared on your endowment policy '
            '551200443. Premium due on 05/01/2027: Rs 6,100.',
      );
      expect(r?.policyKind, PolicyKind.lifeSavings);
    });
  });
}
