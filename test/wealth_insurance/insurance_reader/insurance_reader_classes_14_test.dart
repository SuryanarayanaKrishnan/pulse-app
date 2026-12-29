// Miss classes found by the fourteenth fresh held-out batch (#745),
// written here in new wording so the rules are general capabilities, not
// patches tuned to the corpus: dotted leaders ("Label ....... value") in
// HTML and plain mail; travel certificates issued under a product's own
// name, in any mix of currencies, with the trip's medical cover as the sum
// insured; bancassurance mail where a bank issues for a named underwriter;
// money in USD, EUR and GBP with European decimal commas and settlement
// amounts; app digests whose policy line names the vehicle; term plans
// known by product name; near-duplicate insurer names and the QIC brand;
// "@ Rs N" in text messages; premiums beside lakh-word covers; dotted and
// long X masks beside the cover's name or in an auto-debit note; and a
// gym, club or streaming plan that only mentions a partner's cover, which
// is never insurance. Each group also holds overreach guards.
// Synthetic data only.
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
const _lifeIn = 'Sample Life Insurance <care@samplelife.co.in>';
const _uae = 'Sample Insurance <care@sampleinsure.ae>';

String _html(String inner) =>
    '<!DOCTYPE html><html><body><table><tr><td>'
    '<p style="font-family:Arial">$inner</p>'
    '</td></tr></table></body></html>';

