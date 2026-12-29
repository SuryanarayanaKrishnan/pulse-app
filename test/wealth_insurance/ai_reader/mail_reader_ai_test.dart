// The mail reader with the on-device AI as its second reader (#762): what
// the AI helped read is offered, never saved; with no model, on the free
// plan or with the wealth readers switched off, nothing changes.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/ai/ai_providers.dart' show aiLocalModelProvider;
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/wealth_ai.dart';
import 'package:pulse/core/ai/wealth_ai_providers.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/insurance_service.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/mail_suggestions.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/providers.dart' show wealthReadersOnProvider;
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/mail_wealth.dart';

import 'ai_fixtures.dart';

final _now = DateTime.utc(2026, 12, 20, 6);
const _today = CalDate(2026, 12, 20);

class _Rig {
  _Rig({LocalModel? model, bool plus = true}) {
    reader = MailWealthReader(
      insurance: insurance,
      deposits: deposits,
      premiums: () async => null,
      store: store,
      ai: model == null ? null : WealthMailAi(model),
      plan: () => plus ? MailAccess.plus : MailAccess.free,
      clock: () => _now,
    );
  }

  final reminders = RecordingReminders();
  late final insurance = InsuranceService(
    store: MemoryInsuranceStore(),
    reminders: reminders,
    clock: () => _now,
  );
  late final deposits = DepositService(
    store: MemoryHoldingStore(),
    reminders: reminders,
    clock: () => _now,
  );
  final store = MailSuggestionStore(MemoryMailSuggestionKv());
  late final MailWealthReader reader;

  Future<bool> read(AiMail m) => reader.read(
    ReceiptMessage(
      id: m.subject,
      from: m.from,
      subject: m.subject,
      body: m.body,
      receivedAt: _now,
    ),
  );

  Future<List<MailSuggestion>> suggestions() => store.all(today: _today);
}

const _fidelity = InsurancePolicy(
  id: '',
  kind: PolicyKind.health,
  insurer: 'Fidelity United',
  policyNumber: 'HLT40021234',
  renewsOn: CalDate(2026, 12, 28),
  premiumMinor: 352700,
);

String _numberReply() => reply(insuranceReply(policyNumber: 'HLT40021234'));

/// A renewal advice the rules read without its rate.
const _fdRenewedNoRate = AiMail(
  'Emirates NBD <noreply@emiratesnbd.com>',
  'Fixed deposit renewal advice',
  'Dear Customer, your fixed deposit XXXX6397 has been renewed today. '
      'Your deposit of AED 50,000.00 earns 4.10% p.a. until 20/12/2028. '
      'This is a system generated mail.',
);

