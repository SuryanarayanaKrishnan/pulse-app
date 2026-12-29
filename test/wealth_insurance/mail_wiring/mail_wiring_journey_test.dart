import 'dart:convert';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/entitlement/entitlement.dart';
import 'package:pulse/core/entitlement/mail_access.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/gmail_receipt_source.dart';
import 'package:pulse/data/premium_service.dart' show linkedPremiumIds;
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/insurance/policy_detail_screen.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/mail_wealth.dart';

import '../../qa/harness.dart';
import '../gmail_plans/plan_support.dart';
import '../journeys/journey_kit.dart';
import 'mail_fixtures.dart';

/// Policy and deposit mail, end to end through the real app (#554, #555):
/// Gmail is faked only at its API, the receipt scan and the bank fill are
/// the app's own, and what the person sees is the Wealth tab's Upcoming.

String _b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');

/// One Gmail mailbox faked at the API. The bank search (it names its
/// senders) finds mail from those senders; the receipt search finds mail
/// whose subject has one of the words it asks for. Both honour `after:`.
class _Mailbox implements GmailReader {
  final messages = <String, Map<String, Object?>>{};
  final read = <String>[];
  var receiptSearches = 0;
  var searches = 0;

  void add(String id, TestMail m, DateTime at) => messages[id] = {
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
  bool plus = true,
  bool readersOn = true,
}) async {
  addTearDown(() => MailGate.current = MailAccess.free);
  final j = await Journey.open(
    tester,
    overrides: [
      ..._mail(box, plus: plus),
      wealthReadersOnProvider.overrideWithValue(readersOn),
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

Future<int> _ledgerRows(Journey j) async {
  final db = j.app.db!;
  return (await j.app.real(() => db.select(db.transactions).get())).length;
}

void main() {
  testWidgets('a renewal mail moves the matched policy and says so', (
    tester,
  ) async {
    final box = _Mailbox();
    await _journey(tester, box, (j) async {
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
      final remindersBefore = Map.of(j.reminders.scheduled);

      box.add('r1', renewalMail, _daysAgo(2));
      await _scan(j, box);

      final saved = (await _policies(j)).single;
      expect(saved.id, p.id);
      expect(saved.renewsOn, const CalDate(2027, 12, 27));
      // Its renewal reminders moved with it.
      expect(j.reminders.scheduled, isNot(equals(remindersBefore)));
      expect(
        j.reminders.scheduled.values.map((r) => r.$3.year),
        everyElement(2027),
      );

      final list = await j.upcomingOnWealth();
      final note = find.descendant(
        of: list,
        matching: find.text('Fidelity United health renewal updated'),
      );
      expect(note, findsOneWidget, reason: 'the note under Upcoming');
      expect(
        find.descendant(
          of: list,
          matching: find.textContaining('Now renews 27 Dec 2027'),
        ),
        findsOneWidget,
      );
      // Its tap opens the policy; the cross puts it away for good.
      await j.tap(note);
      expect(find.byType(PolicyDetailScreen), findsOneWidget);
      await j.back();
      await j.tap(find.byTooltip('Got it'));
      expect(find.text('Fidelity United health renewal updated'), findsNothing);
      await _scan(j, box);
      expect(find.text('Fidelity United health renewal updated'), findsNothing);
    });
  });

  testWidgets('a policy Pulse does not know is suggested and added prefilled', (
    tester,
  ) async {
    final box = _Mailbox();
    await _journey(tester, box, (j) async {
      box.add('n1', newPolicyMail, _daysAgo(3));
      await _scan(j, box);
      expect(await _policies(j), isEmpty, reason: 'never added silently');

      final list = await j.upcomingOnWealth();
      final row = find.descendant(
        of: list,
        matching: find.text('Add your motor policy from Watania?'),
      );
      expect(row, findsOneWidget);
      await j.tap(row);
      expect(find.text('Add a policy'), findsOneWidget);
      final insurer = tester.widget<TextField>(
        find.byKey(const Key('policy-insurer')),
      );
      expect(insurer.controller!.text, 'Watania');
      await j.tapKey('policy-save');

      final saved = (await _policies(j)).single;
      expect(saved.insurer, 'Watania');
      expect(saved.kind, PolicyKind.motor);
      expect(saved.renewsOn, const CalDate(2027, 8, 18));
      expect(saved.premiumMinor, 290129);
      expect(saved.sumInsuredMinor, 9000000);
      // Its renewal reminders are set like any policy's.
      expect(
        j.reminders.scheduled.values.where((r) => r.$3.year == 2027),
        isNotEmpty,
      );
      await j.upcomingOnWealth();
      expect(find.text('Add your motor policy from Watania?'), findsNothing);
      // In Upcoming as a policy now.
      expect(
        (await j.upcoming()).where((u) => u.refId == saved.id),
        isEmpty,
        reason: 'renews in August, outside the month Upcoming shows',
      );
    });
  });

  testWidgets('a release built without the wealth readers suggests nothing '
      'and still keeps policy mail out of spending', (tester) async {
    final box = _Mailbox();
    await _journey(tester, box, readersOn: false, (j) async {
      final rows = await _ledgerRows(j);
      box.add('n1', newPolicyMail, _daysAgo(3));
      await _scan(j, box);
      expect(await _policies(j), isEmpty);
      await j.upcomingOnWealth();
      expect(find.text('Add your motor policy from Watania?'), findsNothing);
      expect(await _ledgerRows(j), rows, reason: 'not a spend either');
    });
  });

  testWidgets('an FD booking advice suggests the deposit, added prefilled', (
    tester,
  ) async {
    final box = _Mailbox();
    await _journey(tester, box, (j) async {
      final before = await j.total();
      box.add('f1', fdOpenedMail, _daysAgo(5));
      await _scan(j, box);
      expect(await j.holdings('fd'), isEmpty, reason: 'never added silently');

      final list = await j.upcomingOnWealth();
      final row = find.descendant(
        of: list,
        matching: find.text('Add this fixed deposit?'),
      );
      expect(row, findsOneWidget);
      await j.tap(row);
      expect(find.text('Add a fixed deposit'), findsOneWidget);
      await j.tapKey('fd_save');

      final fd = (await j.holdings('fd')).single;
      final m = fd.deposit!;
      expect(m.bank, 'Emirates NBD');
      expect(m.principalMinor, 10000000);
      expect(m.rateBps, 425);
      expect(m.startOn, const CalDate(2026, 12, 15));
      expect(m.maturesOn, const CalDate(2027, 12, 15));
      expect(await j.total(), greaterThan(before + 100000));
      for (final d in depositReminderDays) {
        expect(
          j.reminders.scheduled[depositNotificationId(fd.id, d)],
          isNotNull,
        );
      }
      await j.upcomingOnWealth();
      expect(find.text('Add this fixed deposit?'), findsNothing);
      // The deposit's number is kept so its maturity advice finds it.
      final keys = await j.app.real(
        () => j.app.container.read(mailSuggestionStoreProvider).depositKeys(),
      );
      expect(keys, {'emirates nbd|4184': fd.id});
    });
  });

  testWidgets('an FD advice with no amount never shows or saves a zero', (
    tester,
  ) async {
    final box = _Mailbox();
    await _journey(tester, box, (j) async {
      box.add('f0', fdOpenedNoAmountMail, _daysAgo(2));
      await _scan(j, box);
      expect(await j.holdings('fd'), isEmpty, reason: 'never added silently');
      final list = await j.upcomingOnWealth();
      final row = find.descendant(
        of: list,
        matching: find.text('Add this fixed deposit?'),
      );
      expect(row, findsOneWidget);
      final texts = [
        for (final e
            in find
                .descendant(of: list, matching: find.byType(Text))
                .evaluate())
          (e.widget as Text).data ?? '',
      ].join(' | ');
      expect(texts, isNot(contains('0.00')), reason: texts);
      expect(texts, contains('Amount not shown'));
      await j.tap(row);
      expect(find.text('Add a fixed deposit'), findsOneWidget);
      final fields = [
        for (final e in find.byType(EditableText).evaluate())
          (e.widget as EditableText).controller.text,
      ];
      expect(fields, isNot(contains('0')), reason: '$fields');
      await j.tapKey('fd_save');
      expect(await j.holdings('fd'), isEmpty, reason: 'no amount, no save');
    });
  });

  testWidgets('a premium receipt alone books nothing', (tester) async {
    final box = _Mailbox();
    await _journey(tester, box, (j) async {
      await _seedPolicy(
        j,
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.home,
          insurer: 'ADNIC',
          policyNumber: 'HLT-5986767',
          premiumMinor: 119900,
          startOn: CalDate(2025, 12, 19),
          renewsOn: CalDate(2026, 12, 19),
        ),
      );
      expect(await _ledgerRows(j), 0);
      box.add('p1', premiumMail, _daysAgo(3));
      await _scan(j, box);
      expect(box.read, contains('p1'), reason: 'the receipt was read');
      expect(await _ledgerRows(j), 0, reason: 'the bank books the premium');
      expect(linkedPremiumIds((await _policies(j)).single), isEmpty);
    });
  });

  testWidgets('a premium receipt links the card payment, never a second row', (
    tester,
  ) async {
    // The card alert is already in the mailbox: the app's first read on
    // open books it, as when Gmail was connected.
    final box = _Mailbox()..add('a1', premiumAlertMail, _daysAgo(3));
    await _journey(tester, box, (j) async {
      for (var i = 0; i < 40 && await _ledgerRows(j) == 0; i++) {
        await j.settle(2);
        await j.app.real(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      expect(await _ledgerRows(j), 1, reason: 'the card alert is booked');
      await _seedPolicy(
        j,
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.home,
          insurer: 'ADNIC',
          policyNumber: 'HLT-5986767',
          premiumMinor: 119900,
          startOn: CalDate(2025, 12, 19),
          renewsOn: CalDate(2026, 12, 19),
        ),
      );
      // Then the insurer's receipt for the same premium comes in.
      box.add('p1', premiumMail, _daysAgo(3));
      await _scan(j, box);
      expect(await _ledgerRows(j), 1, reason: 'only the card alert');
      final db = j.app.db!;
      final tx = (await j.app.real(() => db.select(db.transactions).get()))
          .single;
      expect(tx.amountMinor, 119900);
      expect(linkedPremiumIds((await _policies(j)).single), [tx.id]);

      final list = await j.upcomingOnWealth();
      expect(
        find.descendant(
          of: list,
          matching: find.text('Premium tied to ADNIC home'),
        ),
        findsOneWidget,
      );
      // A second read changes nothing.
      await _scan(j, box);
      expect(await _ledgerRows(j), 1);
    });
  });

  testWidgets('on the free plan no mail suggestion appears', (tester) async {
    final box = _Mailbox();
    await _journey(tester, box, plus: false, (j) async {
      await _seedPolicy(
        j,
        const InsurancePolicy(
          id: '',
          kind: PolicyKind.health,
          insurer: 'Fidelity United',
          policyNumber: 'HLT40021234',
          renewsOn: CalDate(2026, 12, 28),
        ),
      );
      box.add('r1', renewalMail, _daysAgo(2));
      box.add('n1', newPolicyMail, _daysAgo(3));
      box.add('f1', fdOpenedMail, _daysAgo(5));
      await _scan(j, box);
      expect(box.receiptSearches, 0, reason: 'mail from any sender is Plus');
      expect((await _policies(j)).single.renewsOn, const CalDate(2026, 12, 28));
      expect(await j.holdings('fd'), isEmpty);
      final list = await j.app.real(
        () => j.app.container.read(mailSuggestionsProvider.future),
      );
      expect(list, isEmpty);
      await j.upcomingOnWealth();
      expect(find.text('Add your motor policy from Watania?'), findsNothing);
      expect(find.text('Add this fixed deposit?'), findsNothing);
    });
  });

  testWidgets('mail rows read at twice the text size in dark mode', (
    tester,
  ) async {
    final box = _Mailbox();
    addTearDown(() => MailGate.current = MailAccess.free);
    final j = await Journey.open(
      tester,
      dark: true,
      textScale: 2,
      overrides: [
        ..._mail(box, plus: true),
        wealthReadersOnProvider.overrideWithValue(true),
      ],
    );
    await qaGuard(j.app, () async {
      box.add('n1', newPolicyMail, _daysAgo(3));
      box.add('f1', fdOpenedMail, _daysAgo(5));
      await _scan(j, box);
      await j.upcomingOnWealth();
      await j.reveal(find.text('Add this fixed deposit?'));
      expect(find.text('Add this fixed deposit?'), findsOneWidget);
      expect(j.errors(), isEmpty);
    });
    await shutDown(tester);
  });
}
