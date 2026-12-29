// The on-device AI second reader end to end through the real app (#762):
// Gmail faked at its API, the receipt scan and the mail reader the app's
// own, the model scripted. What the AI helped read shows under Upcoming on
// the Wealth tab as something to check, and nothing is saved until the
// person saves it in the sheet.

import 'dart:convert';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/wealth_ai_providers.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/gmail_receipt_source.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/wealth/mail_wealth.dart' show aiReadNote;

import '../../qa/harness.dart';
import '../gmail_plans/plan_support.dart';
import '../journeys/journey_kit.dart';
import 'ai_fixtures.dart';

String _b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');

/// One Gmail mailbox faked at the API. The bank search (it names its
/// senders) finds mail from those senders; the receipt search finds mail
/// whose subject has one of the words it asks for. Both honour `after:`.
class _Mailbox implements GmailReader {
  final messages = <String, Map<String, Object?>>{};
  final read = <String>[];
  var receiptSearches = 0;
  var searches = 0;

  void add(String id, AiMail m, DateTime at) => messages[id] = {
    'id': id,
    'internalDate': '${at.millisecondsSinceEpoch}',
    'payload': {
      'mimeType': m.body.startsWith('<html') ? 'text/html' : 'text/plain',
      'headers': [
        {'name': 'From', 'value': m.from},
        {'name': 'Subject', 'value': m.subject},
      ],
      'body': {'data': _b64(m.body)},
    },
  };

