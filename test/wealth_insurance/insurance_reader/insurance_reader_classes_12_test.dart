// Miss classes found by the twelfth fresh held-out batch (#740), written
// here in new wording so the rules are general capabilities, not patches
// tuned to the corpus: policy numbers that end in short spaced digit
// groups; a policy number over a certificate number; "Period from" and
// "Cover start" labels; any completed debit, UPI AutoPay run or gateway
// receipt whose payee or note names a known insurer (and its note's policy
// number); an available balance and a reference's digits are never the
// premium; a UAE tax invoice's "Amount paid ... by"; an employer's group
// health enrolment; a short "policy issued" text message; a plan number;
// a bare dollar sign; a comparison table's heading is no insurer; a claim
// refused over a driving licence is motor; offshore savings plans; a
// maturity claim paid ends the policy; a TPA's "Amount Requested" and its
// status field; "policy bearing number"; a selling point bullet is no
// issued policy; cashback and reward claims are never insurance. Each
// group also holds overreach guards. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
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

String? _iso(dynamic d) => d == null
    ? null
    : '${d.year}-${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';

const _generalIn = 'Sample General Insurance <service@samplegeneral.co.in>';
const _uae = 'Sample Insurance <care@sampleinsure.ae>';
const _intl = 'Sample International Life <service@sampleintl.ae>';

