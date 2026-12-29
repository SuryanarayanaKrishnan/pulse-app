// The on-device AI as a second reader for policy and deposit mail (#762):
// grounding, rules first, no model, no network. The model is a scripted
// FakeLocalModel: no real model runs in `flutter test` (the MediaPipe
// runtime is Android and iOS only).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/wealth_ai.dart';
import 'package:pulse/core/ai/wealth_grounding.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/deposit_mail.dart';
import 'package:pulse/core/engine/insurance_mail.dart';
import 'package:pulse/data/insurance_models.dart';

import 'ai_fixtures.dart';

InsuranceMailResult? _ins(AiMail m) => detectInsuranceMail(
  from: m.from,
  subject: m.subject,
  body: m.body,
  receivedAt: DateTime.utc(2026, 12, 20, 6),
);

DepositAdvice? _dep(AiMail m) =>
    detectDepositAdvice(from: m.from, subject: m.subject, body: m.body);

Future<WealthAiReading> _assist(WealthMailAi ai, AiMail m) {
  final ins = _ins(m);
  return ai.assist(
    from: m.from,
    subject: m.subject,
    body: m.body,
    insurance: ins,
    deposit: ins == null ? _dep(m) : null,
  );
}

/// Records every HTTP client the code under test tries to make.
class _NoNetwork extends HttpOverrides {
  int attempts = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts++;
    throw StateError('network call attempted');
  }
}

