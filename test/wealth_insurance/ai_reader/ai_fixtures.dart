/// Synthetic policy, deposit and statement text for the on-device AI
/// second reader tests (#762). Every name, number and amount is made up.
library;

import 'dart:convert';

class AiMail {
  const AiMail(this.from, this.subject, this.body);
  final String from, subject, body;
}

/// The rules read it as a renewed policy but miss the policy number,
/// which the mail prints without a label.
const renewedNoNumber = AiMail(
  '"Fidelity United" <policy.services@fidelityunited.ae>',
  'Your policy has been renewed',
  'Dear Policyholder,\n'
      'Your health insurance policy has been renewed.\n'
      'Period of insurance: 28 Dec 2026 to 27/12/2027\n'
      'Total premium (incl. VAT): AED 3,527.00\n'
      'Please quote HLT40021234 whenever you call us.\n'
      'This is a system generated email, please do not reply.',
);

/// The rules find no policy, but their own check says it is an insurer's
/// renewal notice they could not read.
const expiringUnread = AiMail(
  '"Orient Insurance" <noreply@orientinsurance.ae>',
  'Your policy is expiring',
  'Dear Customer, your insurance policy is about to expire. Please renew it '
      'on our website to stay protected. It runs out 14.02.2027. '
      'Ref MTR22905512.',
);

/// The rules read every field: the model is never asked.
const renewalComplete = AiMail(
  '"Orient Insurance" <noreply@orientinsurance.ae>',
  'Renewal reminder',
  'Dear Customer,\n'
      'Your motor insurance policy is due for renewal. Renew before it '
      'expires to stay covered.\n'
      'Cover ends on the 14th of February 2027 for vehicle policy '
      'MTR22905512.\n'
      'Thank you for choosing Orient Insurance.',
);

/// The rules read a new deposit but miss its rate.
const fdNoRate = AiMail(
  'Emirates NBD <noreply@emiratesnbd.com>',
  'Fixed deposit e-advice',
  'Dear Customer, the advice for your fixed deposit XXXX6397 opened today is '
      'attached. Your deposit of AED 50,000.00 earns 4.10% p.a. until '
      '20/12/2027. This is a system generated mail.',
);

/// The rules find no advice; their kind vote says closed.
const fdClosedUnread = AiMail(
  '"Sample Bank" <care@samplebank.in>',
  'FD',
  'Your term deposit has been closed prematurely today as requested. '
      'Thank you.',
);

/// A card alert: no policy, no deposit. The model must never see it.
const cardAlert = AiMail(
  'Emirates NBD <alerts@emiratesnbd.com>',
  'Transaction alert',
  'Dear Customer, Purchase of AED 1,199.00 with Credit Card ending 1234 at '
      'SAMPLE MART, DUBAI.',
);

/// A newsletter that talks about insurance: not wealth mail by the rules.
const newsletter = AiMail(
  '"Money Weekly" <news@moneyweekly.example>',
  'Five things to know this week',
  'Health insurance premiums are rising. Fixed deposit rates are steady. '
      'Read more on our site.',
);

/// A CDSL statement whose second debt row does not fit the layout.
const casText = '''Central Depository Services (India) Limited
CONSOLIDATED ACCOUNT STATEMENT
HOLDING STATEMENT AS ON 30-11-2026
ISIN Security Current Bal Frozen Bal Pledge Bal Free Bal Market Price / Face Value Value (`)
INE222D07EF3 DEMO CAPITAL LIMITED SEC RED NCD 10.50% 30JUN2028 FV RS 1000 15.000 0.000 0.000 15.000 1,020.00 15,300.00
Bond held: SAMPLE HOUSING FINANCE NCD; ISIN INE555H08AB7; quantity 40; worth Rs 41,220.00 as on date
INE111A01011 SAMPLE INDUSTRIES LIMITED EQUITY 10.000 0.000 0.000 10.000 2,450.00 24,500.00
''';

/// The model's JSON answer.
String reply(Map<String, Object?> m) => jsonEncode(m);

Map<String, Object?> insuranceReply({
  bool isInsurance = true,
  String? kind,
  String? insurer,
  String? policyType,
  String? policyNumber,
  String? renewsOn,
  String? premium,
  String? currency,
}) => {
  'is_insurance': isInsurance,
  'kind': kind,
  'insurer': insurer,
  'policy_type': policyType,
  'policy_number': policyNumber,
  'renews_on': renewsOn,
  'start_on': null,
  'paid_on': null,
  'premium': premium,
  'currency': currency,
  'sum_insured': null,
  'claim_status': null,
  'claim_amount': null,
  'end_reason': null,
};