void main() {
  group('dotted leaders between a label and its value', () {
    test('HTML renewal with spaced dot leaders', () {
      final r = _read(
        _uae,
        'Motor renewal reminder',
        _html(
          'Dear customer, your motor policy is due for renewal.</p><p>'
          'Policy number . . . . . . . MTR-88-4410923<br>'
          'Vehicle . . . . . . . . . . Sample Sedan 2022<br>'
          'Expiry date . . . . . . . . 09/01/2027<br>'
          'Renewal premium . . . . . . AED 2,315.00',
        ),
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyKind, PolicyKind.motor);
      expect(r?.policyRefLast4, '0923');
      expect(_iso(r?.renewsOn), '2027-01-09');
      expect(r?.premiumMinor, 231500);
      expect(r?.currency, 'AED');
    });

    test('plain renewal with middle dot and ellipsis leaders', () {
      final r = _read(
        _generalIn,
        'Health policy renewal',
        'Dear Sir/Madam,\n\nYour family health policy is due for renewal.\n\n'
            'Policy No ··········· 2210/55/8834217\n'
            'Sum insured ………… Rs 10 Lakh\n'
            'Renewal date ········ 15/01/2027\n'
            'Premium payable …… Rs. 18,450.00\n\nTeam Sample General',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyKind, PolicyKind.health);
      expect(r?.policyRefLast4, '4217');
      expect(r?.sumInsuredMinor, 100000000);
      expect(r?.premiumMinor, 1845000);
      expect(_iso(r?.renewsOn), '2027-01-15');
    });

    test('a premium beside a lakh-word cover is still the premium', () {
      final r = _read(
        _generalIn,
        'Personal accident renewal reminder',
        'Dear Customer,\n\nYour personal accident policy number 7735102948 '
            'is due for renewal.\n\nCover amount ............. Rs 50 Lakhs\n'
            'Renewal due date ......... 03.02.2027\n'
            'Premium payable .......... Rs. 2,960.00\n\nRegards',
      );
      expect(r?.premiumMinor, 296000);
      expect(r?.currency, 'INR');
      expect(r?.sumInsuredMinor, 500000000);
      expect(_iso(r?.renewsOn), '2027-02-03');
    });

    test('guard: a hotel booking with leaders is not insurance', () {
      final r = _read(
        'Sample Hotels <stay@samplehotels.example>',
        'Your booking is confirmed',
        _html(
          'Booking number ........ BK-55102934<br>'
          'Room .................. Deluxe King<br>'
          'Check in .............. 12/01/2027<br>'
          'Total paid ............ AED 1,250.00',
        ),
      );
      expect(r, isNull);
    });
  });

  group('travel certificates issued under a product name', () {
    test('EUR medical cover beside an AED premium', () {
      final r = _read(
        _uae,
        'Your travel certificate',
        'Dear traveller,\n\nYour Schengen Shield has been issued. Bon voyage!'
            '\n\nCertificate No ...... TRV-2026-5519027\n'
            'Trip start .......... 04/01/2027\nTrip end ............ '
            '18/01/2027\nMedical cover ....... EUR 30.000,00\n'
            'Premium paid ........ AED 212.00\n',
      );
      expect(r, isNotNull);
      expect(r!.policyKind, PolicyKind.travel);
      expect(
        r.kind,
        anyOf(InsuranceMailKind.policyIssued, InsuranceMailKind.premiumPaid),
      );
      expect(r.policyRefLast4, '9027');
      expect(_iso(r.startOn), '2027-01-04');
      expect(_iso(r.renewsOn), '2027-01-18');
      expect(r.sumInsuredMinor, 3000000);
      expect(r.sumInsuredCurrency, 'EUR');
      expect(r.premiumMinor, 21200);
      expect(r.currency, 'AED');
    });

    test('GBP medical cover beside an INR premium, renewed', () {
      final r = _read(
        _generalIn,
        'Student travel policy',
        'Dear student,\n\nYour Student Explorer has been renewed for the '
            'new term.\n\nPolicy No: 4420/77/2290184\nCover from: 01/02/2027'
            '\nCover to: 31/01/2028\nOverseas medical cover: GBP 150,000\n'
            'Premium paid: Rs. 21,980\n',
      );
      expect(r, isNotNull);
      expect(r!.policyKind, PolicyKind.travel);
      expect(r.sumInsuredMinor, 15000000);
      expect(r.sumInsuredCurrency, 'GBP');
      expect(r.premiumMinor, 2198000);
      expect(r.currency, 'INR');
    });

    test('guard: an airline e-ticket that offers travel insurance', () {
      final r = _read(
        'Sample Air <bookings@sampleair.example>',
        'Your e-ticket',
        'Dear guest,\n\nYour e-ticket has been issued. Booking reference '
            'ABX42K.\n\nFare paid: AED 1,840.00\n\nAdd travel insurance '
            'from our partner for your trip.',
      );
      expect(r, isNull);
    });

    test('guard: an insurer\'s refund issued is not a policy issued', () {
      final r = _read(
        _uae,
        'Refund for your cancelled policy',
        'Dear customer,\n\nYour refund has been issued for policy '
            'TRV-77012345 after cancellation.\nRefund amount: AED 150.00',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyIssued));
    });
  });

  group('bancassurance: a bank issues for a named underwriter', () {
    test('a clause between the cover and its verb', () {
      final r = _read(
        'Emirates NBD <insurance@emiratesnbd.com>',
        'Your motor insurance',
        'Dear customer,\n\nYour Motor Insurance policy, arranged by us and '
            'underwritten by Sukoon Insurance, has been issued.\n\n'
            'Policy number: MOT-2026-3318452\nCover period: 05 Jan 2027 to '
            '04 Jan 2028\nPremium: AED 2,104.50 charged to your card ending '
            '1188',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.insurer, 'Sukoon');
      expect(r?.policyKind, PolicyKind.motor);
      expect(r?.policyRefLast4, '8452');
      expect(r?.premiumMinor, 210450);
    });

    test('guard: the bank\'s offer naming an underwriter is no policy', () {
      final r = _read(
        'Emirates NBD <offers@emiratesnbd.com>',
        'Protect your home',
        'Get home insurance underwritten by Orient Insurance from AED 350 a '
            'year. Apply in minutes in the app.',
      );
      expect(r, isNull);
    });
  });

  group('money in USD, EUR and GBP', () {
    test('settlement amount with a European decimal comma', () {
      final r = _read(
        _generalIn,
        'Travel claim settled',
        'Dear customer,\n\nYour travel claim (baggage delay) under policy '
            '5517302948 has been settled.\n\nSettlement amount: EUR 1.234,56'
            '\nPaid in INR at the day\'s exchange rate.',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.paid);
      expect(r?.claimAmountMinor, 123456);
      expect(r?.currency, 'EUR');
    });

    test('claim payout in GBP with a decimal comma', () {
      final r = _read(
        _uae,
        'Claim paid',
        'Dear member,\n\nYour claim CLM-88123 under policy TRV-55190044 has '
            'been paid.\nClaim payout: GBP 980,40\n',
      );
      expect(r?.claimAmountMinor, 98040);
      expect(r?.currency, 'GBP');
    });

    test('USD settlement with a western decimal point', () {
      final r = _read(
        _generalIn,
        'Claim settled',
        'Your travel claim under policy 7719028833 has been settled.\n'
            'Settlement amount: USD 3,410.75',
      );
      expect(r?.claimAmountMinor, 341075);
      expect(r?.currency, 'USD');
    });

    test('guard: Indian grouping is still read the Indian way', () {
      final r = _read(
        _generalIn,
        'Renewal reminder',
        'Your health policy 2210/55/8834217 is due for renewal on '
            '15/01/2027.\nSum insured: Rs. 5,00,000\nRenewal premium: '
            'Rs. 12,450.00',
      );
      expect(r?.sumInsuredMinor, 50000000);
      expect(r?.premiumMinor, 1245000);
    });
  });

  group('app digests: the policy line names the vehicle', () {
    for (final (word, kind) in [
      ('Scooter', PolicyKind.motor),
      ('Two-wheeler', PolicyKind.motor),
      ('Car', PolicyKind.motor),
    ]) {
      test('$word renewal among wellness tips', () {
        final r = _read(
          'Sample General App <notify@samplegeneral.co.in>',
          'Your weekly digest',
          'Your updates\n\n[2 Dec] Wellness: 9,000 steps a day keeps you fit.'
              '\n[3 Dec] Tip: keep your health e-card handy for cashless '
              'claims at network hospitals.\n[4 Dec] Renewal due: $word policy '
              '••••7712 expires on 28 Dec 2026. Renew at ₹3,140 in one tap.',
        );
        expect(r?.kind, InsuranceMailKind.renewalDue);
        expect(r?.policyKind, kind);
        expect(r?.policyRefLast4, '7712');
        expect(r?.premiumMinor, 314000);
      });
    }

    test('guard: a health policy line among car tips stays health', () {
      final r = _read(
        'Sample General App <notify@samplegeneral.co.in>',
        'Your weekly digest',
        'Your updates\n\n[2 Dec] Tip: check your car tyres before a long '
            'drive.\n[3 Dec] Renewal due: Health policy ••••5520 expires on '
            '30 Dec 2026. Renew at ₹14,200 in one tap.',
      );
      expect(r?.policyKind, PolicyKind.health);
    });
  });

  group('term plans known by product name', () {
    test('Plan/Term label', () {
      final r = _read(
        _lifeIn,
        'Premium due notice',
        'PREMIUM DUE NOTICE\n\nPolicy No        : 772910345\n'
            'Plan/Term        : Saral Jeevan Bima (859) / 20\n'
            'Due Date         : 15/01/2027\n'
            'Instalment Premium : Rs. 8,210.00\n',
      );
      expect(r?.policyKind, PolicyKind.lifeTerm);
      expect(r?.premiumMinor, 821000);
    });

    test('a term product named in prose', () {
      final r = _read(
        _lifeIn,
        'Renewal premium reminder',
        'Dear customer,\n\nThe premium for your Jeevan Amar policy '
            '558102776 is due on 02/02/2027.\nPremium payable: Rs. 14,880',
      );
      expect(r?.policyKind, PolicyKind.lifeTerm);
    });

    test('guard: an endowment plan stays a savings plan', () {
      final r = _read(
        _lifeIn,
        'Renewal premium reminder',
        'Dear customer,\n\nThe premium for your policy 558102990 (Jeevan '
            'Anand) is due on 02/02/2027.\nPremium payable: Rs. 24,300',
      );
      expect(r?.policyKind, PolicyKind.lifeSavings);
    });
  });

  group('near-duplicate insurer names', () {
    test('a header that fits Tata AIA and Tata AIG: the text names AIG', () {
      final r = _read(
        'VM-TATAAI',
        '',
        'Tata AIG: Two Wheeler Insurance XXXXXXXXXX3391 (MH12AB4410) expires '
            'on 30/12/26. Renewal premium Rs.1,284/-. Pay at the app.',
      );
      expect(r?.insurer, 'Tata AIG');
      expect(r?.policyRefLast4, '3391');
      expect(r?.policyKind, PolicyKind.motor);
    });

    test('the same header naming Tata AIA', () {
      final r = _read(
        'VM-TATAAI',
        '',
        'Tata AIA Life: premium of Rs.22,410 for policy 884120775 is due on '
            '05/01/2027. Pay online to keep your cover.',
      );
      expect(r?.insurer, 'Tata AIA');
    });

    test('QIC is named by its brand', () {
      final r = _read(
        'QIC Insurance <motor@qic.ae>',
        'Motor renewal',
        'Your motor policy 12-501-0099812 expires on 20 January 2027.\n'
            'Renewal price: AED 1,640.00',
      );
      expect(r?.insurer, 'QIC Insurance');
    });
  });

  group('text messages: "@ Rs" and masks', () {
    test('renew today @ INR', () {
      final r = _read(
        'VK-GODIGT',
        '',
        'Your Bike policy ******2207 for KA05MN4410 expires on 08-01-2027. '
            'Renew today @ INR 1,118 at https://example.invalid/r/1 .',
      );
      expect(r?.premiumMinor, 111800);
      expect(r?.currency, 'INR');
      expect(r?.policyRefLast4, '2207');
    });

    test('pay @ Rs', () {
      final r = _read(
        'VK-GODIGT',
        '',
        'Your Car policy ******9051 expires on 11-01-2027. Pay @ Rs 6,450 to '
            'renew.',
      );
      expect(r?.premiumMinor, 645000);
    });

    test('auto-debit note with a dotted mask', () {
      final r = _read(
        'VK-AXISBK',
        '',
        'Dear Customer, your a/c no. XXXXXXXX2210 is debited for Rs. 9,812.00 '
            'on 12/12/26 (NACH: SBI LIFE Policy ...4471). Available balance: '
            'Rs.41,002.00',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.policyRefLast4, '4471');
      expect(r?.premiumMinor, 981200);
    });

    test('guard: a debit to a shop is not a policy', () {
      final r = _read(
        'VK-AXISBK',
        '',
        'Dear Customer, your a/c no. XXXXXXXX6449 is debited for Rs. 2,100.00 '
            'on 12/12/26 (POS: SAMPLE MART ...4471). Available balance: '
            'Rs.14,879.00',
      );
      expect(r, isNull);
    });
  });

  group('memberships that mention a partner\'s cover are not insurance', () {
    test('a club membership with complimentary travel insurance', () {
      final r = _read(
        'Sample Club <members@sampleclub.example>',
        'Your membership renews soon',
        'Hi,\n\nYour club membership (member ID 4410278) will renew on '
            '05/01/2027 for AED 2,400.00. It comes with complimentary travel '
            'insurance from our partner.',
      );
      expect(r, isNull);
    });

    test('a streaming plan with device protection from a partner', () {
      final r = _read(
        'Sample Stream <billing@samplestream.example>',
        'Your subscription renews',
        'Your annual subscription renews on 14/01/2027 for INR 1,499. Your '
            'plan includes device protection cover provided by our partner '
            'insurer.',
      );
      expect(r, isNull);
    });

    test('guard: an insurer\'s own renewal with a free perk is read', () {
      final r = _read(
        _uae,
        'Health renewal',
        'Your health policy HLT-2026-771204 (member ID 88120) renews on '
            '10/01/2027. Renewal premium: AED 3,250.00. It includes free gym '
            'membership from our partner.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.premiumMinor, 325000);
    });
  });
}