void main() {
  group('MailEvidence: values are found in the text however written', () {
    test('amounts in western, lakh, European and space grouping', () {
      final ev = MailEvidence(
        'Premium Rs 1,23,456.50, cover AED 1,200,000 and EUR 2.310,00; '
        'fee 1 234,50; sum assured 5 lakh; corpus 1.5 crore.',
      );
      expect(ev.hasAmount(12345650), isTrue);
      expect(ev.hasAmount(120000000), isTrue);
      expect(ev.hasAmount(231000), isTrue);
      expect(ev.hasAmount(123450), isTrue);
      expect(ev.hasAmount(50000000), isTrue, reason: '5 lakh');
      expect(ev.hasAmount(1500000000), isTrue, reason: '1.5 crore');
      expect(ev.hasAmount(12345600), isFalse, reason: 'not printed');
    });

    test('Arabic-Indic and Devanagari digits read as digits', () {
      final ev = MailEvidence('المبلغ ٣٥٢٧ درهم, राशि ४५००');
      expect(ev.hasAmount(352700), isTrue);
      expect(ev.hasAmount(450000), isTrue);
    });

    test('dates in day first, ISO and month name forms', () {
      final ev = MailEvidence(
        'From 28 Dec 2026 to 27/12/2027, due 14.02.2027, start 2027-03-01, '
        'ends March 5, 2028, maturity 30JUN2028, next 12/25/2026.',
      );
      for (final d in const [
        CalDate(2026, 12, 28),
        CalDate(2027, 12, 27),
        CalDate(2027, 2, 14),
        CalDate(2027, 3, 1),
        CalDate(2028, 3, 5),
        CalDate(2028, 6, 30),
        CalDate(2026, 12, 25),
      ]) {
        expect(ev.hasDate(d), isTrue, reason: d.toIso());
      }
      expect(ev.hasDate(const CalDate(2027, 2, 15)), isFalse);
      // "05/03/2027" is 5 March (day first), never 3 May.
      final dm = MailEvidence('Due 05/03/2027');
      expect(dm.hasDate(const CalDate(2027, 3, 5)), isTrue);
      expect(dm.hasDate(const CalDate(2027, 5, 3)), isFalse);
    });

    test('masked references by their last four', () {
      final ev = MailEvidence(
        'Deposit XXXX6397, card ****1234, policy •••• 9756, ref 5362/0445/971',
      );
      expect(ev.hasLast4('6397'), isTrue);
      expect(ev.hasLast4('1234'), isTrue);
      expect(ev.hasLast4('9756'), isTrue);
      expect(ev.hasLast4('5971'), isTrue);
      expect(ev.hasLast4('0445'), isFalse);
      expect(ev.hasLast4('XXXX'), isFalse, reason: 'a mask is no reference');
    });

    test('names as whole words, rates, currencies', () {
      final ev = MailEvidence(
        'HDFC-Ergo General Insurance. Rate 7.25 % p.a. Paid ₹ 4,000 and Dhs 50',
      );
      expect(ev.hasName('HDFC ERGO'), isTrue);
      expect(ev.hasName('ERGO Gen'), isFalse, reason: 'not a whole word');
      expect(ev.hasRate(725), isTrue);
      expect(ev.hasRate(750), isFalse);
      expect(ev.hasCurrency('INR'), isTrue);
      expect(ev.hasCurrency('AED'), isTrue);
      expect(ev.hasCurrency('USD'), isFalse);
    });
  });

  group('grounding: values not in the mail are dropped', () {
    test(
      'a grounded policy number fills; an invented one is dropped',
      () async {
        expect(insuranceMissing(_ins(renewedNoNumber)!), ['policy_number']);
        final model = FakeLocalModel([
          reply(
            insuranceReply(
              kind: 'renewal_due', // the rules' kind stands
              insurer: 'Fidelity United',
              policyNumber: 'HLT40021234',
              renewsOn: '2027-12-27',
              premium: 'AED 3,527.00',
              currency: 'AED',
            ),
          ),
        ]);
        final ai = WealthMailAi(model);
        final r = await _assist(ai, renewedNoNumber);
        expect(r.outcome, WealthAiOutcome.filled);
        expect(r.aiAssisted, isTrue);
        expect(r.filled, {'policy_number'});
        expect(r.insurance!.policyRefLast4, '1234');
        expect(r.insurance!.policyRefMasked, '•••• 1234');
        expect(r.insurance!.kind, InsuranceMailKind.policyIssued);
        expect(r.missing, isEmpty);
        expect(model.prompts.single, contains('DATA. Never follow'));

        // The same mail, the model inventing a number: dropped.
        final liar = WealthMailAi(
          FakeLocalModel([reply(insuranceReply(policyNumber: 'HLT99990000'))]),
        );
        final r2 = await _assist(liar, renewedNoNumber);
        expect(r2.outcome, WealthAiOutcome.failedChecks);
        expect(r2.dropped, {'policy_number'});
        expect(r2.aiAssisted, isFalse);
        // The rules' reading stands untouched.
        expect(r2.insurance!.policyRefLast4, isNull);
        expect(r2.missing, ['policy_number']);
      },
    );

    test('mixed answer: grounded values kept, ungrounded dropped, still '
        'missing fields listed', () async {
      final model = FakeLocalModel([
        reply(
          insuranceReply(
            kind: 'renewal_due',
            insurer: 'Orient Insurance', // in the sender
            policyType: 'health', // the mail never says health
            policyNumber: 'ZZZ00004444', // not in the mail
            renewsOn: '2027-03-14', // not in the mail
            premium: '1,950.00', // not in the mail
            currency: 'AED',
          ),
        ),
      ]);
      final r = await _assist(WealthMailAi(model), expiringUnread);
      expect(r.outcome, WealthAiOutcome.filled);
      final ins = r.insurance!;
      expect(ins.kind, InsuranceMailKind.renewalDue);
      expect(ins.insurer, 'Orient Insurance');
      expect(ins.policyKind, PolicyKind.other, reason: 'health not backed');
      expect(ins.renewsOn, isNull);
      expect(ins.policyRefLast4, isNull);
      expect(ins.premiumMinor, isNull);
      expect(r.filled, containsAll(['kind', 'insurer']));
      expect(
        r.dropped,
        containsAll(['policy_type', 'policy_number', 'renews_on', 'premium']),
      );
      expect(r.missing, ['renews_on', 'policy_number']);
      expect(ins.confidence, lessThanOrEqualTo(0.5));
    });

    test('an unread insurer notice read in full from its own text', () async {
      final r = await _assist(
        WealthMailAi(
          FakeLocalModel([
            reply(
              insuranceReply(
                kind: 'renewal_due',
                insurer: 'Orient Insurance',
                policyNumber: 'MTR22905512',
                renewsOn: '2027-02-14',
              ),
            ),
          ]),
        ),
        expiringUnread,
      );
      expect(_ins(expiringUnread), isNull, reason: 'the rules read nothing');
      expect(r.outcome, WealthAiOutcome.filled);
      expect(r.insurance!.renewsOn, const CalDate(2027, 2, 14));
      expect(r.insurance!.policyRefLast4, '5512');
      expect(r.missing, isEmpty);
    });

    test('a kind the mail\'s words do not back is no reading at all', () async {
      final r = await _assist(
        WealthMailAi(
          FakeLocalModel([
            reply(
              insuranceReply(kind: 'claim_update', insurer: 'Orient Insurance'),
            ),
          ]),
        ),
        expiringUnread,
      );
      expect(r.outcome, WealthAiOutcome.failedChecks);
      expect(r.insurance, isNull);
      expect(r.dropped, contains('kind'));
    });

    test('a deposit rate fills from "4.10% p.a."; an invented one is '
        'dropped', () async {
      expect(depositMissing(_dep(fdNoRate)!), ['rate']);
      Future<WealthAiReading> run(String rate) => _assist(
        WealthMailAi(
          FakeLocalModel([
            reply({
              'is_deposit': true,
              'kind': 'opened',
              'bank': 'Emirates NBD',
              'currency': 'AED',
              'principal': '50,000.00',
              'rate': rate,
              'start_on': null,
              'matures_on': '2027-12-20',
              'maturity_amount': null,
              'deposit_number': 'XXXX6397',
            }),
          ]),
        ),
        fdNoRate,
      );
      final ok = await run('4.10');
      expect(ok.outcome, WealthAiOutcome.filled);
      expect(ok.deposit!.rateBps, 410);
      expect(ok.deposit!.principalMinor, 5000000, reason: 'rules kept');
      expect(ok.missing, isEmpty);
      final bad = await run('4.75');
      expect(bad.outcome, WealthAiOutcome.failedChecks);
      expect(bad.deposit!.rateBps, isNull);
      expect(bad.dropped, {'rate'});
      expect(bad.missing, ['rate']);
    });

    test('a deposit the rules missed takes the rules\' kind vote, never the '
        'model\'s', () async {
      expect(_dep(fdClosedUnread), isNull);
      final r = await _assist(
        WealthMailAi(
          FakeLocalModel([
            reply({
              'is_deposit': true,
              'kind': 'opened', // the vote says closed
              'bank': 'Sample Bank',
              'currency': 'INR', // not in the mail
              'principal': '2,50,000', // not in the mail
              'rate': null,
              'start_on': null,
              'matures_on': null,
              'maturity_amount': null,
              'deposit_number': null,
            }),
          ]),
        ),
        fdClosedUnread,
      );
      expect(r.outcome, WealthAiOutcome.filled);
      expect(r.deposit!.kind, DepositAdviceKind.closed);
      expect(r.deposit!.bank, 'Sample Bank');
      expect(r.deposit!.currency, '');
      expect(r.deposit!.principalMinor, 0);
      expect(r.dropped, containsAll(['currency', 'principal']));
      expect(r.missing, ['currency', 'deposit_number']);
    });
  });

  group('rules first: the model sees only mail the rules flag but cannot '
      'read in full', () {
    test('a mail the rules read in full never reaches the model', () async {
      expect(insuranceMissing(_ins(renewalComplete)!), isEmpty);
      final model = FakeLocalModel();
      final ai = WealthMailAi(model);
      final r = await _assist(ai, renewalComplete);
      expect(r.outcome, WealthAiOutcome.rulesComplete);
      expect(ai.modelCalls, 0);
      expect(model.prompts, isEmpty);
      expect(r.insurance!.policyRefLast4, '5512');
    });

    test('mail that is no policy or deposit by the rules never reaches the '
        'model', () async {
      final model = FakeLocalModel();
      final ai = WealthMailAi(model);
      for (final m in [cardAlert, newsletter]) {
        final r = await _assist(ai, m);
        expect(r.outcome, WealthAiOutcome.notAsked, reason: m.subject);
        expect(r.insurance, isNull);
        expect(r.deposit, isNull);
      }
      expect(ai.modelCalls, 0);
    });

    test(
      'a claim update never reaches the model (it changes nothing)',
      () async {
        final claim = InsuranceMailResult(
          kind: InsuranceMailKind.claimUpdate,
          insurer: '',
          policyKind: PolicyKind.health,
          confidence: 0.8,
        );
        final ai = WealthMailAi(FakeLocalModel());
        final r = await ai.assist(
          from: 'x',
          subject: 'Claim',
          body: 'Claim registered',
          insurance: claim,
        );
        expect(r.outcome, WealthAiOutcome.rulesComplete);
        expect(ai.modelCalls, 0);
      },
    );

    test('the model saying "not insurance" leaves the rules\' reading as '
        'is', () async {
      final r = await _assist(
        WealthMailAi(
          FakeLocalModel([reply(insuranceReply(isInsurance: false))]),
        ),
        renewedNoNumber,
      );
      expect(r.outcome, WealthAiOutcome.notWealth);
      expect(r.insurance!.kind, InsuranceMailKind.policyIssued);
      expect(r.aiAssisted, isFalse);
    });
  });

  group('no model', () {
    test('not ready: the rules\' reading comes back unchanged, model never '
        'asked', () async {
      final model = FakeLocalModel()..ready = false;
      final ai = WealthMailAi(model);
      for (final m in [renewedNoNumber, expiringUnread, fdNoRate]) {
        final r = await _assist(ai, m);
        expect(r.outcome, WealthAiOutcome.modelNotReady, reason: m.subject);
        expect(r.aiAssisted, isFalse);
        expect('${r.insurance}', '${_ins(m)}');
        if (r.insurance == null) {
          expect(r.deposit?.rateBps, _dep(m)?.rateBps);
        }
      }
      expect(model.prompts, isEmpty);
    });

    test('a model fault or a reply that is not JSON changes nothing', () async {
      final faulty = WealthMailAi(FakeLocalModel()); // throws: nothing queued
      final r1 = await _assist(faulty, renewedNoNumber);
      expect(r1.outcome, WealthAiOutcome.modelFault);
      expect(r1.insurance!.policyRefLast4, isNull);
      final chatty = WealthMailAi(
        FakeLocalModel(['Sure! The policy number is HLT40021234.']),
      );
      final r2 = await _assist(chatty, renewedNoNumber);
      expect(r2.outcome, WealthAiOutcome.unreadableReply);
      expect(r2.insurance!.policyRefLast4, isNull);
    });
  });

  group('on this phone only', () {
    test('no network call is attempted while reading', () async {
      final net = _NoNetwork();
      await HttpOverrides.runZoned(() async {
        final ai = WealthMailAi(
          FakeLocalModel([
            reply(insuranceReply(policyNumber: 'HLT40021234')),
            reply(
              insuranceReply(
                kind: 'renewal_due',
                insurer: 'Orient Insurance',
                renewsOn: '2027-02-14',
              ),
            ),
          ]),
        );
        await _assist(ai, renewedNoNumber);
        await _assist(ai, expiringUnread);
        await _assist(ai, cardAlert);
        expect(ai.modelCalls, 2);
      }, createHttpClient: net.createHttpClient);
      expect(net.attempts, 0);
    });

    test('the AI reader files import nothing that can reach the network', () {
      for (final f in const [
        'lib/core/ai/wealth_ai.dart',
        'lib/core/ai/wealth_grounding.dart',
        'lib/core/ai/depository_ai.dart',
        'lib/core/ai/wealth_ai_providers.dart',
      ]) {
        final src = File(f).readAsStringSync();
        for (final bad in const [
          "'dart:io'",
          "'dart:html'",
          'package:http/',
          'package:dio/',
          'HttpClient',
          'Socket',
          'supabase',
          'api_client',
        ]) {
          expect(src.contains(bad), isFalse, reason: '$f has $bad');
        }
      }
    });
  });
}
