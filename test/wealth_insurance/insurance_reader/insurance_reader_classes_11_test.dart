// Miss classes found by the eleventh fresh held-out batch (#715), written
// here in new wording so the rules are general capabilities, not patches
// tuned to the corpus. Top of the list, a serious wrong value: the digits
// of a reference that mixes letters and digits ("DH3907909") are never
// money. Then: an LIC maturity claim text message; a NACH or e-NACH
// advance debit notice for a life plan; a UPI AutoPay text message that
// pays an insurer; a motor takaful certificate; a claim the insurer is
// "unable to accept"; an underwriter's reply in a RE: thread that confirms
// the payment; a Hindi and English "premium received" text message; a
// figure on the line above "Paid to <insurer>"; a currency printed only in
// a box table's "Amount (AED)" header; an "(All amounts in Rs.)" footer;
// "Estimated Loss" as the claim amount; Zurich International Life as its
// own insurer; the insurer of a text message from its own sender header.
// Corporate expense tools are never insurance. Each group also holds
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
const _intl = 'Sample International Life <service@sampleintl.ae>';

void main() {
  group('a reference of letters and digits is never money', () {
    test('a USD reminder whose policy number starts with DH', () {
      final r = _read(
        _intl,
        'Premium reminder',
        'Dear Customer,\n\nPremium reminder\n\nPolicy number: DH4471120\n'
            'Premium due: USD 1,250.00\nDue date: 15/01/2027\n\nSample '
            'International Life',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 125000);
      expect(r?.currency, 'USD');
    });

    test('a policy number starting with RS in a rupee receipt', () {
      final r = _read(
        _lifeIn,
        'Premium receipt',
        'Dear Customer,\n\nWe have received your premium for policy '
            'RS5520981.\nAmount received: Rs. 8,400.00\nDate: 10/12/2026\n\n'
            'Sample Life',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 840000);
      expect(r?.currency, 'INR');
    });

    test('a certificate number that starts with AED', () {
      final r = _read(
        _uae,
        'Takaful certificate',
        'Dear Customer,\n\nYour motor takaful certificate has been issued.\n'
            'Certificate no. AED7781230\nContribution: Dhs 950.00\nPeriod '
            'of cover: 05/12/2026 to 04/12/2027\n\nSample Insurance',
      );
      expect(r?.premiumMinor, 95000);
      expect(r?.currency, 'AED');
    });

    test('a reference alone with no money leaves the premium empty', () {
      final r = _read(
        _intl,
        'Premium reminder',
        'Dear Customer,\n\nYour premium for policy DH3907909 is due on '
            '30/12/2026. Please keep your card details up to date.\n\nSample '
            'International Life',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, isNull);
    });

    test('a reference inside a longer code is not money', () {
      final r = _read(
        _uae,
        'Renewal notice',
        'Dear Customer,\n\nYour home policy P/DH20391 is due for renewal on '
            '10/01/2027.\nRenewal premium: AED 1,140.00\n\nSample Insurance',
      );
      expect(r?.premiumMinor, 114000);
      expect(r?.currency, 'AED');
    });

    test('guard: a currency written against the digits is still money', () {
      final r = _read(
        _uae,
        'Renewal notice',
        'Dear Customer,\n\nYour motor policy MT-55120 is due for renewal on '
            '12/01/2027.\nRenewal premium: AED1,480.00\n\nSample Insurance',
      );
      expect(r?.premiumMinor, 148000);
      expect(r?.currency, 'AED');
    });

    test('a short code printed as a policy number elsewhere', () {
      final r = _read(
        _uae,
        'Renewal notice',
        'Dear Customer,\n\nPolicy number: DH39071\nYour policy DH39071 is '
            'due for renewal on 10/01/2027.\nRenewal premium: USD 640.00\n\n'
            'Sample Insurance',
      );
      expect(r?.premiumMinor, 64000);
      expect(r?.currency, 'USD');
    });

    test('guard: a claim total glued to its currency is money', () {
      final r = _read(
        _uae,
        'Claim registered',
        'Dear Customer,\n\nYour travel claim has been registered.\nClaim '
            'no.: TC-55124\nTotal claim: AED936\nStatus: Registered\n\n'
            'Sample '
            'Insurance',
      );
      expect(r?.claimAmountMinor, 93600);
      expect(r?.currency, 'AED');
    });

    test('guard: Rs. with a stop before a long figure is money', () {
      final r = _read(
        'JM-SMPLIF',
        '',
        'Premium Rs.125000 received for policy 55120981 on 02/12/2026. '
            'Thank you. -Sample Life',
      );
      expect(r?.premiumMinor, 12500000);
      expect(r?.currency, 'INR');
    });

    test('guard: the rupee sign and a short glued figure are money', () {
      final r = _read(
        _lifeIn,
        'Premium received',
        'Dear Customer,\n\nWe have received your premium of ₹2,808 for '
            'policy 55120981 on 02/12/2026.\n\nSample Life',
      );
      expect(r?.premiumMinor, 280800);
      expect(r?.currency, 'INR');
    });
  });

  group('LIC maturity claim text messages', () {
    test('maturity amount credited by NEFT', () {
      final r = _read(
        'VM-LICIND',
        '',
        'LIC: Maturity amount of Rs.2,10,500.00 for Policy 912345670 '
            'credited by NEFT on 03/12/2026 to your bank a/c. -LIC',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.insurer, 'LIC');
      expect(r?.policyRefLast4, '5670');
    });

    test('maturity claim paid through ECS', () {
      final r = _read(
        'AX-LICIND',
        '',
        'Dear Customer, maturity claim for Pol No 812345671 of Rs 3,15,000 '
            'paid through ECS on 01-12-2026 into your account. LIC of India',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.insurer, 'LIC');
    });

    test('guard: an FD maturity amount is not a policy ending', () {
      final r = _read(
        'VM-SBIBNK',
        '',
        'Maturity amount of Rs.2,10,500.00 of your FD 912345670 credited by '
            'NEFT on 03/12/2026 to your a/c. -SBI',
      );
      expect(r, isNull);
    });

    test('guard: a maturity claim that will be paid is not an end yet', () {
      final r = _read(
        'JK-LICIND',
        '',
        'LIC: Maturity claim of Rs.4,62,144.00 for Policy 822467808 will be '
            'paid by NEFT on 07/01/2027 to your bank a/c after you submit the '
            'discharge form.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });
  });

  group('NACH advance debit notices for life plans', () {
    test('e-NACH debit on a date, as per the mandate', () {
      final r = _read(
        _lifeIn,
        'Advance intimation of premium debit',
        'Dear Customer,\n\nYour renewal premium of Rs 24,000 for policy '
            '41236677 will be debited through e-NACH on 05/01/2027 as per '
            'the mandate registered with us.\nPlease keep sufficient balance '
            'in your account.\n\nSample Life',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 2400000);
      expect(r?.renewsOn, const CalDate(2027, 1, 5));
    });

    test('ECS collection reminder with a table', () {
      final r = _read(
        _lifeIn,
        'Premium collection reminder - Policy 31245566',
        'Dear Customer,\n\nThe premium for your endowment plan will be '
            'collected through ECS under the mandate on record.\n\nPremium '
            'amount : Rs 12,500\nDebit date     : 10 January 2027\n\nSample '
            'Life',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 1250000);
      expect(r?.renewsOn, const CalDate(2027, 1, 10));
    });

    test('a figure first, then will be debited via NACH', () {
      final r = _read(
        _lifeIn,
        'Premium debit',
        'Dear Customer,\n\nRs 24,000 will be debited via NACH on 05/01/2027 '
            'towards your policy 41236677.\n\nSample Life',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 2400000);
      expect(r?.renewsOn, const CalDate(2027, 1, 5));
    });

    test('guard: a NACH debit that failed is not paid', () {
      final r = _read(
        _lifeIn,
        'Premium debit unsuccessful',
        'Dear Customer,\n\nYour NACH debit of Rs 24,000 for policy 41236677 '
            'could not be processed on 05/12/2026 due to insufficient funds. '
            'Please pay online.\n\nSample Life',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });

    test('guard: a mandate that was registered is not a premium due', () {
      final r = _read(
        _lifeIn,
        'e-NACH registration',
        'Dear Customer,\n\nYour e-NACH mandate for policy 41236677 has been '
            'registered successfully. Future premiums will be debited from '
            'your bank account.\n\nSample Life',
      );
      expect(r?.kind, isNot(InsuranceMailKind.renewalDue));
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });
  });

  group('UPI AutoPay to an insurer', () {
    test('AutoPay executed to a life insurer', () {
      final r = _read(
        'AD-HDFCBK',
        '',
        'UPI AutoPay of Rs.2,500.00 to HDFC LIFE INSURANCE executed on '
            '03-12-2026 for policy 23400981. UPI Ref 412233445566. -HDFC Bank',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'HDFC Life');
      expect(r?.premiumMinor, 250000);
      expect(r?.paidOn, const CalDate(2026, 12, 3));
    });

    test('AutoPay debited to a general insurer', () {
      final r = _read(
        'VM-ICICIB',
        '',
        'Your UPI AutoPay of Rs 1,180.00 to ICICI LOMBARD was debited on '
            '08-12-2026 for policy 3001/55667788. -ICICI Bank',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'ICICI Lombard');
      expect(r?.premiumMinor, 118000);
    });

    test('AutoPay that has been executed', () {
      final r = _read(
        'AD-HDFCBK',
        '',
        'Your UPI AutoPay of Rs.2,500.00 to HDFC LIFE INSURANCE has been '
            'executed on 03-12-2026 for policy 23400981. -HDFC Bank',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'HDFC Life');
      expect(r?.premiumMinor, 250000);
    });

    test('debited first, then via UPI AutoPay to the insurer', () {
      final r = _read(
        'AD-HDFCBK',
        '',
        'Rs.2,500.00 debited from a/c XX1234 on 03-12-2026 via UPI AutoPay '
            'to HDFC LIFE INSURANCE for policy 23400981. -HDFC Bank',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'HDFC Life');
      expect(r?.premiumMinor, 250000);
    });

    test('guard: a bank debit via AutoPay to a non insurer stays out', () {
      final r = _read(
        'AD-HDFCBK',
        '',
        'Rs.649.00 debited from a/c XX1234 on 03-12-2026 via UPI AutoPay to '
            'SAMPLE STREAMING. -HDFC Bank',
      );
      expect(r, isNull);
    });

    test('guard: AutoPay that will have been executed is not paid', () {
      final r = _read(
        'AD-HDFCBK',
        '',
        'Your UPI AutoPay of Rs.2,500.00 to HDFC LIFE INSURANCE will have '
            'been executed by 03-01-2027 for policy 23400981. -HDFC Bank',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });

    test('guard: AutoPay that will be executed is not paid', () {
      final r = _read(
        'JD-SBIUPI',
        '',
        'UPI AutoPay of Rs.11,445.22 to SAMPLE LIFE INSURANCE will be '
            'executed on 05-01-2027 for policy 59037247. -SBI',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });

    test('guard: a failed AutoPay is not paid', () {
      final r = _read(
        'JD-SBIUPI',
        '',
        'UPI AutoPay of Rs.11,445.22 to SAMPLE LIFE INSURANCE failed on '
            '05-12-2026 due to insufficient balance. -SBI',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });

    test('guard: AutoPay to a streaming service is not insurance', () {
      final r = _read(
        'JD-SBIUPI',
        '',
        'UPI AutoPay of Rs.649.00 to SAMPLE STREAMING executed on '
            '05-12-2026. UPI Ref 264704138603. -SBI',
      );
      expect(r, isNull);
    });
  });

  group('motor takaful and insurance certificates', () {
    test('insurance certificate generated', () {
      final r = _read(
        _uae,
        'Your motor insurance certificate',
        'Dear Customer,\n\nYour motor insurance certificate no. MI/22019/26 '
            'has been generated.\nPeriod of cover: 03/12/2026 - 02/12/2027\n'
            'Premium (incl. VAT): AED 1,890.00\n\nSample Insurance',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyKind, PolicyKind.motor);
      expect(r?.premiumMinor, 189000);
      expect(r?.startOn, const CalDate(2026, 12, 3));
    });

    test('cover linked with the RTA', () {
      final r = _read(
        _uae,
        'Motor takaful',
        'Dear Customer,\n\nYour motor takaful policy MTK-55102 has been '
            'linked with the RTA, so you can renew your vehicle '
            'registration.\nPeriod of cover: 10/12/2026 - 09/12/2027\n'
            'Contribution: AED 2,140.00\n\nSample Insurance',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.policyKind, PolicyKind.motor);
    });

    test('guard: a takaful quote is not an issued policy', () {
      final r = _read(
        _uae,
        'Your motor takaful quote',
        'Dear Customer,\n\nThank you for your interest. Your motor takaful '
            'quote is ready.\nQuoted contribution: AED 2,140.00\nBuy now to '
            'get covered.\n\nSample Insurance',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyIssued));
    });
  });

  group('claims the insurer cannot accept', () {
    test('unable to settle the claim', () {
      final r = _read(
        _generalIn,
        'Your health claim',
        'Dear Customer,\n\nClaim no.: CL-55120981\nClaimed amount: Rs. '
            '18,400.00\n\nWe are unable to settle your claim as the '
            'treatment falls under the waiting period of your policy.\n\n'
            'Claims Team',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.rejected);
    });

    test('cannot accept the claim', () {
      final r = _read(
        _uae,
        'Travel claim decision',
        'Dear Customer,\n\nTravel claim - trip cancellation\nClaim no.: '
            'TC-55123\nClaim amount: '
            'AED 2,300.00\n\nWe cannot accept this claim, as the reason for '
            'cancellation is not covered under the policy wording.\n\nClaims '
            'Team',
      );
      expect(r?.claimStatus, ClaimStatus.rejected);
    });

    test('guard: unable to settle until bills arrive is not rejected', () {
      final r = _read(
        _generalIn,
        'Your health claim',
        'Dear Customer,\n\nClaim no.: CL-55120983\nClaimed amount: Rs. '
            '8,000.00\n\nWe are unable to settle your claim until we receive '
            'the original bills and the discharge summary.\n\nClaims Team',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, isNot(ClaimStatus.rejected));
    });

    test('guard: unable to process until documents arrive is pending', () {
      final r = _read(
        _generalIn,
        'Your health claim',
        'Dear Customer,\n\nClaim no.: CL-55120982\n\nWe are unable to '
            'process your claim until we receive the original discharge '
            'summary. Please upload it within 15 days.\n\nClaims Team',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, isNot(ClaimStatus.rejected));
    });
  });

  group('an underwriter confirms a payment in a reply', () {
    test('we confirm receipt of your premium', () {
      final r = _read(
        'Sara Lee <sara.lee@sampleinsure.ae>',
        'RE: Motor renewal',
        'Dear Omar,\n\nWe confirm receipt of your premium of AED 2,100.00 '
            'on 11/12/2026 for your motor policy MT/2026/44120. Your '
            'renewed schedule follows.\n\nRegards,\nSara Lee\nMotor '
            'Underwriting | Sample Insurance\n\n-----Original Message-----\n'
            'From: Omar <omar@example.com>\nSubject: RE: Motor renewal\n\nI '
            'have paid, please confirm.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 210000);
      expect(r?.currency, 'AED');
      expect(r?.paidOn, const CalDate(2026, 12, 11));
    });

    test('we have received your payment in a reply', () {
      final r = _read(
        'Ravi Kumar <ravi.kumar@samplegeneral.co.in>',
        'RE: Health policy renewal',
        'Dear Meena,\n\nThank you, we have received your payment of '
            'Rs. 18,250 on 09/12/2026 towards health policy 2201/55667788. '
            'The renewed policy will be mailed to you.\n\nRegards,\nRavi '
            'Kumar\nSample General Insurance',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 1825000);
    });

    test('guard: an automatic reply in a thread stays out', () {
      final r = _read(
        'Sara Lee <sara.lee@sampleinsure.ae>',
        'Automatic reply: RE: Motor renewal',
        'Thank you for your email. I am out of the office until 05/01/2027 '
            'with limited access to email. For premium payments please '
            'contact motor@sampleinsure.ae.',
      );
      expect(r, isNull);
    });

    test('guard: the customer asking for confirmation is not a receipt', () {
      final r = _read(
        'Omar <omar@example.com>',
        'Motor renewal',
        'Hi,\n\nPlease confirm receipt of my payment of AED 2,100.00 for my '
            'motor policy MT/2026/44120.\n\nThanks,\nOmar',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });
  });

  group('premium received text messages', () {
    test('premium of a figure received for a policy', () {
      final r = _read(
        'VM-LICIND',
        '',
        'Premium of Rs.5,000.00 received for policy 412345678 on 01/12/2026. '
            'Next due 01/03/2027. -LIC',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'LIC');
      expect(r?.premiumMinor, 500000);
      expect(r?.paidOn, const CalDate(2026, 12, 1));
    });

    test('short form: Prem Rs recd', () {
      final r = _read(
        'AD-LICIND',
        '',
        'प्रीमियम प्राप्त। Prem Rs 3,250 recd for Pol 512345679 on '
            '04/12/2026. -LIC',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 325000);
    });

    test('guard: a premium due on a date is not a receipt', () {
      final r = _read(
        'AD-LICIND',
        '',
        'Premium Rs.5,000.00 due for policy 412345678 on 15/01/2027. Pay '
            'online to keep your policy in force. -LIC',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });
  });

  group('the figure above "Paid to <insurer>"', () {
    test('a dirham figure over Paid to', () {
      final r = _read(
        'Sample Pay <receipts@samplepay.ae>',
        'Payment receipt from Sample Insurance',
        'Payment successful\n\nAED 1,200.00\nPaid to Sample Insurance\n\n'
            'Date: 04 Dec 2026\nDescription: Premium for policy HM/55120\n',
      );
      expect(r?.premiumMinor, 120000);
      expect(r?.currency, 'AED');
    });

    test('a rupee figure over Paid towards', () {
      final r = _read(
        'Sample Gateway <no-reply@samplegateway.in>',
        'Payment receipt from Sample General Insurance',
        'Payment successful\n\n₹4,550.00\nPaid towards Sample General '
            'Insurance\n\nDate: 06 Dec 2026\nDescription: Premium for policy '
            'no. 3001/55667788\n',
      );
      expect(r?.premiumMinor, 455000);
      expect(r?.currency, 'INR');
    });
  });

  group('currency only in a header or a footer', () {
    test('a box table with Amount (INR) in its header', () {
      final r = _read(
        _generalIn,
        'Tax invoice for policy 3001/55667788',
        'TAX INVOICE\n\nPolicy No. : 3001/55667788\nDescription: Health '
            'insurance premium\n\n+---------------+--------------+\n'
            '| Item          | Amount (INR) |\n+---------------+--------------+\n'
            '| Premium       |    12,000.00 |\n| GST 18%       |     2,160.00 |\n'
            '| Total         |    14,160.00 |\n+---------------+--------------+\n\n'
            'Payment received with thanks on 02/12/2026.',
      );
      expect(r?.premiumMinor, 1416000);
      expect(r?.currency, 'INR');
    });

    test('an "All figures in INR" footer', () {
      final r = _read(
        _lifeIn,
        'Premium receipt for policy 41236677',
        'Dear Customer,\n\nThank you for your premium payment.\n\nPolicy No '
            ': 41236677\nDate of Payment : 08/12/2026\nPremium : 9,800.00\nGST '
            ': 441.00\nTotal Amount : 10,241.00\n\n(All figures in INR)\n\n'
            'Sample Life',
      );
      expect(r?.premiumMinor, 1024100);
      expect(r?.currency, 'INR');
    });

    test('guard: a footer does not overrule a printed currency', () {
      final r = _read(
        _lifeIn,
        'Premium receipt for policy 41236677',
        'Dear Customer,\n\nThank you for your premium payment.\n\nPolicy No '
            ': 41236677\nDate of Payment : 08/12/2026\nTotal Amount : USD '
            '1,024.00\n\n(All amounts in Rs.)\n\nSample Life',
      );
      expect(r?.currency, 'USD');
      expect(r?.premiumMinor, 102400);
    });
  });

  group('an estimated loss is the claim amount', () {
    test('Estimated loss amount on a motor claim', () {
      final r = _read(
        _uae,
        'Claim registered',
        'Dear Customer,\n\nYour motor claim has been registered.\n\nClaim '
            'No.: MC-55120\nEstimated loss amount: AED 3,400.00\nStatus: '
            'Registered\n\nSample Insurance',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimAmountMinor, 340000);
      expect(r?.currency, 'AED');
    });

    test('Loss estimate on a home claim', () {
      final r = _read(
        _generalIn,
        'Claim intimation acknowledgement',
        'Dear Customer,\n\nYour home insurance claim has been registered.\n\n'
            'Claim Reference No. : HC-77120\nLoss estimate : Rs 50,000.00\n'
            'Status : Registered\n\nSample General Insurance',
      );
      expect(r?.claimAmountMinor, 5000000);
      expect(r?.currency, 'INR');
    });
  });

  group('insurer names', () {
    test('Zurich alone on its own domain stays Zurich', () {
      final r = _read(
        'Zurich <service@zurich.ae>',
        'Premium received',
        'Dear Customer,\n\nWe have received your premium of AED 950.00 on '
            '01/12/2026 for policy HM-5512098.\n\nZurich Insurance',
      );
      expect(r?.insurer, 'Zurich');
    });

    test('Zurich International Life on the shared domain', () {
      final r = _read(
        'Zurich International Life <renewals@zurich.ae>',
        'Premium reminder',
        'Dear Customer,\n\nYour regular premium of USD 820.00 for policy '
            'LF5512098 is due on 15/01/2027.\n\nCustomer Services',
      );
      expect(r?.insurer, 'Zurich International Life');
      expect(r?.premiumMinor, 82000);
      expect(r?.currency, 'USD');
    });

    test('a Digit text message from another sender header', () {
      final r = _read(
        'AD-GODIGT',
        '',
        'Digit: Your car insurance policy D220943411 for MH12AB1234 expires '
            'on 02-Jan-2027. Renew at Rs.6,480 now.',
      );
      expect(r?.insurer, 'Digit');
      expect(r?.policyKind, PolicyKind.motor);
    });

    test('guard: a bank header is not an insurer with a similar name', () {
      final r = _read(
        'AD-ICICIB',
        '',
        'Your ICICI Bank credit card statement is ready. Total due Rs '
            '12,345.00 by 05-01-2027.',
      );
      expect(r, isNull);
    });
  });

  group('corporate expense tools are never insurance', () {
    test('SAP Concur expense report approved', () {
      final r = _read(
        'SAP Concur <autonotification@concursolutions.com>',
        'Expense report approved',
        'Your expense report "Client visit December" (AED 1,240.00) has been '
            'approved and sent for payment.',
      );
      expect(r, isNull);
    });

    test('Expensify claim reimbursed', () {
      final r = _read(
        'Expensify <concierge@expensify.com>',
        'Your claim has been reimbursed',
        'Good news! Your claim of Rs 4,500.00 for travel was reimbursed to '
            'your bank account.',
      );
      expect(r, isNull);
    });

    test('an HR system expense claim approved by a line manager', () {
      final r = _read(
        'HR Portal <noreply@samplecorp.com>',
        'Your expense claim has been approved',
        'Dear Employee,\n\nYour expense claim EC-22019 for AED 860.00 has '
            'been approved by your line manager and will be paid with the '
            'next payroll run.\n\nHR Team',
      );
      expect(r, isNull);
    });

    test('guard: a health insurer approving medical expenses stays in', () {
      final r = _read(
        _uae,
        'Your claim has been approved',
        'Dear Customer,\n\nYour reimbursement claim CL-55120 for medical '
            'expenses of AED 860.00 has been approved and will be '
            'transferred to your bank account.\n\nClaims Team',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.approved);
    });

    test('guard: a medical expense claim approved by a medical team', () {
      final r = _read(
        _uae,
        'Claim approved',
        'Dear Customer,\n\nYour medical expense claim CL-55122 for AED '
            '1,450.00 has been approved by our medical team and will be '
            'transferred to your bank account.\n\nClaims Team',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimAmountMinor, 145000);
    });

    test('guard: a surveyor note saying we concur stays insurance', () {
      final r = _read(
        _uae,
        'Motor claim update',
        'Dear Customer,\n\nClaim No.: MC-55121\nWe concur with the '
            "surveyor's assessment and your claim of AED 4,200.00 has been "
            'approved.\n\nClaims Team',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
    });
  });

  group('dealer mails that only mention insurance', () {
    test('a car service reminder offering renewal help is not a notice', () {
      final r = _read(
        'Service Reminder <service@dealer-mail.in>',
        'Your car is due for service',
        'Dear Kunal,\n\nYour Sample Sedan (HR43RB2432) is due for its 30,000 '
            'km periodic service.\nBook a slot at the Sample Workshop.\n'
            'Insurance renewal assistance is also available at the '
            'workshop.\n',
      );
      expect(r, isNull);
    });
  });
}
