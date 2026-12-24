import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/engine/subscriptions.dart' show SubRadar;
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart' show subRadarProvider;
import 'package:pulse/features/review/review_screen.dart';
import 'package:pulse/features/transactions/move_rows.dart';

/// Records what the person answered.
class _Repo extends MockPulseRepository {
  _Repo() : super(latency: Duration.zero);
  final moves = <(String, String, bool?)>[];
  final paid = <(String, String)>[];
  @override
  Future<void> resolveMovePair(
    String a,
    String b, {
    required bool? same,
  }) async => moves.add((a, b, same));
  @override
  Future<void> setBillPaymentCard(String txId, String cardId) async =>
      paid.add((txId, cardId));
}

Transaction _tx(
  String id,
  double amount,
  String ccy,
  String account, {
  bool income = false,
  int day = 1,
  String? linked,
  String? maybe,
  double? fee,
  List<String> maybePays = const [],
}) => Transaction(
  id: id,
  merchant: 'Transfer',
  amount: amount,
  currency: ccy,
  category: SpendCategory.other,
  date: DateTime(2026, 11, day, 9),
  source: TxSource.sms,
  cardId: account,
  accountLabel: account,
  isIncome: income,
  reviewed: false,
  linkedTo: linked,
  maybeLinkedTo: maybe,
  moveFee: fee,
  maybePays: maybePays,
  transferKind: linked == null ? null : 'own_account',
);

/// Smallest phone, largest text, both themes: the harshest of each.
final _looks = [
  for (final width in [320.0, 390.0])
    for (final scale in [1.0, 2.0])
      for (final dark in [false, true]) (width, scale, dark),
];

void main() {
  Future<_Repo> pump(
    WidgetTester t,
    List<Transaction> txs,
    Widget child, {
    double width = 390,
    double scale = 1,
    bool dark = false,
  }) async {
    PulseTheme.useGoogleFonts = false;
    t.view.physicalSize = Size(width * 3, 700 * 3);
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (c) async => null,
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final repo = _Repo();
    for (final x in txs) {
      repo.seedTransaction(x);
    }
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          subRadarProvider.overrideWith((ref) async => const SubRadar([])),
          kvStoreProvider.overrideWithValue(MemoryKvStore()),
        ],
        child: MaterialApp(
          theme: dark ? PulseTheme.dark : PulseTheme.light,
          home: child,
        ),
      ),
    );
    await t.pumpAndSettle();
    return repo;
  }

  final likely = [
    _tx('out', 10000, 'AED', 'Mashreq ····1234', maybe: 'in'),
    _tx('in', 228500, 'INR', 'HDFC Bank ····4321', income: true, maybe: 'out'),
  ];

  for (final (width, scale, dark) in _looks) {
    testWidgets(
      'same money? fits at ${width.round()} pt, ${scale}x, dark $dark',
      (t) async {
        await pump(
          t,
          likely,
          const ReviewScreen(),
          width: width,
          scale: scale,
          dark: dark,
        );
        expect(t.takeException(), isNull);
        expect(find.text('Is this the same money?'), findsOneWidget);
        expect(find.textContaining('left Mashreq'), findsOneWidget);
        expect(find.textContaining('reached HDFC Bank'), findsOneWidget);
        // Said in both currencies, with the rate.
        expect(find.textContaining('22.85'), findsOneWidget);
      },
    );
  }

  testWidgets('one tap answers it, for both payments at once', (t) async {
    final repo = await pump(t, likely, const ReviewScreen());
    await t.tap(find.text('Same money'));
    await t.pumpAndSettle();
    expect(repo.moves, [('out', 'in', true)]);
  });

  testWidgets('not the same is one tap too', (t) async {
    final repo = await pump(t, likely, const ReviewScreen());
    await t.tap(find.text('Not the same'));
    await t.pumpAndSettle();
    expect(repo.moves, [('out', 'in', false)]);
  });

  testWidgets('a bill two cards owe asks which card', (t) async {
    final cards = await MockPulseRepository(latency: Duration.zero).myCards();
    final two = [cards[0].id, cards[1].id];
    final repo = await pump(t, [
      _tx('pay', 1200, 'AED', 'Mashreq ····1234', maybePays: two),
    ], const ReviewScreen());
    expect(find.text('Which card did this pay?'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.drag(
      find.byKey(const ValueKey('review-card')),
      const Offset(320, 0),
    );
    await t.pumpAndSettle();
    expect(repo.paid, [('pay', two[0])]);
  });

  final journey = [
    _tx('a', 10000, 'AED', 'Mashreq ····1234', linked: 'b', fee: 15),
    _tx('b', 228500, 'INR', 'HDFC Bank ····4321', income: true, linked: 'a'),
    _tx('c', 150000, 'INR', 'HDFC Bank ····4321', day: 2, linked: 'd'),
    _tx('d', 150000, 'INR', 'SBI ····8765', income: true, day: 2, linked: 'c'),
  ];
  for (final (width, scale, dark) in _looks) {
    testWidgets(
      'where it went fits at ${width.round()} pt, ${scale}x, dark $dark',
      (t) async {
        await pump(
          t,
          journey,
          Scaffold(
            body: SingleChildScrollView(child: MoveRows(tx: journey.first)),
          ),
          width: width,
          scale: scale,
          dark: dark,
        );
        expect(t.takeException(), isNull);
        expect(find.text('Reached'), findsOneWidget);
        expect(find.byKey(const Key('move_rate')), findsOneWidget);
        expect(find.byKey(const Key('move_fee')), findsOneWidget);
        expect(
          find.text('Mashreq ····1234 → HDFC Bank ····4321 → SBI ····8765'),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('from the middle, the whole way is still shown', (t) async {
    await pump(
      t,
      journey,
      Scaffold(
        body: SingleChildScrollView(child: MoveRows(tx: journey[3])),
      ),
    );
    expect(find.text('Came out of'), findsOneWidget);
    expect(find.byKey(const Key('move_chain')), findsOneWidget);
    // Rupees to rupees has no rate to show.
    expect(find.byKey(const Key('move_rate')), findsNothing);
  });
}