void main() {
  group('what the AI helped read is offered, never saved', () {
    test('a renewal of a saved policy asks before its date moves', () async {
      final rig = _Rig(model: FakeLocalModel([_numberReply()]));
      final saved = await rig.insurance.savePolicy(_fidelity);
      final before = Map.of(rig.reminders.scheduled);

      expect(await rig.read(renewedNoNumber), isTrue);
      expect(rig.reader.lastAi!.outcome, WealthAiOutcome.filled);

      final p = (await rig.insurance.policies()).single;
      expect(p.renewsOn, const CalDate(2026, 12, 28), reason: 'not moved');
      expect(rig.reminders.scheduled, before, reason: 'no reminder moved');
      final s = (await rig.suggestions()).single;
      expect(s.kind, MailSuggestionKind.checkMail);
      expect(s.kind.isNote, isFalse, reason: 'it waits for an answer');
      expect(s.refId, saved.id);
      expect(s.title, 'Update Fidelity United health renewal date?');
      expect(s.detail, contains('27 Dec 2027'));
      expect(s.detail, contains(aiReadNote));
      expect(s.data['renewsOn'], '2027-12-27');
    });

    test('rules alone leave the same mail untied (no policy number)', () async {
      final rig = _Rig();
      await rig.insurance.savePolicy(_fidelity);
      expect(await rig.read(renewedNoNumber), isTrue);
      expect(await rig.suggestions(), isEmpty);
      expect(
        (await rig.insurance.policies()).single.renewsOn,
        const CalDate(2026, 12, 28),
      );
    });

    test('a partial reading asks the person to fill what is missing', () async {
      // The model's renewal date and number are not in the mail: dropped.
      final rig = _Rig(
        model: FakeLocalModel([
          reply(
            insuranceReply(
              kind: 'renewal_due',
              insurer: 'Orient Insurance',
              policyNumber: 'ZZZ00004444',
              renewsOn: '2027-03-14',
            ),
          ),
        ]),
      );
      expect(await rig.read(expiringUnread), isTrue);
      expect(rig.reader.lastAi!.missing, ['renews_on', 'policy_number']);
      expect(await rig.insurance.policies(), isEmpty, reason: 'never saved');
      final s = (await rig.suggestions()).single;
      expect(s.kind, MailSuggestionKind.addPolicy);
      expect(s.title, 'Add your policy from Orient Insurance?');
      expect(
        s.detail,
        'Found in your mail, without the renewal date and the policy number. '
        'Add it when you check the rest.',
      );
      expect(s.data['ai'], isTrue);
      expect(s.data['missing'], ['renews_on', 'policy_number']);
      final prefill = policyFromSuggestion(s);
      expect(prefill.id, isEmpty, reason: 'saving adds it, after the person');
      expect(prefill.insurer, 'Orient Insurance');
      expect(prefill.renewsOn, isNull);
    });

    test(
      'a full reading of an unread notice is still only a suggestion',
      () async {
        final rig = _Rig(
          model: FakeLocalModel([
            reply(
              insuranceReply(
                kind: 'renewal_due',
                insurer: 'Orient Insurance',
                policyNumber: 'MTR22905512',
                renewsOn: '2027-02-14',
              ),
            ),
          ]),
        );
        expect(await rig.read(expiringUnread), isTrue);
        expect(await rig.insurance.policies(), isEmpty);
        final s = (await rig.suggestions()).single;
        expect(s.kind, MailSuggestionKind.addPolicy);
        expect(s.id, 'policy|orient insurance|5512');
        expect(s.detail, 'Renews 14 Feb 2027. $aiReadNote');
        expect(policyFromSuggestion(s).renewsOn, const CalDate(2027, 2, 14));
      },
    );

    test('a deposit the AI completed is offered with the AI note', () async {
      final rig = _Rig(
        model: FakeLocalModel([
          reply({'is_deposit': true, 'rate': '4.10'}),
        ]),
      );
      expect(await rig.read(fdNoRate), isTrue);
      expect(await rig.deposits.deposits(), isEmpty, reason: 'never saved');
      final s = (await rig.suggestions()).single;
      expect(s.kind, MailSuggestionKind.addDeposit);
      expect(s.detail, contains('at 4.1%'));
      expect(s.detail, endsWith(aiReadNote));
      expect(depositFromSuggestion(s)!.$1.rateBps, 410);
      expect(s.data['ai'], isTrue);
    });

    test('a renewal of a saved deposit asks before it rolls over', () async {
      final rig = _Rig(
        model: FakeLocalModel([
          reply({'is_deposit': true, 'rate': '4.10'}),
        ]),
      );
      final held = await rig.deposits.save(
        meta: const DepositMeta(
          bank: 'Emirates NBD',
          principalMinor: 5000000,
          rateBps: 400,
          startOn: CalDate(2026, 12, 20),
          maturesOn: CalDate(2027, 12, 20),
        ),
        currency: 'AED',
      );
      expect(await rig.read(_fdRenewedNoRate), isTrue);
      final v = (await rig.deposits.deposits()).single;
      expect(v.meta.maturesOn, const CalDate(2027, 12, 20), reason: 'unmoved');
      expect(v.meta.rateBps, 400);
      final s = (await rig.suggestions()).single;
      expect(s.kind, MailSuggestionKind.checkMail);
      expect(s.refId, held.id);
      expect(s.data['target'], 'deposit');
      expect(
        depositFromSuggestion(s)!.$1.maturesOn,
        const CalDate(2028, 12, 20),
      );
      expect(depositFromSuggestion(s)!.$1.rateBps, 410);
    });
  });

  group('nothing changes without the AI', () {
    Future<List<String>> run(LocalModel? model, AiMail m) async {
      final rig = _Rig(model: model);
      await rig.insurance.savePolicy(_fidelity);
      await rig.read(m);
      return [
        for (final s in await rig.suggestions())
          '${s.kind.name}|${s.id}|${s.title}|${s.detail}',
      ];
    }

    test('no model ready: the same suggestions as rules alone', () async {
      for (final m in [
        renewedNoNumber,
        expiringUnread,
        fdNoRate,
        renewalComplete,
        fdClosedUnread,
        cardAlert,
      ]) {
        final off = FakeLocalModel()..ready = false;
        expect(await run(off, m), await run(null, m), reason: m.subject);
        expect(off.prompts, isEmpty);
      }
    });

    test('the rules\' verdict on whether it is wealth mail stands when the '
        'AI is not ready', () async {
      for (final m in [expiringUnread, fdClosedUnread, cardAlert]) {
        final a = _Rig(model: FakeLocalModel()..ready = false);
        final b = _Rig();
        expect(await a.read(m), await b.read(m), reason: m.subject);
      }
    });

    test('on the free plan the model is never asked', () async {
      final model = FakeLocalModel([_numberReply()]);
      final rig = _Rig(model: model, plus: false);
      expect(await rig.read(renewedNoNumber), isTrue);
      expect(model.prompts, isEmpty);
      expect(await rig.suggestions(), isEmpty);
    });
  });

  group('the switch', () {
    test('wealth readers off: no second reader at all', () {
      final model = FakeLocalModel();
      final off = ProviderContainer(
        overrides: [
          wealthReadersOnProvider.overrideWithValue(false),
          aiLocalModelProvider.overrideWithValue(model),
        ],
      );
      addTearDown(off.dispose);
      expect(off.read(wealthAiModelProvider), isNull);
      expect(off.read(wealthMailAiProvider), isNull);

      final on = ProviderContainer(
        overrides: [
          wealthReadersOnProvider.overrideWithValue(true),
          aiLocalModelProvider.overrideWithValue(model),
        ],
      );
      addTearDown(on.dispose);
      expect(on.read(wealthMailAiProvider)!.model, same(model));
    });

    test('the app\'s own model is the gated one (off when the AI is off)', () {
      final c = ProviderContainer(
        overrides: [wealthReadersOnProvider.overrideWithValue(true)],
      );
      addTearDown(c.dispose);
      // No override: the real gated model, which is not ready in tests
      // (no runtime, no model downloaded).
      expect(
        c.read(wealthAiModelProvider).runtimeType.toString(),
        'GatedLocalModel',
      );
    });
  });
}
