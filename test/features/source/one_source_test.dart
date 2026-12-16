import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/assistant_catalog.dart';
import 'package:pulse/core/ai/assistant_services.dart';
import 'package:pulse/core/ai/assistant_tools.dart';
import 'package:pulse/core/ai/sms_fallback.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/sms_parser.dart';
import 'package:pulse/core/engine/tabby_instalments.dart';
import 'package:pulse/core/source/payment_source_provider.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/spreadsheet_export.dart';
import 'package:pulse/features/budgets/budget_detail_screens.dart';
import 'package:pulse/features/discover/all_features_sheet.dart';
import 'package:pulse/features/transactions/paid_with.dart';
import 'package:pulse/features/transactions/tx_detail_sheet.dart';
import 'package:pulse/features/transactions/tx_tile.dart';
import 'package:pulse/features/wallet/wallet_sections.dart';

import '../household/household_widget_test.dart' show Rig;

/// #512: one payment names one source everywhere. A synthetic wallet
/// (three cards, a Tabby card, two banks, a wallet, cash) and payments of
/// every kind go through every place that names a source; each must say
/// the same thing. Synthetic data only.

CreditCard _card(
  String id,
  String issuer,
  String name,
  String last4, {
  String? nickname,
}) => CreditCard(
  id: id,
  issuer: issuer,
  name: name,
  last4: last4,
  network: CardNetwork.visa,
  gradient: const [Colors.teal, Colors.blue],
  limit: 20000,
  balance: 0,
  dueDate: DateTime(2027, 1, 5),
  minDue: 0,
  rewardsLabel: '',
  rewardPoints: 0,
  rewardValueAed: 0,
  categoryRates: const {},
  nickname: nickname,
);

BankAccount _bank(
  String id,
  String bank,
  String name,
  BankAccountKind kind, {
  String? last4,
  List<String> labels = const [],
}) => BankAccount(
  id: id,
  bank: bank,
  name: name,
  kind: kind,
  balance: 1000,
  gradient: const [Colors.grey, Colors.black],
  last4: last4,
  matchLabels: labels,
);

final _cards = [
  // No last four on file: its captured label is the same as the bank
  // account's, which used to leak card payments into the bank (#512).
  _card('c-enbd', 'Emirates NBD', 'Skywards Infinite', ''),
  _card('c-fab', 'FAB', 'Cashback', '2222', nickname: 'Groceries card'),
  _card('c-sib', 'SIB', 'Cashback Card', '3333'),
  _card('c-tabby', 'Tabby', 'Tabby Card', '4444'),
];

final _banks = [
  _bank(
    'b-enbd',
    'Emirates NBD',
    'Current',
    BankAccountKind.current,
    labels: const ['Emirates NBD'],
  ),
  _bank('b-adcb', 'ADCB', 'Savings', BankAccountKind.savings, last4: '6666'),
  _bank('b-wallet', 'Careem', 'Pay', BankAccountKind.wallet),
  _bank('b-cash', 'Cash', 'On hand', BankAccountKind.cash),
];

final _plans = [
  InstalmentPlan(
    id: 'p1',
    merchant: 'Noon',
    items: const [Instalment(dueOn: CalDate(2026, 12, 1), amountMinor: 10000)],
    paidWithCardId: 'c-sib',
  ),
];

final _day = DateTime(2026, 12, 10, 12);

Transaction _tx(
  String id,
  String merchant,
  String account,
  String captured, {
  TxSource source = TxSource.sms,
  double othersShare = 0,
  bool income = false,
}) => Transaction(
  id: id,
  merchant: merchant,
  amount: 100,
  category: income ? SpendCategory.salary : SpendCategory.shopping,
  date: _day,
  source: source,
  cardId: account,
  accountLabel: captured,
  othersShare: othersShare,
  isIncome: income,
);

