import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/assistant_mail.dart';
import 'package:pulse/core/ai/assistant_services.dart';
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/engine/receipts/mail_renewals.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/statements.dart';
import 'package:pulse/features/assistant/connect_mail_card.dart';

import '../features/household/household_widget_test.dart'
    show Rig, pumpWidgetUnderTest;
import 'assistant_test.dart' show FakeServices;

/// #502: Ask Pulse answers draw on the statements, email receipts and
/// renewal emails the app already keeps, name where each number came from,
/// and offer "Add your email to check statements" only when a mail question
/// has nothing to check. All data here is synthetic.
class _Mail implements AssistantMail {
  _Mail(this.book);
  final MailBook book;
  var reads = 0;
  @override
  Future<MailBook> read() async {
    reads++;
    return book;
  }
}

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

void main() {
  late MockPulseRepository repo;
  late List<String> steps;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  Assistant build(AssistantMail? mail, {FakeServices? services}) => Assistant(
    model: FakeLocalModel(),
    env: AssistantEnv(
      repo: repo,
      learned: LearnedTemplateStore(MemoryKvStore()),
      registry: ParserRegistry(fallback: GenericParser()),
      navigate: (_) {},
      services: services ?? FakeServices(),
      memory: AiMemory(MemoryKvStore()),
      mail: mail,
    ),
  );

  Future<AssistantTurn> ask(
    String q,
    AssistantMail? mail, {
    FakeServices? services,
  }) async {
    final t = await build(
      mail,
      services: services,
    ).ask(q, onStep: steps.add, now: now);
    // ignore: avoid_print
    print('Q: $q\nA: ${t.say}\n  connectMail: ${t.connectMail}');
    expect(t.say, isNot(contains('could not')), reason: q);
    return t;
  }

  setUp(() {
    repo = MockPulseRepository(latency: Duration.zero);
    steps = [];
  });

  Future<CreditCard> firstCard() async => (await repo.myCards()).first;

  StatementFact cardStatement(
    CreditCard c, {
    int dueIn = 6,
    bool emailed = true,
  }) => StatementFact(
    id: 'st-1',
    bank: 'Emirates NBD',
    last4: c.last4,
    accountId: c.id,
    emailed: emailed,
    periodStart: today.subtract(const Duration(days: 40)),
    periodEnd: today.subtract(const Duration(days: 10)),
    statementDate: today.subtract(const Duration(days: 10)),
    dueDate: today.add(Duration(days: dueIn)),
    minDueMinor: 25000,
    closingMinor: 512345,
  );

  group('statement facts', () {
    test('a parsed statement keeps its printed balance, minimum, dates', () {
      final f = statementFactOf(
        Statement(
          id: 's',
          institution: 'enbd',
          accountLabel: 'Emirates NBD ····1234',
          parse: ParseStatus.parsed,
          recon: ReconStatus.matched,
          accountId: 'card-1',
          source: 'gmail',
          last4: '1234',
          summary: const {
            'statement_date': '2026-11-22',
            'due_date': '2026-12-17',
            'min_due_minor': 16000,
            'closing_balance_minor': 320000,
          },
        ),
      )!;
      expect(f.bank, 'Emirates NBD');
      expect(f.label, 'Emirates NBD ••1234');
      expect(f.minDueMinor, 16000);
      expect(f.closingMinor, 320000);
      expect(f.dueDate, DateTime(2026, 12, 17));
      expect(f.emailed, isTrue);
      expect(f.source, 'Emirates NBD statement of 22 Nov (email)');
      expect(f.currentOn(DateTime(2026, 12, 17, 20)), isTrue);
      expect(f.currentOn(DateTime(2026, 12, 18)), isFalse);
    });

    test('a statement still waiting for its password has nothing to quote', () {
      expect(
        statementFactOf(
          const Statement(
            id: 's',
            institution: 'fab',
            accountLabel: 'FAB',
            parse: ParseStatus.needsPassword,
            recon: ReconStatus.pending,
          ),
        ),
        isNull,
      );
    });

    test('the provenance line names each source once, in order', () {
      expect(
        provenanceLine(['your cards', 'A statement (email)', 'your cards']),
        'From your cards + A statement (email) · checked on this phone',
      );
    });
  });

  group('with nothing to check', () {
    final none = _Mail(const MailBook());

    test('a card-due question offers to add the email', () async {
      final t = await ask('when are my cards due', none);
      expect(t.connectMail, isTrue);
      expect(t.say, contains('••4821'));
      expect(t.say, contains('Add your email'));
    });

    test('a statement question says so and offers the email', () async {
      final t = await ask("what's on my statement", none);
      expect(t.connectMail, isTrue);
      expect(t.say, contains('no statements yet'));
    });

    test('"add my email" is answered with the card itself', () async {
      final t = await ask('add my email', none);
      expect(t.connectMail, isTrue);
      expect(t.proposals, isEmpty);
    });

    test('unrelated questions never nag', () async {
      for (final q in [
        'how is my budget doing',
        'what is my net worth',
        'how much did I spend on food this month?',
        'which card should I use at carrefour',
      ]) {
        final t = await ask(q, none);
        expect(t.connectMail, isFalse, reason: q);
      }
    });

    test('no mail reader (demo, tests): answers stay as before', () async {
      final t = await ask('when are my cards due', null);
      expect(t.connectMail, isFalse);
      // Structured answer cards (#501) give card dues a card of their own;
      // with no mail reader it must name no statement or email.
      expect(t.card?.provenance ?? '', isNot(contains('statement')));
      expect(t.card?.provenance ?? '', isNot(contains('email')));
      expect(steps, isNot(contains('Checking your statements and email')));
    });
  });

  group('with a statement', () {
    test('minimum due comes from the statement, which is named', () async {
      final card = await firstCard();
      final mail = _Mail(MailBook(statements: [cardStatement(card)]));
      final t = await ask('what is my minimum due', mail);
      expect(t.connectMail, isFalse, reason: 'a statement is on the phone');
      expect(t.say, contains('statement balance AED 5,123'));
      expect(t.say, contains('minimum AED 250.00'));
      expect(t.say, contains('emailed statement'));
      final row = t.card!.rows.firstWhere(
        (r) => r.name == '${card.name} ••${card.last4}',
      );
      expect(row.amountMinor, 512345);
      expect(row.detail, 'Min AED 250 · statement');
      expect(t.card!.provenance, contains('Emirates NBD statement of'));
      expect(t.card!.provenance, contains('(email)'));
      expect(steps, contains('Checking your statements and email'));
      expect(mail.reads, 1, reason: 'read once per question');
    });

    test('a paid statement (due date gone) is not quoted as owed', () async {
      final card = await firstCard();
      final mail = _Mail(
        MailBook(statements: [cardStatement(card, dueIn: -3)]),
      );
      final t = await ask('when are my cards due', mail);
      expect(t.say, isNot(contains('statement balance AED 5,123')));
      expect(t.say, contains('last statement'));
    });

    test('what is on my statement lists its payments in the period', () async {
      final card = await firstCard();
      final st = cardStatement(card, emailed: false);
      final mail = _Mail(MailBook(statements: [st]));
      final t = await ask('what is on my emirates nbd statement', mail);
      final end = st.periodEnd!.add(const Duration(days: 1));
      final expected = [
        for (final x in (await repo.transactionsPage(limit: 1000)).items)
          if (x.cardId == card.id &&
              !x.isIncome &&
              !x.isOwnTransfer &&
              !x.date.isBefore(st.periodStart!) &&
              x.date.isBefore(end))
            x,
      ];
      expect(t.say, contains('Your Emirates NBD ••${card.last4} statement'));
      expect(t.say, contains('balance AED 5,123'));
      expect(t.say, contains('statement file'));
      if (expected.isEmpty) {
        expect(t.card!.rows.single.amountMinor, 512345);
      } else {
        expect(t.card!.rows.length, expected.length.clamp(0, 40));
        expect(t.card!.provenance, contains('(file)'));
      }
    });

    test('a due only a statement knows shows in what is due', () async {
      final mail = _Mail(
        MailBook(
          mailboxConnected: true,
          statements: [
            StatementFact(
              id: 'st-x',
              bank: 'Mashreq',
              last4: '9911',
              emailed: true,
              statementDate: today.subtract(const Duration(days: 20)),
              dueDate: today.add(const Duration(days: 3)),
              closingMinor: 98000,
            ),
          ],
        ),
      );
      final t = await ask('what is due this week', mail);
      expect(t.connectMail, isFalse);
      final row = t.card!.rows.firstWhere((r) => r.name == 'Mashreq ••9911');
      expect(row.amountMinor, 98000);
      expect(t.card!.provenance, contains('Mashreq statement of'));
    });
  });

  group('email receipts and renewals', () {
    test('renewal emails are named as the source of a subscription', () async {
      final services = FakeServices()
        ..subs = [
          SubLine(
            key: 'netflix',
            merchant: 'Netflix',
            cadence: 'monthly',
            amountMinor: 5600,
            nextOn: _iso(today.add(const Duration(days: 4))),
          ),
        ];
      final mail = _Mail(
        MailBook(
          mailboxConnected: true,
          renewals: [
            MailRenewal(
              merchant: 'Netflix',
              dueOn: today.add(const Duration(days: 4)),
              messageId: 'm1',
              seenOn: today,
              amountMinor: 5600,
              currency: 'AED',
            ),
          ],
        ),
      );
      final t = await ask(
        'what are my subscriptions',
        mail,
        services: services,
      );
      expect(t.connectMail, isFalse);
      expect(t.card!.provenance, contains('renewal emails'));
      expect(t.card!.rows.single.detail, contains('renewal email'));
    });

    test('what did my emails show: renewals and waiting receipts', () async {
      final mail = _Mail(
        MailBook(
          mailboxConnected: true,
          receiptsWaiting: 2,
          renewals: [
            MailRenewal(
              merchant: 'Spotify',
              dueOn: today.add(const Duration(days: 9)),
              messageId: 'm2',
              seenOn: today,
              amountMinor: 2199,
              currency: 'AED',
            ),
          ],
        ),
      );
      final t = await ask('what did my emails show', mail);
      expect(t.say, contains('2 receipts are waiting'));
      expect(t.say, contains('Renewal emails: Spotify'));
      expect(t.card!.provenance, contains('renewal emails'));
      expect(t.connectMail, isFalse);
    });

    test('receipts with no mailbox offer the email', () async {
      final t = await ask('any email receipts?', _Mail(const MailBook()));
      expect(t.connectMail, isTrue);
    });
  });

  testWidgets('the connect card has one button to the existing flow', (
    tester,
  ) async {
    await pumpWidgetUnderTest(
      tester,
      Rig(),
      const Scaffold(body: ConnectMailCard()),
    );
    expect(find.text('Add your email to check statements'), findsOneWidget);
    expect(find.byKey(const Key('ask-connect-mail-button')), findsOneWidget);
    expect(find.byType(ElevatedButton), findsNothing);
    await tester.tap(find.byKey(const Key('ask-connect-mail-button')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