  static String _header(Map<String, Object?> m, String name) {
    final hs = (m['payload']! as Map)['headers'] as List;
    return '${hs.firstWhere((h) => (h as Map)['name'] == name)['value']}';
  }

  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    final receipt = query.startsWith('((');
    searches++;
    if (receipt) receiptSearches++;
    final after = RegExp(r'after:(\d{4})/(\d{2})/(\d{2})').firstMatch(query)!;
    final since = DateTime.utc(
      int.parse(after[1]!),
      int.parse(after[2]!),
      int.parse(after[3]!),
    );
    final hits = [
      for (final m in messages.values)
        if (!DateTime.fromMillisecondsSinceEpoch(
              int.parse('${m['internalDate']}'),
              isUtc: true,
            ).isBefore(since) &&
            (receipt
                ? _header(m, 'Subject')
                      .toLowerCase()
                      .split(RegExp('[^a-z0-9]+'))
                      .any((w) => w.isNotEmpty && query.contains('subject:$w'))
                : query.contains(
                    'from:${_header(m, 'From').split('@').last.replaceAll('>', '')}',
                  )))
          m['id']! as String,
    ];
    return GmailPage(hits, null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async {
    read.add(id);
    return messages[id]!;
  }
}

const _conn = EmailConnection(
  id: 'c1',
  email: 'me@example.com',
  status: 'active',
);

List<Override> _mail(_Mailbox box, {required bool plus}) {
  final access = GmailAccess(
    token: 't',
    email: _conn.email,
    expiresAt: journeyNow.add(const Duration(days: 30)),
  );
  return [
    entitlementServiceProvider.overrideWithValue(
      FixedEntitlementService(plus ? Plan.plus : Plan.free),
    ),
    emailConnectionsProvider.overrideWith((ref) async => const [_conn]),
    gmailFillServiceProvider.overrideWith(
      (ref) => GmailFillService(
        db: ref.watch(localDatabaseProvider)!,
        pipeline: ref.watch(ingestPipelineProvider)!,
        access: (id) async => access,
        readerFor: (t) => box,
      ),
    ),
    receiptSourceProvider.overrideWith(
      (ref) => GmailBackedReceiptSource(
        connections: () async => const [_conn],
        access: (id) async => access,
        readerFor: (t) => box,
      ),
    ),
  ];
}

/// Opens the app at /wealth with [box] as the connected Gmail.
Future<void> _journey(
  WidgetTester tester,
  _Mailbox box,
  Future<void> Function(Journey j) body, {
  required LocalModel model,
  bool plus = true,
  bool readersOn = true,
}) async {
  addTearDown(() => MailGate.current = MailAccess.free);
  final j = await Journey.open(
    tester,
    overrides: [
      ..._mail(box, plus: plus),
      if (!readersOn) wealthReadersOnProvider.overrideWithValue(false),
      // The on-device model, scripted: the app's own model is not ready in
      // tests (the MediaPipe runtime is Android and iOS only).
      if (readersOn) wealthAiModelProvider.overrideWithValue(model),
    ],
  );
  await qaGuard(j.app, () async {
    await body(j);
    expect(j.errors(), isEmpty);
  });
  await shutDown(tester);
}

/// Reads the mailbox the way the app does after Gmail is connected. The app
/// may already be reading it (it reads on open), so this waits until a read
/// of its own has gone through.
Future<void> _scan(Journey j, _Mailbox box) async {
  final c = j.app.container;
  final before = box.searches;
  for (var i = 0; i < 20 && box.searches == before; i++) {
    await j.app.real(() async {
      await c.read(entitlementProvider.notifier).loaded();
      await c
          .read(gmailFillProvider.notifier)
          .start(force: true)
          .timeout(const Duration(seconds: 30));
    });
    await j.settle(2);
    if (box.searches == before) {
      await j.app.real(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    }
  }
  expect(box.searches, greaterThan(before), reason: 'the mailbox was read');
  await j.settle();
}

DateTime _daysAgo(int d) => journeyNow.subtract(Duration(days: d));

Future<InsurancePolicy> _seedPolicy(Journey j, InsurancePolicy p) => j.app.real(
  () => j.app.container.read(insuranceServiceProvider).savePolicy(p),
);

Future<List<InsurancePolicy>> _policies(Journey j) =>
    j.app.real(() => j.app.container.read(insuranceServiceProvider).policies());

String _numberReply() => reply(insuranceReply(policyNumber: 'HLT40021234'));

void main() {
  testWidgets('a renewal the AI tied to a saved policy asks, and the date '
      'moves only when the person saves', (tester) async {
    final box = _Mailbox();
    final model = FakeLocalModel([for (var i = 0; i < 4; i++) _numberReply()]);
    await _journey(tester, box, model: model, (j) async {
      final p = await _seedPolicy(
        j,
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.health,
          insurer: 'Fidelity United',
          policyNumber: 'HLT40021234',
          renewsOn: CalDate(2026, 12, 28),
          premiumMinor: 352700,
        ),
      );
      box.add('r1', renewedNoNumber, _daysAgo(2));
      await _scan(j, box);
      expect(model.prompts, isNotEmpty, reason: 'the AI was asked');
      expect(
        (await _policies(j)).single.renewsOn,
        const CalDate(2026, 12, 28),
        reason: 'never moved by itself',
      );

      final list = await j.upcomingOnWealth();
      final row = find.descendant(
        of: list,
        matching: find.text('Update Fidelity United health renewal date?'),
      );
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: list, matching: find.textContaining(aiReadNote)),
        findsOneWidget,
      );
      await j.tap(row);
      await j.tapKey('policy-save');

      final saved = (await _policies(j)).single;
      expect(saved.id, p.id, reason: 'the same policy, updated');
      expect(saved.renewsOn, const CalDate(2027, 12, 27));
      await j.upcomingOnWealth();
      expect(
        find.text('Update Fidelity United health renewal date?'),
        findsNothing,
      );
    });
  });

  testWidgets('a partial AI reading asks for what is missing and saves '
      'nothing', (tester) async {
    final box = _Mailbox();
    final partial = reply(
      insuranceReply(
        kind: 'renewal_due',
        insurer: 'Orient Insurance',
        renewsOn: '2031-01-01', // not in the mail: dropped
      ),
    );
    final model = FakeLocalModel([for (var i = 0; i < 4; i++) partial]);
    await _journey(tester, box, model: model, (j) async {
      box.add('e1', expiringUnread, _daysAgo(1));
      await _scan(j, box);
      expect(await _policies(j), isEmpty);
      final list = await j.upcomingOnWealth();
      expect(
        find.descendant(
          of: list,
          matching: find.text('Add your policy from Orient Insurance?'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: list,
          matching: find.textContaining(
            'without the renewal date and the policy number',
          ),
        ),
        findsOneWidget,
      );
      // Dismissed, it never comes back.
      await j.tap(find.byTooltip('Not now'));
      await _scan(j, box);
      await j.upcomingOnWealth();
      expect(find.text('Add your policy from Orient Insurance?'), findsNothing);
      expect(await _policies(j), isEmpty);
    });
  });

  testWidgets('wealth readers off: the AI is never asked', (tester) async {
    final box = _Mailbox();
    final model = FakeLocalModel([_numberReply()]);
    await _journey(tester, box, model: model, readersOn: false, (j) async {
      box.add('e1', expiringUnread, _daysAgo(1));
      await _scan(j, box);
      expect(model.prompts, isEmpty);
      await j.upcomingOnWealth();
      expect(find.text('Add your policy from Orient Insurance?'), findsNothing);
    });
  });
}