/// Each payment and the one name every place must give its source.
final _cases = <(Transaction, String)>[
  (
    _tx('t1', 'Alpha Mart', 'c-enbd', 'Emirates NBD'),
    'Emirates NBD Skywards Infinite',
  ),
  (
    // An Apple Pay tap on a card with a nickname; its stored label is old.
    _tx(
      't2',
      'Beta Cafe',
      'c-fab',
      'FAB ••2222',
      source: TxSource.applePayShortcut,
    ),
    'Groceries card',
  ),
  (
    // A Google wallet tap on the ENBD card.
    _tx(
      't3',
      'Gamma Fuel',
      'c-enbd',
      'Emirates NBD',
      source: TxSource.walletNotification,
    ),
    'Emirates NBD Skywards Infinite',
  ),
  (_tx('t4', 'Delta Rent', 'b-enbd', 'Emirates NBD'), 'Emirates NBD Current'),
  (_tx('t5', 'Epsilon Gym', 'b-adcb', 'ADCB ••6666'), 'ADCB Savings'),
  (_tx('t6', 'Zeta Taxi', 'b-wallet', 'Careem'), 'Careem Pay'),
  (_tx('t7', 'Eta Bakery', 'b-cash', 'Cash'), 'Cash'),
  (
    // A Tabby purchase: Tabby's debt, paid with the plan's SIB card (#506).
    _tx('t8', 'Noon', 'c-tabby', 'Tabby ••4444'),
    'Tabby Card, paid with SIB Cashback Card',
  ),
  (
    // A split: the payer's card, whatever the share.
    _tx('t9', 'Theta Dinner', 'c-fab', 'FAB ••2222', othersShare: 50),
    'Groceries card',
  ),
  (
    // A subscription on the SIB card.
    _tx('t10', 'Iota Stream', 'c-sib', 'SIB ••3333', source: TxSource.email),
    'SIB Cashback Card',
  ),
  (
    // A card the bank text named that is not one of yours: shown as read,
    // never matched to an account by its name.
    _tx('t11', 'Kappa Books', 'acct-unconfirmed', 'RAKBANK ••9999'),
    'RAKBANK ••9999',
  ),
];

List<Transaction> get _txs => [for (final (t, _) in _cases) t];

SourceBook get _book => SourceBook(cards: _cards, banks: _banks, plans: _plans);

class _Repo extends MockPulseRepository {
  _Repo() : super(latency: Duration.zero);
  @override
  Future<TxPage> transactionsPage({String? cursor, int limit = 50}) async =>
      TxPage(_txs);
}

