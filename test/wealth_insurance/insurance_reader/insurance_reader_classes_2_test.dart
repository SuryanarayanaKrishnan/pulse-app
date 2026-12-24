// Miss classes found by the second fresh held-out batch (#630), written
// here in new wording so the rules are general, not tuned to the corpus.
// Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/insurance_mail.dart';
import 'package:pulse/data/insurance_models.dart';

InsuranceMailResult? _read(String from, String subject, String body) =>
    detectInsuranceMail(
      from: from,
      subject: subject,
      body: body,
      receivedAt: DateTime.utc(2026, 12, 20, 8),
    );

void main() {
  group('payouts to the person are not premium events', () {
    test('money back credited, next premium as per schedule', () {
      final r = _read(
        'Sample Life <service@samplelife.co.in>',
        'Money back instalment for your plan',
        'Dear Customer,\n\nThe survival benefit of Rs 40,000 under policy '
            '7788990011 was credited to your account on 02/12/2026.\n'
            'Your policy remains in force. Next premium due as per schedule.',
      );
      expect(r, isNull);
    });

    test('a payout mail that also asks for a premium with its figure', () {
      final r = _read(
        'Sample Life <service@samplelife.co.in>',
        'Premium due for policy 7788990011',
        'Dear Customer,\n\nYour survival benefit is payable next year.\n'
            'Your premium of Rs 12,500 is due on 15/01/2027 for policy '
            '7788990011. Please pay before the due date.',
      );
      expect(r, isNotNull);
      expect(r!.kind, InsuranceMailKind.renewalDue);
      expect(r.premiumMinor, 1250000);
    });
  });

  group('lapsed for good is an ended policy', () {
    test('reinstatement period over', () {
      final r = _read(
        'Sample Insurance <care@sampleinsure.ae>',
        'Policy status update',
        'Dear Client,\n\nPolicy number 4455-6677-8899 has lapsed. The '
            'reinstatement period has expired and the policy can no longer '
            'be reinstated.\n\nRegards',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
    });

    test('a grace period warning is still a premium due', () {
      final r = _read(
        'Sample Insurance <care@sampleinsure.ae>',
        'Grace period reminder',
        'Dear Client,\n\nThe premium of AED 1,200 for policy 4455-6677-8899 '
            'was due on 01/12/2026. Pay by 31/12/2026 or the policy will '
            'lapse. A lapsed policy can be revived within two years.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });
  });

  group('cancellation confirmations', () {
    test('cancelled with a refund is ended, never a premium', () {
      final r = _read(
        'Sample General <noreply@samplegeneral.co.in>',
        'Your cancellation request',
        'Dear Customer,\n\nYour motor policy MTR/5566/778899 has been '
            'cancelled from 01-12-2026. A refund of Rs 2,150 will be '
            'credited to your account within 7 days.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.cancelled);
      expect(r?.premiumMinor, isNull);
    });

    test('a cancelled auto debit is not an ended policy', () {
      final r = _read(
        'Sample General <noreply@samplegeneral.co.in>',
        'Auto debit update',
        'Dear Customer,\n\nThe auto debit mandate for policy MTR/5566/778899 '
            'has been cancelled as requested. Please pay your next premium '
            'online.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.policyEnded));
    });
  });

  group('claim rejection wording', () {
    for (final line in [
      'We regret that the claim could not be considered under the policy terms.',
      'Your claim is not payable as the illness is excluded.',
      'The claim has been repudiated after review.',
    ]) {
      test(line, () {
        final r = _read(
          'Sample Health <claims@samplehealth.ae>',
          'Claim CLM-2026-44551 update',
          'Dear Member,\n\n$line\nClaim Number: CLM-2026-44551\n'
              'Policy Number: HLT/1122/334455',
        );
        expect(r?.kind, InsuranceMailKind.claimUpdate);
        expect(r?.claimStatus, ClaimStatus.rejected);
      });
    }

    test('non payable items in a settled claim stay paid', () {
      final r = _read(
        'Sample Health <claims@samplehealth.ae>',
        'Claim CLM-2026-44552 settled',
        'Dear Member,\n\nYour claim has been settled and AED 3,400 was '
            'credited to your account. Non payable items: AED 150.\n'
            'Claim Number: CLM-2026-44552\nPolicy Number: HLT/1122/334455',
      );
      expect(r?.claimStatus, ClaimStatus.paid);
    });
  });

  group('sum insured without a currency', () {
    test('lakh wording with a rupee premium', () {
      final r = _read(
        'Sample Health <renewals@samplehealth.co.in>',
        'Renewal notice',
        'Dear Customer,\n\nPolicy Number: 9988776655\nPolicy Expiry Date: '
            '10-04-2027\nSum Insured: 10 Lakh\nRenewal Premium: Rs 18,000',
      );
      expect(r?.sumInsuredMinor, 100000000);
      expect(r?.sumInsuredCurrency, 'INR');
    });

    test('crore wording with no currency anywhere is rupees', () {
      final r = _read(
        'Sample Life <service@samplelife.co.in>',
        'Your term policy renewal',
        'Dear Customer,\n\nPolicy Number: 1122334455\nDue Date: 10-04-2027\n'
            'Life Cover: 1 Crore\nPlease renew before the due date.',
      );
      expect(r?.sumInsuredMinor, 1000000000);
      expect(r?.sumInsuredCurrency, 'INR');
    });

    test('insured value in Indian grouping takes the mail currency', () {
      final r = _read(
        'Sample General <renewals@samplegeneral.co.in>',
        'Renew your car policy',
        'Dear Customer,\n\nPolicy Number: MT1122334455\nPolicy Expiry '
            'Date: 18-05-2027\nInsured Value: 7,25,000\nRenewal Premium: '
            '₹ 21,000.00',
      );
      expect(r?.sumInsuredMinor, 72500000);
      expect(r?.sumInsuredCurrency, 'INR');
    });

    test('a dirham mail takes dirhams for a bare insured value', () {
      final r = _read(
        'Sample Insurance <renewals@sampleinsure.ae>',
        'Motor renewal reminder',
        'Dear Customer,\n\nPolicy Number: MOT/7788/990011\nPolicy Expiry '
            'Date: 18-05-2027\nInsured Value: 85,000\nRenewal Premium: '
            'AED 2,450.00',
      );
      expect(r?.sumInsuredMinor, 8500000);
      expect(r?.sumInsuredCurrency, 'AED');
    });
  });
}
