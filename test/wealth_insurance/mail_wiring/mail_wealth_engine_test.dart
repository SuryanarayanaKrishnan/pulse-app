import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/insurance_mail.dart';
import 'package:pulse/core/engine/mail_wealth.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/mail_suggestions.dart';
import 'package:pulse/data/local/receipt_service.dart';

import 'mail_fixtures.dart';

InsuranceMailResult _ins(TestMail m) => detectInsuranceMail(
  from: m.from,
  subject: m.subject,
  body: m.body,
  receivedAt: DateTime.utc(2026, 12, 20, 6),
)!;

DepositAdvice _dep(TestMail m) =>
    detectDepositAdvice(from: m.from, subject: m.subject, body: m.body)!;

const _received = CalDate(2026, 12, 20);

InsurancePolicy _policy({
  String id = 'p1',
  String insurer = 'Fidelity United',
  String number = 'HLT40021234',
  CalDate? renews = const CalDate(2026, 12, 28),
  PolicyKind kind = PolicyKind.health,
  Map<String, Object?> details = const {},
}) => InsurancePolicy(
  id: id,
  kind: kind,
  insurer: insurer,
  policyNumber: number,
  renewsOn: renews,
  details: details,
);

ManualHolding _fd(String id, {int principal = 10000000, CalDate? matures}) =>
    ManualHolding(
      id: id,
      kind: DepositMeta.kind,
      name: 'Emirates NBD',
      currency: 'AED',
      meta: DepositMeta(
        bank: 'Emirates NBD',
        principalMinor: principal,
        rateBps: 425,
        startOn: const CalDate(2026, 12, 15),
        maturesOn: matures ?? const CalDate(2027, 12, 15),
      ).toJson(),
    );

