// Rules of the insurance mail reader added for #624, #627 and #629.
// Every mail here is SYNTHETIC and brand neutral (example.* domains, made up
// numbers), written by hand for each rule, never copied from a corpus.
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/insurance_mail.dart';
import 'package:pulse/core/engine/mail_wealth.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/receipt_service.dart';

final _at = DateTime.utc(2030, 3, 17, 10);

InsuranceMailResult? _read(String from, String subject, String body) =>
    detectInsuranceMail(
      from: from,
      subject: subject,
      body: body,
      receivedAt: _at,
    );

class _Sink implements Analytics {
  @override
  Future<void> init() async {}
  @override
  void track(AnalyticsEvent e) {}
  @override
  void screen(String name) {}
  @override
  void identify(String userId) {}
  @override
  void reset() {}
}

void main() {
  group('real mailbox classes (#627), now gated', () {
    final cases = (jsonDecode(
      File('test/fixtures/realmail_classes/cases.json').readAsStringSync(),
    ) as List).cast<Map<String, Object?>>();
    for (final c in cases.where((c) => c['reader'] == 'insurance')) {
      test('${c['class']}: ${c['description']}', () {
        final e = (c['expect'] as Map).cast<String, Object?>();
        final r = detectInsuranceMail(
          from: c['from'] as String,
          subject: c['subject'] as String,
          body: c['body'] as String,
          receivedAt: DateTime.parse(c['receivedAt'] as String),
        );
        if (e.containsKey('kind')) expect(r?.kind.wire, e['kind']);
        if (e['kindNot'] != null) expect(r?.kind.wire, isNot(e['kindNot']));
        if (r == null) return;
        if (e.containsKey('renewsOn')) {
          expect(r.renewsOn?.toIso(), e['renewsOn']);
        }
        if (e.containsKey('startOn')) expect(r.startOn?.toIso(), e['startOn']);
        if (e.containsKey('premiumMinor')) {
          expect(r.premiumMinor, e['premiumMinor']);
        }
        if (e.containsKey('currency')) expect(r.currency, e['currency']);
        if (e.containsKey('policyKind')) {
          expect(r.policyKind.wire, e['policyKind']);
        }
        if (e.containsKey('claimStatus')) {
          expect(r.claimStatus?.name, e['claimStatus']);
        }
        if (e.containsKey('claimAmountMinor')) {
          expect(r.claimAmountMinor, e['claimAmountMinor']);
        }
        if (e['claimStatusIn'] != null) {
          expect(e['claimStatusIn'] as List, contains(r.claimStatus?.name));
        }
        if (e['hasPolicyRef'] == true) expect(r.policyRefLast4, isNotNull);
      });
    }
  });

  group('phrasing families (hand written regression cases)', () {
    final cases =
        ((jsonDecode(
                  File('test/fixtures/insurance_mail/phrasing_families.json')
                      .readAsStringSync(),
                ) as Map)['cases']
                as List)
            .cast<Map<String, Object?>>();
    for (final c in cases) {
      test('${c['id']}: ${c['subject']}', () {
        final e = (c['exp'] as Map).cast<String, Object?>();
        final r = detectInsuranceMail(
          from: c['from'] as String,
          subject: c['subject'] as String,
          body: c['body'] as String,
          receivedAt: DateTime.utc(2030, 3, 20),
        );
        if (e.containsKey('kind')) expect(r?.kind.wire, e['kind']);
        if (e['kindNot'] != null) expect(r?.kind.wire, isNot(e['kindNot']));
        if (r == null) return;
        if (e['renews'] != null) expect(r.renewsOn?.toIso(), e['renews']);
        if (e['grace'] != null) expect(r.graceEndsOn?.toIso(), e['grace']);
        if (e['start'] != null) expect(r.startOn?.toIso(), e['start']);
        if (e['paid'] != null) expect(r.paidOn?.toIso(), e['paid']);
        if (e['prem'] != null) expect(r.premiumMinor, e['prem']);
        if (e['pk'] != null) expect(r.policyKind.wire, e['pk']);
        if (e['claim'] != null) expect(r.claimStatus?.name, e['claim']);
        if (e['camt'] != null) expect(r.claimAmountMinor, e['camt']);
      });
    }
  });

  group('premium paid only when a payment is stated', () {
    test('a debit receipt with the next due date is a payment', () {
      final r = _read(
        'Acme Cover <care@acmecover.example>',
        'Premium collected',
        'Dear member,\n'
            'Your quarterly premium of AED 1,250.00 for policy AC-77-104455 '
            'was collected from your card on 12 Mar 2030.\n'
            'Your next instalment falls due on 12/06/2030.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.premiumMinor, 125000);
      expect(r?.paidOn?.toIso(), '2030-03-12');
      expect(r?.renewsOn?.toIso(), '2030-06-12');
    });

    test('"we have not received your premium" is a premium due', () {
      final r = _read(
        'Acme Cover <care@acmecover.example>',
        'Premium pending for policy AC-77-104455',
        'We have not yet received your premium of AED 1,250.00 for policy '
            'AC-77-104455. Kindly pay by 20/03/2030 to keep your cover.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.renewsOn?.toIso(), '2030-03-20');
    });

    test('a failed payment is never a receipt', () {
      final r = _read(
        'Acme Cover <care@acmecover.example>',
        'Payment unsuccessful',
        'Your premium payment of AED 1,250.00 for policy AC-77-104455 could '
            'not be processed on 12/03/2030. Please pay before 31/03/2030.',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
    });

    test('a mandate set up confirmation with no payment is nothing', () {
      final r = _read(
        'Acme Life <service@acmelife.example>',
        'Standing instruction registered for Policy No. 55001234',
        '<p>Dear customer,</p><p>Policy No: 55001234</p><p>Your standing '
            'instruction has been successfully registered for future premiums '
            'of your policy.</p>',
      );
      expect(r, isNull);
    });

    test('a list of past receipts in a statement is not a payment', () {
      final r = _read(
        'Acme Life <service@acmelife.example>',
        'Your policy statement',
        '<p>Policy No.: 55001234</p><p>Payment history</p><table>'
            '<tr><td>Receipt No</td><td>Paid On</td><td>Amount (INR)</td></tr>'
            '<tr><td>RC0001</td><td>01/02/2029</td><td>12,000.00</td></tr>'
            '<tr><td>RC0002</td><td>01/02/2028</td><td>12,000.00</td></tr>'
            '</table><p>Next premium due date: 01/02/2030</p>',
      );
      expect(r?.kind, isNot(InsuranceMailKind.premiumPaid));
      // The history rows never give the premium.
      expect(r?.premiumMinor, isNull);
    });
  });

  group('tables', () {
    test('a pipe table renewal notice is read', () {
      final r = _read(
        'Acme Cover <renewals@acmecover.example>',
        'Renewal reminder',
        'Dear customer,\n'
            '| Policy Number | HM/2030/009912 |\n'
            '|---|---|\n'
            '| Cover | Home Contents Insurance |\n'
            '| Renewal Date | 02.05.2030 |\n'
            '| Amount Payable | AED 640.00 |\n',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyRefLast4, '9912');
      expect(r?.renewsOn?.toIso(), '2030-05-02');
      expect(r?.premiumMinor, 64000);
    });

    test('labels in one row and values in the next are paired', () {
      final r = _read(
        'Acme Life <service@acmelife.example>',
        'Premium due',
        '<table><tr><td>Policy Number</td><td>Due Date</td>'
            '<td>Amount (INR)</td></tr><tr><td>77001234</td>'
            '<td>15/04/2030</td><td>9,500.00</td></tr></table>'
            '<p>Your premium is due. Please pay on time.</p>',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
      expect(r?.policyRefLast4, '1234');
      expect(r?.renewsOn?.toIso(), '2030-04-15');
      expect(r?.premiumMinor, 950000);
      expect(r?.currency, 'INR');
    });

    test('alternative cover options never become the premium', () {
      final r = _read(
        'Acme General <renewals@acmegeneral.example>',
        'Renewal notice',
        'Policy No: 4400991122\nExpiry Date: 30/04/2030\n'
            'Renewal Premium: Rs. 12,400.00\n'
            'Options with more cover:\n'
            'SI Rs. 20,00,000 - Premium Rs. 18,900.00\n',
      );
      expect(r?.premiumMinor, 1240000);
    });
  });

  group('policy end and payouts', () {
    test('a processed surrender ends the policy', () {
      final r = _read(
        'Acme Life <service@acmelife.example>',
        'Surrender of Policy No. 55001234',
        'Dear customer,\nYour surrender request has been processed and the '
            'surrender value of INR 1,84,300.00 has been credited to your '
            'bank account on 10/03/2030.\nPolicy No: 55001234',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.surrendered);
      expect(r?.premiumMinor, isNull);
    });

    test('a lapse with a way back is still a premium due', () {
      final r = _read(
        'Acme Life <service@acmelife.example>',
        'Your policy has lapsed',
        'Policy No: 55001234\nYour policy has lapsed as the premium of '
            'INR 12,000 due on 01/01/2030 was not paid. You can revive it by '
            'paying before 31/03/2030.',
      );
      expect(r?.kind, InsuranceMailKind.renewalDue);
    });

    test('a lapse with no way back ends the policy', () {
      final r = _read(
        'Acme Life <service@acmelife.example>',
        'Policy status update',
        'Policy No: 55001234\nYour policy has lapsed and is no longer in '
            'force. No further premiums are payable.',
      );
      expect(r?.kind, InsuranceMailKind.policyEnded);
      expect(r?.endReason, PolicyEndReason.lapsed);
    });

    test('a money back payout notice is not a premium due', () {
      final r = _read(
        'Acme Life <service@acmelife.example>',
        'Money back instalment for Policy No. 55001234',
        'Your money back instalment payout is due on 01/04/2030 and will be '
            'paid to your bank account ending 0001.',
      );
      expect(r, isNull);
    });
  });

  group('claims, dates, senders', () {
    test('a claims officer asking for papers asks for more info', () {
      final r = _read(
        'Claims Desk <claims@acmecover.example>',
        'RE: Claim No. CL-2030-55501',
        'Dear sir,\nKindly furnish the original repair invoice and a copy of '
            'your driving licence so we can proceed.\nClaims team',
      );
      expect(r?.kind, InsuranceMailKind.claimUpdate);
      expect(r?.claimStatus, ClaimStatus.infoRequested);
    });

    test('"payment will be credited within 5 days" is approved', () {
      final r = _read(
        'Claims Desk <claims@acmecover.example>',
        'RE: Claim No. CL-2030-55501',
        'Your settlement amount will be credited to your account within 5 '
            'working days.',
      );
      expect(r?.claimStatus, ClaimStatus.approved);
    });

    test('a period with times and a two digit year is read', () {
      final r = _read(
        'Acme Cover <docs@acmecover.example>',
        'Your policy schedule',
        'Your policy has been issued.\nPolicy Number: TR-2030-88123\n'
            'Period of Insurance: From 05/05/2030 00:00 hrs To 04-MAY-31 '
            'Midnight\nTotal Premium: AED 300.00',
      );
      expect(r?.kind, InsuranceMailKind.policyIssued);
      expect(r?.startOn?.toIso(), '2030-05-05');
      expect(r?.renewsOn?.toIso(), '2031-05-04');
    });

    test('the year of a date is never a premium', () {
      final r = _read(
        'Acme Life <service@acmelife.example>',
        'Policy issued',
        'Your policy has been issued.\nPolicy Number: 66001234\n'
            'Modal Premium: AED 900.00\nNext Premium Due Date: 01 JUN 2030',
      );
      expect(r?.premiumMinor, 90000);
    });

    test('a product label decides the kind over footer words', () {
      final r = _read(
        'Acme Cover <renewals@acmecover.example>',
        'Renewal notice',
        'Policy No.: TRV-2030-0001\nProduct Name: Travel Shield Annual\n'
            'Expiry Date: 01/05/2030\nRenewal Premium: AED 410.00\n'
            'Regulated by the regulator, registration no. 100.',
      );
      expect(r?.policyKind, PolicyKind.travel);
    });

    test('a forwarded mail is read as its insurer\'s', () {
      final r = _read(
        'Me <me@example.org>',
        'Fwd: Premium receipt',
        '---------- Forwarded message ---------\n'
            'From: Acme Cover <care@acmecover.example>\n'
            'Date: Mon, 11 Mar 2030 at 09:00\n'
            'Subject: Premium receipt\n'
            'To: me@example.org\n\n'
            'We have received your premium of AED 500.00 on 11/03/2030 for '
            'policy AC-55-000321.',
      );
      expect(r?.kind, InsuranceMailKind.premiumPaid);
      expect(r?.insurer, 'Acmecover');
    });

    test('a bank mail forwarded is still not insurance', () {
      final r = _read(
        'Me <me@example.org>',
        'Fwd: Card debited',
        '---------- Forwarded message ---------\n'
            'From: Emirates NBD <alerts@emiratesnbd.com>\n'
            'Subject: Card debited\n\n'
            'Your card was debited with AED 500.00 for premium of policy '
            'AC-55-000321 on 11/03/2030.',
      );
      expect(r, isNull);
    });
  });

  group('policy end offer (Plus suggestion, never automatic)', () {
    const policy = InsurancePolicy(
      id: 'p1',
      kind: PolicyKind.lifeSavings,
      insurer: 'Acme Life',
      currency: 'INR',
      policyNumber: '55001234',
    );
    InsuranceMailResult ended(String ref) => InsuranceMailResult(
      kind: InsuranceMailKind.policyEnded,
      insurer: 'Acme Life',
      policyKind: PolicyKind.lifeSavings,
      confidence: 0.8,
      policyRefLast4: ref,
      endReason: PolicyEndReason.surrendered,
    );

    test('offers to mark the matching policy as surrendered', () {
      final a = planInsuranceMail(ended('1234'), [
        policy,
      ], received: const CalDate(2030, 3, 17));
      expect(a, isA<PolicyEndOffer>());
      final o = a as PolicyEndOffer;
      expect(o.title, 'Mark Acme Life policy as surrendered?');
      expect(o.policy.id, 'p1');
      // A caller that does not show the offer yet does nothing with it.
      expect(a, isA<NoInsuranceAction>());
    });

    test('no saved policy matches: nothing, and never an add suggestion', () {
      final a = planInsuranceMail(ended('9999'), [
        policy,
      ], received: const CalDate(2030, 3, 17));
      expect(a.runtimeType, NoInsuranceAction);
    });
  });

  group('insurer renewal notice never lands in Subscriptions (#629)', () {
    const from = 'Acme Life Insurance <care@acmelife.example>';
    const subject = 'Your renewal premium is due';
    const body =
        'Dear customer,\nYour renewal premium for your life insurance policy '
        'is due on 06/04/2030. Renew now to keep your cover.';

    test('an unreadable insurer renewal still counts as wealth mail', () {
      // The reader cannot use it (no policy number, unknown insurer) ...
      expect(_read(from, subject, body), isNull);
      // ... but it is an insurer's renewal notice.
      expect(
        isInsurerRenewalNotice(from: from, subject: subject, body: body),
        isTrue,
      );
      expect(
        ReceiptService.isWealthMail(
          ReceiptMessage(
            id: 'm1',
            from: from,
            subject: subject,
            body: body,
            receivedAt: _at,
          ),
        ),
        isTrue,
      );
    });

    test('an app\'s premium plan renewal is not an insurer notice', () {
      expect(
        isInsurerRenewalNotice(
          from: 'Lifetime Music <billing@lifetimemusic.example>',
          subject: 'Your Premium plan renews soon',
          body: 'Your Premium subscription will renew on 06/04/2030 for AED 19.99.',
        ),
        isFalse,
      );
    });

    for (final hooked in [false, true]) {
      test(
        'a scan keeps it out of upcoming renewals '
        '(${hooked ? 'reader set and finds nothing' : 'no reader'})',
        () async {
          final db = PulseDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          final source = InMemoryReceiptSource([
            ReceiptMessage(
              id: 'm1',
              from: from,
              subject: subject,
              body: body,
              receivedAt: DateTime.utc(2030, 3, 15, 8),
            ),
          ]);
          final svc = ReceiptService(
            db: db,
            source: source,
            analytics: _Sink(),
            now: () => DateTime.utc(2030, 3, 17, 10),
          );
          if (hooked) svc.wealthMail = (_) async => false;
          final r = await svc.scan();
          expect(r.upcoming, 0);
          expect(await svc.upcomingRenewals(), isEmpty);
        },
      );
    }
  });
}