class _Services implements AssistantServices {
  @override
  Future<SourceBook> paymentSources() async => _book;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<List<Override>> _overrides() async => [
  ...await Rig().overrides(),
  myCardsProvider.overrideWith((ref) async => _cards),
  bankAccountsProvider.overrideWith((ref) async => _banks),
  instalmentPlansProvider.overrideWith((ref) async => _plans),
  transactionsProvider.overrideWith((ref) async => _txs),
];

Future<void> _pump(WidgetTester tester, Widget child) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: await _overrides(),
      child: MaterialApp(
        theme: PulseTheme.light,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

/// Lets providers first watched after a tap load and the screen rebuild.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

String _rowText(WidgetTester tester, Finder row) => tester
    .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
    .join(' | ');

void main() {
  test('the resolver gives every payment its one source', () {
    for (final (t, want) in _cases) {
      expect(_book.ofTx(t).label, want, reason: t.merchant);
    }
    // The plan and the Tabby card's payments name the same paying card.
    final plan = _book.ofPlan(_plans.single);
    expect(plan.label, 'Tabby · Noon, paid with SIB Cashback Card');
    expect(plan.paidWith!.id, _book.ofTx(_cases[7].$1).paidWith!.id);
  });

  test('the export names the same source', () {
    final rows = transactionsTable(_txs, sources: _book).rows;
    final col = rows.first.indexOf('Account');
    for (final (t, want) in _cases) {
      final row = rows.firstWhere((r) => r[1] == t.merchant);
      expect(row[col], want, reason: t.merchant);
    }
  });

  test('Ask Pulse answers name the same source', () async {
    final tool = assistantTools.firstWhere(
      (t) => t.name == 'search_transactions',
    );
    final env = AssistantEnv(
      repo: _Repo(),
      learned: LearnedTemplateStore(MemoryKvStore()),
      registry: ParserRegistry(fallback: GenericParser()),
      navigate: (_) {},
      services: _Services(),
      memory: AiMemory(MemoryKvStore()),
    );
    for (final (t, want) in _cases) {
      final r = await tool.run(
        Args({'text': t.merchant, 'limit': 1}),
        env,
      ) as ReadResult;
      expect(r.text, contains('paid_with:"$want"'), reason: t.merchant);
    }
  });

  testWidgets('Activity rows (picking) name the same source', (tester) async {
    await _pump(
      tester,
      Column(children: [for (final t in _txs) TxTile(t, selected: false)]),
    );
    for (final (t, want) in _cases) {
      final row = find.ancestor(
        of: find.text(t.merchant),
        matching: find.byType(TxTile),
      );
      expect(_rowText(tester, row), contains(want), reason: t.merchant);
    }
  });

  testWidgets('payment detail Paid with names the same source', (tester) async {
    for (final (t, want) in _cases) {
      await _pump(tester, TxDetailSheet(key: ValueKey(t.id), tx: t));
      final row = find.byKey(const Key('tx_paid_with'));
      expect(_rowText(tester, row), contains(want), reason: t.merchant);
    }
  });

  testWidgets('Paid with labels (subscriptions, bulk moves) agree', (
    tester,
  ) async {
    final got = <String, (String, String?)>{};
    await _pump(
      tester,
      Consumer(
        builder: (context, ref, _) {
          for (final (t, _) in _cases) {
            got[t.id] = (
              paidWithLabel(ref, t.cardId),
              knownPaidWithLabel(ref, t.cardId, t.accountLabel),
            );
          }
          return const SizedBox();
        },
      ),
    );
    for (final (t, want) in _cases) {
      // Billed to (subscriptions) reads the captured label too.
      expect(got[t.id]!.$2, want, reason: t.merchant);
      // The pickers' label is by id only: a card that is not yours is Cash
      // there (the form's default), every other source the same name.
      if (t.id != 't11') expect(got[t.id]!.$1, want, reason: t.merchant);
    }
  });

  testWidgets('search results name the same source', (tester) async {
    await _pump(tester, const AllFeaturesSheet());
    for (final (t, want) in _cases) {
      await tester.enterText(
        find.byKey(const Key('features-search')),
        t.merchant,
      );
      await _settle(tester);
      final row = find.byKey(Key('search-tx-${t.id}'));
      expect(_rowText(tester, row), contains(want), reason: t.merchant);
    }
  });

  testWidgets('Budget Where it went names the same source', (tester) async {
    final byCard = <String, double>{}, byAccount = <String, double>{};
    final labels = <String, String>{};
    for (final t in _txs) {
      final target = _cards.any((c) => c.id == t.cardId) ? byCard : byAccount;
      target[t.cardId] = (target[t.cardId] ?? 0) + t.amount;
      labels[t.cardId] = t.accountLabel;
    }
    final o = BudgetOverview(
      planned: 0,
      spent: 0,
      daysLeft: 10,
      daysInMonth: 31,
      lines: const [],
      trend: const [],
      topMerchants: const [],
      byCard: byCard,
      byAccount: byAccount,
      sourceLabels: labels,
      autoCaptured: 0,
      manual: 0,
    );
    await _pump(tester, WhereItWent(o));
    final shown = <String>{};
    for (final seg in ['Cards', 'Accounts']) {
      await tester.tap(find.text(seg));
      await _settle(tester);
      for (final w in tester.widgetList<Text>(find.byType(Text))) {
        shown.add(w.data ?? '');
      }
    }
    for (final (t, want) in _cases) {
      expect(shown, contains(want), reason: t.merchant);
    }
  });

  testWidgets('an account shows only its own payments, by id', (tester) async {
    for (final b in _banks) {
      await _pump(tester, AccountDetailBody(b, key: ValueKey(b.id)));
      for (final (t, _) in _cases) {
        final mine = _book.ofTx(t).id == b.id;
        expect(
          find.text(t.merchant).evaluate().isNotEmpty,
          mine,
          reason: '${t.merchant} on ${b.id}',
        );
      }
    }
  });
}