void main() {
  group('the fixtures read as intended', () {
    test('insurance mails', () {
      final r = _ins(renewalMail);
      expect(r.kind, InsuranceMailKind.policyIssued);
      expect(r.renewsOn, const CalDate(2027, 12, 27));
      expect(r.policyRefLast4, '1234');
      final n = _ins(newPolicyMail);
      expect(n.insurer, 'Watania');
      expect(n.policyKind, PolicyKind.motor);
      expect(n.renewsOn, const CalDate(2027, 8, 18));
      final p = _ins(premiumMail);
      expect(p.kind, InsuranceMailKind.premiumPaid);
      expect(p.premiumMinor, 119900);
    });

    test('the deposit advice', () {
      final a = _dep(fdOpenedMail);
      expect(a.kind, DepositAdviceKind.opened);
      expect(a.principalMinor, 10000000);
      expect(a.matchKey, 'emirates nbd|4184');
    });

    test('the receipt search finds every one of them', () {
      final q = gmailReceiptQuery(DateTime(2026, 12, 1));
      for (final m in [renewalMail, newPolicyMail, premiumMail, fdOpenedMail]) {
        final words = m.subject
            .toLowerCase()
            .split(RegExp('[^a-z0-9]+'))
            .where((w) => q.contains('subject:$w'));
        expect(words, isNotEmpty, reason: m.subject);
      }
      expect(receiptQueryVersion, greaterThanOrEqualTo(5));
    });

    test('none of them is ever a spend', () {
      for (final m in [renewalMail, newPolicyMail, premiumMail, fdOpenedMail]) {
        expect(
          ReceiptService.isWealthMail(
            ReceiptMessage(
              id: 'x',
              from: m.from,
              subject: m.subject,
              body: m.body,
              receivedAt: DateTime.utc(2026, 12, 20),
            ),
          ),
          isTrue,
          reason: m.subject,
        );
      }
    });
  });

  group('planInsuranceMail', () {
    test(
      'a grace notice for a policy Pulse does not know keeps the due date',
      () {
        InsuranceMailResult grace(CalDate? end) => InsuranceMailResult(
          kind: InsuranceMailKind.renewalDue,
          insurer: 'Sample Life',
          policyKind: PolicyKind.lifeTerm,
          confidence: 0.9,
          renewsOn: const CalDate(2026, 12, 1),
          graceEndsOn: end,
          premiumMinor: 1200000,
          currency: 'INR',
          policyRefLast4: '4321',
        );
        const received = CalDate(2026, 12, 10);
        final open = planInsuranceMail(
          grace(const CalDate(2026, 12, 31)),
          const [],
          received: received,
        ) as PolicySuggestion;
        expect(open.prefill.renewsOn, const CalDate(2026, 12, 1));
        final gone = planInsuranceMail(
          grace(const CalDate(2026, 12, 5)),
          const [],
          received: received,
        ) as PolicySuggestion;
        expect(gone.prefill.renewsOn, isNull);
      },
    );

    test('a later date on the matched policy moves its renewal', () {
      final a = planInsuranceMail(_ins(renewalMail), [
        _policy(),
      ], received: _received);
      expect(a, isA<PolicyRenewalUpdate>());
      final u = a as PolicyRenewalUpdate;
      expect(u.from, const CalDate(2026, 12, 28));
      expect(u.to, const CalDate(2027, 12, 27));
    });

    test('a date that is not later changes nothing', () {
      final a = planInsuranceMail(_ins(renewalMail), [
        _policy(renews: const CalDate(2027, 12, 27)),
      ], received: _received);
      expect(a, isA<NoInsuranceAction>());
    });

    test('another insurer with the same last four is not a match', () {
      final a = planInsuranceMail(_ins(renewalMail), [
        _policy(insurer: 'Orient Insurance'),
      ], received: _received);
      expect(a, isA<PolicySuggestion>());
    });

    test('two policies that fit are not guessed between', () {
      final a = planInsuranceMail(_ins(renewalMail), [
        _policy(),
        _policy(id: 'p2'),
      ], received: _received);
      expect(a, isA<NoInsuranceAction>());
    });

    test('a savings plan date is never moved', () {
      final a = planInsuranceMail(_ins(renewalMail), [
        _policy(kind: PolicyKind.lifeSavings),
      ], received: _received);
      expect(a, isA<NoInsuranceAction>());
    });

    test('an unknown policy becomes a prefilled suggestion', () {
      final a = planInsuranceMail(_ins(newPolicyMail), [
        _policy(),
      ], received: _received);
      final s = a as PolicySuggestion;
      expect(s.prefill.id, isEmpty);
      expect(s.prefill.insurer, 'Watania');
      expect(s.prefill.kind, PolicyKind.motor);
      expect(s.prefill.renewsOn, const CalDate(2027, 8, 18));
      expect(s.prefill.premiumMinor, 290129);
      expect(s.prefill.sumInsuredMinor, 9000000);
      expect(s.prefill.details[mailRefDetailKey], '0777');
      expect(policyKindWord(s.prefill.kind), 'motor');
    });

    test('a policy added from mail is matched by its mail reference', () {
      final a = planInsuranceMail(_ins(newPolicyMail), [
        _policy(
          insurer: 'Watania',
          number: '',
          renews: const CalDate(2026, 8, 18),
          kind: PolicyKind.motor,
          details: const {mailRefDetailKey: '0777'},
        ),
      ], received: _received);
      expect(a, isA<PolicyRenewalUpdate>());
    });

    test('a premium receipt on a matched policy only links', () {
      final a = planInsuranceMail(_ins(premiumMail), [
        _policy(insurer: 'ADNIC', number: 'HLT-5986767'),
      ], received: _received);
      final r = a as PremiumReceipt;
      expect(r.amountMinor, 119900);
      expect(r.paidOn, _received);
    });

    test('policyLast4 reads the typed number before the mail reference', () {
      expect(policyLast4(_policy(number: 'AB 12-34 5678')), '5678');
      expect(
        policyLast4(
          _policy(number: '', details: const {mailRefDetailKey: '0777'}),
        ),
        '0777',
      );
      expect(policyLast4(_policy(number: '')), isNull);
    });
  });

  group('planDepositAdvice', () {
    test('a new deposit becomes a complete suggestion', () {
      final a = planDepositAdvice(
        _dep(fdOpenedMail),
        const [],
        const {},
        received: _received,
      );
      final s = a as DepositSuggestion;
      expect(s.complete, isTrue);
      expect(s.currency, 'AED');
      expect(s.meta.principalMinor, 10000000);
      expect(s.meta.rateBps, 425);
      expect(s.meta.maturesOn, const CalDate(2027, 12, 15));
      expect(s.matchKey, 'emirates nbd|4184');
    });

    test('a notice that a deposit will roll over never offers a new one', () {
      const notice = DepositAdvice(
        kind: DepositAdviceKind.renewed,
        bank: 'Sample Bank',
        country: 'AE',
        currency: 'AED',
        principalMinor: 5000000,
        maturesOn: CalDate(2026, 12, 30),
        last4: '9911',
        renewalNotice: true,
      );
      expect(notice.canAddHolding, isFalse);
      final a = planDepositAdvice(
        notice,
        const [],
        const {},
        received: _received,
      );
      expect(a, isA<NoDepositAction>());
    });

    test('a deposit already saved is not suggested again', () {
      final a = planDepositAdvice(
        _dep(fdOpenedMail),
        [_fd('h1')],
        const {},
        received: _received,
      );
      expect(a, isA<NoDepositAction>());
    });

    test('a maturity advice offers to close the matched deposit', () {
      final opened = _dep(fdOpenedMail);
      final matured = DepositAdvice(
        kind: DepositAdviceKind.matured,
        bank: opened.bank,
        country: 'AE',
        currency: 'AED',
        principalMinor: 9000000,
        maturityAmountMinor: 9400000,
        last4: '4184',
      );
      final a = planDepositAdvice(
        matured,
        [_fd('h1'), _fd('h2', principal: 5000000)],
        {'emirates nbd|4184': 'h2'},
        received: _received,
      );
      expect((a as DepositCloseOffer).holding.id, 'h2');
    });

    test('a renewal rolls the matched deposit to its new term', () {
      final renewed = DepositAdvice(
        kind: DepositAdviceKind.renewed,
        bank: 'Emirates NBD',
        country: 'AE',
        currency: 'AED',
        principalMinor: 10425000,
        rateBps: 400,
        startOn: const CalDate(2027, 12, 15),
        maturesOn: const CalDate(2028, 12, 15),
        last4: '4184',
      );
      final a = planDepositAdvice(
        renewed,
        [_fd('h1')],
        const {},
        received: _received,
      );
      final u = a as DepositRenewalUpdate;
      expect(u.holding.id, 'h1');
      expect(u.meta.maturesOn, const CalDate(2028, 12, 15));
      expect(u.meta.principalMinor, 10425000);
    });
  });

  group('MailSuggestionStore', () {
    MailSuggestion s(String id, {MailSuggestionKind? kind, CalDate? seen}) =>
        MailSuggestion(
          id: id,
          kind: kind ?? MailSuggestionKind.addPolicy,
          title: 't',
          detail: 'd',
          date: const CalDate(2027, 1, 1),
          seenOn: seen ?? _received,
        );

    test('a resolved suggestion never comes back', () async {
      final store = MailSuggestionStore(MemoryMailSuggestionKv());
      expect(await store.add(s('a')), isTrue);
      expect(await store.add(s('a')), isTrue, reason: 'refreshed, not doubled');
      expect(await store.all(today: _received), hasLength(1));
      await store.resolve('a');
      expect(await store.all(today: _received), isEmpty);
      expect(await store.add(s('a')), isFalse);
    });

    test('notes go a month after they were read; asks stay', () async {
      final store = MailSuggestionStore(MemoryMailSuggestionKv());
      await store.add(s('ask'));
      await store.add(s('note', kind: MailSuggestionKind.policyRenewed));
      expect((await store.all(today: _received)).map((x) => x.id), [
        'ask',
        'note',
      ]);
      final later = (await store.all(today: _received.addDays(40)))
          .map((x) => x.id);
      expect(later, ['ask']);
    });
  });
}