void main() {
  group('policy numbers with short spaced digit groups', () {
    test('eight digits then two short groups in a schedule', () {
      final r = _read(
        _generalIn,
        'Policy issued',
        'Thank you for buying your home insurance.\n\nPolicy Number: '
            '40917733 52 00\nPeriod of Insurance: 01/01/2027 to 31/12/2027\n'
            'Total Premium: Rs. 5,210.00',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyRefLast4, '5200');
    });

    test('ten digits then "00 000" in the subject of a receipt', () {
      final r = _read(
        _generalIn,
        'Payment received - Policy 7311204466 00 000',
        'Thank you for your payment.\nReceipt Date 02 Dec 2026\n'
            'Total Premium Rs. 9,120.00',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.policyRefLast4, '0000');
    });

    test('four groups of four and "000" before a word in a claim letter', () {
      final r = _read(
        _generalIn,
        'Documents needed for your claim',
        'We refer to your claim CLM55512091 under policy 4410 2203 '
            '9981 1146 000 for INR 31,200.00.\nPlease upload the discharge '
            'summary within 15 days.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.policyRefLast4, '6000');
    });

    test('guard: a date after the number is not part of it', () {
      final r = _read(
        _generalIn,
        'Renewal reminder',
        'Your policy 40213377 12 Dec 2026 is due for renewal.\n'
            'Renewal premium: Rs. 4,400.00\nDue date: 12/12/2026',
      );
      expect(r?.policyRefLast4, '3377');
    });

    test('guard: a count of days after the number is not part of it', () {
      final r = _read(
        _generalIn,
        'Grace period reminder',
        'Policy No 88123456 30 days grace period ends soon. Renew before '
            '15/01/2027.\nRenewal premium: Rs. 2,900.00',
      );
      expect(r?.policyRefLast4, '3456');
    });
  });

  group('a policy number wins over a certificate number', () {
    test('certificate first, policy second on a motor certificate', () {
      final r = _read(
        _uae,
        'Your motor certificate',
        'Your motor certificate has been issued.\n\nCertificate No.: '
            'C771200915\nPolicy No.: MV/26/0044127\nPeriod from: 05/01/2027\n'
            'Period to: 04/01/2028\nTotal Premium: AED 1,950.00',
      );
      expect(r?.policyRefLast4, '4127');
      expect(_iso(r?.startOn), '2027-01-05');
    });

    test('guard: a certificate number alone is still read', () {
      final r = _read(
        _uae,
        'Your motor certificate',
        'Your certificate is issued.\nCertificate No.: C771200915\n'
            'Period from: 05/01/2027\nPeriod to: 04/01/2028\n'
            'Total Premium: AED 1,950.00',
      );
      expect(r?.policyRefLast4, '0915');
    });
  });

  group('cover start labels', () {
    test('"Cover start" with an ordinal date', () {
      final r = _read(
        _generalIn,
        'Travel policy issued',
        'Your travel insurance is confirmed.\nPolicy No.: TRV/88/551203\n'
            'Cover start: 3rd February 2027\nCover end: 2 Feb 2028\n'
            'Premium paid: INR 2,300.00',
      );
      expect(_iso(r?.startOn), '2027-02-03');
      expect(_iso(r?.renewsOn), '2028-02-02');
    });

    test('"Risk commencement date"', () {
      final r = _read(
        _uae,
        'Policy schedule',
        'Your policy is now active.\nPolicy No: HM/26/771100\n'
            'Risk commencement date: 10/01/2027\nExpiry date: 09/01/2028\n'
            'Premium: AED 640.00',
      );
      expect(_iso(r?.startOn), '2027-01-10');
    });

    test('guard: "Cover end" is never the start', () {
      final r = _read(
        _uae,
        'Policy schedule',
        'Your policy is now active.\nPolicy No: HM/26/771100\n'
            'Cover end: 09/01/2028\nPremium: AED 640.00',
      );
      expect(_iso(r?.startOn), isNot('2028-01-09'));
    });
  });

  group('payments whose payee or note names a known insurer', () {
    test('a bank ECS text message with the policy number in its note', () {
      final r = _read(
        'VK-AXISBK',
        '',
        'A/c XX4410 debited with INR 6,120.00 on 02-Dec-2026 via NACH '
            '(HDFC LIFE PREMIUM 22041187). Avl Bal INR 51,300.10. Not you? '
            'Call the bank.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'HDFC Life');
      expect(r?.premiumMinor, 612000);
      expect(r?.policyRefLast4, '1187');
      expect(_iso(r?.paidOn), '2026-12-02');
    });

    test('a bank alert by mail naming the insurer in its narration', () {
      final r = _read(
        'Alerts <alerts@hdfcbank.net>',
        'Account debited',
        'Dear Customer, Rs.3,450.00 has been debited from account XX9012 '
            'on 05-12-2026 towards TATA AIA LIFE INS premium via standing '
            'instruction.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'Tata AIA');
      expect(r?.premiumMinor, 345000);
    });

    test('a UPI AutoPay run for a health insurer', () {
      final r = _read(
        'Paytm <noreply@paytm.com>',
        'AutoPay successful',
        'Your UPI AutoPay for Star Health and Allied Insurance executed '
            'successfully. Rs 1,210.00 paid on 01-Dec-2026. UPI Ref: '
            '700012345678.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'Star Health');
      expect(r?.premiumMinor, 121000);
      expect(_iso(r?.paidOn), '2026-12-01');
    });

    test('a payment gateway receipt with the insurer as merchant', () {
      final r = _read(
        'Razorpay <no-reply@razorpay.com>',
        'Payment successful',
        'Your payment of ₹ 18,400.00 to Niva Bupa Health Insurance Company '
            'Limited was successful.\nPaid on: 4 December 2026\nMethod: Card',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'Niva Bupa');
      expect(r?.premiumMinor, 1840000);
    });

    test('an insurer written as one token in a NACH note', () {
      final r = _read(
        'JD-SBIBNK',
        '',
        'Your A/c XX7781 is debited by Rs.2,250.00 on 03/12/2026. Info: '
            'NACH-DR-SBILIFE-77120933. Avl Bal Rs.12,001.50.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'SBI Life');
      expect(r?.premiumMinor, 225000);
    });

    test('a transaction alert table with the insurer in its note', () {
      final r = _read(
        'Alerts <alerts@hdfcbank.net>',
        'Transaction alert',
        'Account: XX7781\nAmount: INR 2,250.00\nType: Debit\nDescription: '
            'NACH/SBILIFE PREM/77120933\nDate: 03/12/2026',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'SBI Life');
      expect(r?.premiumMinor, 225000);
    });

    test('a UPI transaction successful to an insurer', () {
      final r = _read(
        'GPay <noreply@gpay-example.com>',
        'Transaction successful',
        'Transaction of ₹4,410.00 to ICICI Lombard General Insurance was '
            'successful on 02 Dec 2026.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'ICICI Lombard');
    });

    test('guard: a failed transaction alert table stays out', () {
      final r = _read(
        'Alerts <alerts@hdfcbank.net>',
        'Transaction alert',
        'Account: XX7781\nAmount: INR 2,250.00\nType: Debit\nDescription: '
            'NACH/SBILIFE PREM/77120933\nStatus: Failed - insufficient '
            'funds',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });

    test('guard: a bank alert to an insurer that names no premium', () {
      final r = _read(
        'Alerts <alerts@hdfcbank.net>',
        'Account debited',
        'Dear Customer, Rs.3,450.00 has been debited from account XX9012 '
            'on 05-12-2026 towards TATA AIA LIFE INS.',
      );
      expect(r, isNull);
    });

    test('guard: a failed debit to an insurer is no payment', () {
      final r = _read(
        'VK-AXISBK',
        '',
        'NACH debit of INR 6,120.00 towards HDFC LIFE PREMIUM could not be '
            'processed due to insufficient balance in A/c XX4410.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });

    test('guard: a debit still to come is no payment', () {
      final r = _read(
        'VK-AXISBK',
        '',
        'INR 6,120.00 will be debited from A/c XX4410 on 10-Dec-2026 '
            'towards HDFC LIFE via NACH.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });

    test('guard: money credited by an insurer is no premium', () {
      final r = _read(
        'VK-AXISBK',
        '',
        'A/c XX4410 credited with INR 22,000.00 on 02-Dec-2026 by NEFT '
            'from STAR HEALTH CLAIMS. Avl Bal INR 81,300.10.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });

    test('guard: setting up an AutoPay mandate pays nothing', () {
      final r = _read(
        'PhonePe <noreply@phonepe.com>',
        'AutoPay set up',
        'Your UPI AutoPay mandate for Star Health and Allied Insurance has '
            'been registered successfully for up to Rs 2,000.00 per month.',
      );
      expect(r, isNull);
    });

    test('guard: a payroll deduction rule in an enrolment mail', () {
      final r = _read(
        'HR <hr@sampleco.in>',
        'Enrolment window open',
        'The enrolment for group medical insurance with Star Health and '
            'Allied Insurance is open till 10-Jan-2027. Parent cover costs '
            'Rs 8,200 per member per year, deducted from payroll.',
      );
      expect(r, isNull);
    });

    test('guard: a card spend at a shop is not insurance', () {
      final r = _read(
        'VK-AXISBK',
        '',
        'Rs 2,450.00 spent on your card XX1234 at BIG BAZAAR on '
            '02-Dec-2026. Avl limit Rs 80,000.',
      );
      expect(r, isNull);
    });
  });

  group('a balance and a reference are never the premium', () {
    test('the available balance after the premium', () {
      final r = _read(
        'VK-KOTAKB',
        '',
        'Rs.24,500.00 debited from A/c XX1122 on 01/12/26 towards LIC '
            'premium for Policy 512345678 via NACH. Available Bal '
            'Rs.2,10,900.00.',
      );
      expect(r?.premiumMinor, 2450000);
    });

    test('digits after a slash in a policy description', () {
      final r = _read(
        'BillDesk <alerts@billdesk.com>',
        'Payment successful',
        'Your payment of ₹ 7,300.00 to Go Digit General Insurance Limited '
            'was successful.\nDescription: Premium for policy D1234567890 / '
            '44000521',
      );
      expect(r?.premiumMinor, 730000);
    });
  });

  group('UAE tax invoices', () {
    test('"Amount paid ... by card on" under the invoice table', () {
      final r = _read(
        _uae,
        'Tax invoice for policy TRV/2026/0091124',
        'TAX INVOICE\nInvoice Date: 01/12/2026\nPolicy No: TRV/2026/0091124\n'
            'Description: Single Trip Travel - premium\n\n'
            'Description  Amount (AED)  VAT 5% (AED)  Total (AED)\n'
            'Premium      200.00        10.00         210.00\n\n'
            'Amount paid: AED 210.00 by card on 01/12/2026.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 21000);
      expect(_iso(r?.paidOn), '2026-12-01');
      expect(r?.policyRefLast4, '1124');
    });

    test('"Total amount received ... via bank transfer on"', () {
      final r = _read(
        _uae,
        'Tax invoice for policy HM/2026/0091125',
        'TAX INVOICE\nPolicy No: HM/2026/0091125\nDescription: Home '
            'Contents - premium\n\nTotal amount received: US Dollars 300.00 '
            'via bank transfer on 03/12/2026.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 30000);
      expect(r?.currency, 'USD');
    });

    test('guard: a schedule\'s "Premium paid" field stays a schedule', () {
      final r = _read(
        _uae,
        'Policy document',
        'Please find attached your policy schedule.\nPolicy No: '
            'HLT-2027-551122\nCoverage begins on: 01/02/2027\nCoverage ends '
            'on: 31/01/2028\nPremium paid: AED 3,100.00',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });
  });

  group('employer group health enrolment', () {
    test('an Indian HR mail with a spaced group policy number', () {
      final r = _read(
        'HR <people@sampleco.in>',
        'Your medical cover for 2027',
        'Hi,\n\nYou have been enrolled in the group health insurance with '
            'Star Health and Allied Insurance for the 2027 policy year.\n\n'
            'Group policy no.: 1122 3344 5566 7788 000\nPolicy period: '
            '01-01-2027 - 31-12-2027\nSum insured: 5,00,000 INR\nTPA: Sample '
            'TPA',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.insurer, 'Star Health');
      expect(r?.policyRefLast4, '8000');
      expect(_iso(r?.startOn), '2027-01-01');
      expect(r?.sumInsuredMinor, 50000000);
    });

    test('a UAE HR mail with no TPA line', () {
      final r = _read(
        'HR <hr@sampleco.ae>',
        'Medical insurance active',
        'Your group medical insurance has been enrolled with Orient '
            'Insurance for 2027.\nGroup policy no.: GMC/27/551109\nPolicy '
            'period: 01-Jan-2027 - 31 December 2027\nAnnual limit: AED '
            '250,000.00',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyRefLast4, '1109');
      expect(r?.sumInsuredMinor, 25000000);
    });

    test('guard: an open enrolment announcement enrols no one', () {
      final r = _read(
        'HR <hr@sampleco.ae>',
        'Open enrolment',
        'Open enrolment for the group medical insurance with Orient '
            'Insurance starts next week. Please add your dependants on the HR '
            'portal by 15 January.',
      );
      expect(r, isNull);
    });
  });

  group('short "policy issued" text messages', () {
    test('a travel policy text message', () {
      final r = _read(
        'VM-SAMPLE',
        '',
        'Dear Customer, Travel Policy No 5512 0098 7712 4410 000 issued '
            'successfully for premium of INR 1,840.00. Cover from 05/01/2027 '
            'till 04/02/2027. -Sample General Insurance',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.premiumMinor, 184000);
      expect(r?.policyRefLast4, '0000');
      expect(_iso(r?.startOn), '2027-01-05');
    });

    test('a policy number with letters, issued successfully', () {
      final r = _read(
        'VM-SAMPLE',
        '',
        'Policy HLT/2026/7781 issued successfully. Premium INR 12,400. '
            'Cover from 01/01/2027 till 31/12/2027. -Sample General '
            'Insurance',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
    });

    test('guard: a policy that will be issued once paid is not issued', () {
      final r = _read(
        'VM-SAMPLE',
        '',
        'Your policy will be issued once the premium of INR 1,840.00 is '
            'paid. Pay here before 05/01/2027. -Sample General Insurance',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyIssued));
    });
  });

  group('plan numbers and dollar amounts', () {
    test('a family takaful plan number and a contribution in dollars', () {
      final r = _read(
        _intl,
        'Your savings plan is issued',
        'Welcome. Your Family Takaful Savings Plan has been issued.\n'
            'Plan number: FT-77-1200455\nStart date: 01/01/2027\n'
            'Regular contribution (monthly): \$820.00\nNext contribution '
            'due: 1 February 2027',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyRefLast4, '0455');
      expect(r?.premiumMinor, 82000);
      expect(r?.currency, 'USD');
    });

    test('a sum assured written with a bare dollar sign', () {
      final r = _read(
        _intl,
        'Welcome to your term plan',
        'Your term life policy is now active.\nPolicy No: TL88120933\n'
            'Sum assured: \$250,000\nMonthly premium: USD 61.00\nStart date: '
            '01/01/2027',
      );
      expect(r?.sumInsuredMinor, 25000000);
    });

    test('guard: a plan name is no plan number', () {
      final r = _read(
        _intl,
        'Premium received',
        'We have received your premium of USD 500.00 on 01/12/2026.\n'
            'Policy number: SV1234567\nPlan: Gold 5000',
      );
      expect(r?.policyRefLast4, '4567');
    });
  });

  group('a comparison table heading is no insurer', () {
    test('a broker renewal with "Insurer  Product  Premium" columns', () {
      final r = _read(
        'Sample Broker <renewals@policybazaar.com>',
        'Renewal due: health insurance (Star Health)',
        'Your Star Health policy (SH-88-1200-4471) expires on 2027-01-10.\n\n'
            'Renewal premium with Star Health: INR 19,200/-\n\nOther plans:\n\n'
            'Insurer                Product       Premium\n'
            '---------------------  ------------  ------------\n'
            'Care Health Insurance  Care Plus     INR 22,100.00\n',
      );
      expect(r?.insurer, isNot(contains('Product')));
      expect(r?.insurer, 'Star Health');
    });
  });

  group('policy kinds', () {
    test('a claim refused because the driver had no licence is motor', () {
      final r = _read(
        _uae,
        'Claim decision - 77120931',
        'Re: Claim No. CLM-77120931 under Policy No. MV-88-11204\n\nWe have '
            'reviewed your claim for AED 9,300.00. The claim is declined as '
            'the person driving did not have a valid driving licence.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.policyKind, PolicyKind.motor);
    });

    test('an offshore "Wealth Accumulator" plan is life savings', () {
      final r = _read(
        _intl,
        'Premium collection confirmation',
        'Policy number: WA/5512090\nPlan: Wealth Accumulator\nWe confirm '
            'that your regular premium of 900.00 USD was collected on 1 '
            'December 2026.',
      );
      expect(r?.policyKind, PolicyKind.lifeSavings);
    });

    test('guard: a health claim with a doctor\'s licence stays health', () {
      final r = _read(
        _uae,
        'Claim decision - 77120932',
        'Re: Claim No. CLM-77120932 under Policy No. HL-88-11205\n\nYour '
            'reimbursement claim for AED 900.00 for treatment at a clinic is '
            'approved.',
      );
      expect(r?.policyKind, isNot(PolicyKind.motor));
    });
  });

  group('maturity', () {
    test('a maturity claim paid ends the policy', () {
      final r = _read(
        _intl,
        'Maturity claim paid',
        'Your policy SP55120098 has matured on 01.12.2026. The maturity '
            'benefit of \$ 40,100.00 has been credited to your bank account. '
            'The policy terminates on payment of the maturity benefit.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, isNull);
    });

    test('guard: a death claim paid is still a claim', () {
      final r = _read(
        _intl,
        'Claim paid',
        'The death claim CLM-55120 under policy SP55120099 for USD 100,000 '
            'has been paid to the nominee by bank transfer.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
    });
  });

  group('claims administrators', () {
    test('"Amount Requested" with the currency after the figure', () {
      final r = _read(
        'Sample Health TPA <claims@mdindia.com>',
        'Cashless request status',
        'The cashless request has been denied.\n- Claim / AL No. : '
            'AL5512090\n- Insurance Company : Care Health Insurance\n- Policy '
            'No. : CH/88/1200455\n- Amount Requested : 1,25,000 INR\n- '
            'Status : Rejected',
      );
      expect(r?.claimAmountMinor, 12500000);
      expect(r?.currency, 'INR');
      expect(r?.claimStatus, ClaimStatus.rejected);
    });

    test('a status field asking for papers wins over the subject', () {
      final r = _read(
        'Sample Health TPA <claims@mediassist.in>',
        'Cashless authorisation - AL5512091',
        'Your cashless request is on hold.\nClaim / AL No.: AL5512091\n'
            'Insurance Company: Care Health Insurance\nPolicy No.: '
            'CH/88/1200456\nAmount Requested: 80,000 INR\nStatus: Query '
            'raised',
      );
      expect(r?.claimStatus, ClaimStatus.infoRequested);
    });

    test('guard: "Status: Approved" is approved', () {
      final r = _read(
        'Sample Health TPA <claims@mediassist.in>',
        'Cashless authorisation - AL5512092',
        'Claim / AL No.: AL5512092\nInsurance Company: Care Health '
            'Insurance\nPolicy No.: CH/88/1200457\nApproved amount: 60,000 '
            'INR\nStatus: Approved',
      );
      expect(r?.claimStatus, ClaimStatus.approved);
    });
  });

  group('prose', () {
    test('"policy bearing number" in a formal renewal letter', () {
      final r = _read(
        _uae,
        'Renewal reminder',
        'We wish to inform you that your policy bearing number HL-EB-551209 '
            'will expire on 20 January 2027. The premium for renewal works out '
            'to AED 4,100.00.',
      );
      expect(r?.policyRefLast4, '1209');
    });

    test('a selling point bullet is no issued policy', () {
      final r = _read(
        _generalIn,
        'Renewal reminder',
        'Your policy (no. 55-12-0099120-00) is due for renewal on 10th '
            'January 2027. Renew it for only 12,300 INR.\nWhy renew?\n* '
            'Quick policy issuance\n* 24x7 support',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 1230000);
    });
  });

  group('selling points', () {
    test('"Get your policy issued instantly" in a renewal reminder', () {
      final r = _read(
        _generalIn,
        'Renew your policy',
        'Your health policy 55-12-0099121-00 expires on 15/01/2027. Renewal '
            'premium: Rs. 9,900.00.\nRenew online:\n- Get your policy issued '
            'instantly\n- No medical tests',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });
  });

  group('cashback and reward claims are never insurance', () {
    test('a cashback claim approved', () {
      final r = _read(
        'Rewards <rewards@cashkaro-example.com>',
        'Claim approved',
        'Your missing cashback claim #5512090 for Rs. 320/- has been '
            'approved.',
      );
      expect(r, isNull);
    });

    test('a reward points claim', () {
      final r = _read(
        'Loyalty <points@sampleair-example.com>',
        'Points claim processed',
        'Your miles claim 7712093 for 2,400 points has been processed.',
      );
      expect(r, isNull);
    });

    test('guard: an insurer\'s claim mail that mentions cashless is read', () {
      final r = _read(
        _generalIn,
        'Claim approved',
        'Your claim CLM5512094 under policy 55120094 for Rs. 32,000 has '
            'been approved.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
    });
  });
}
