import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/engine/receipts/receipt_inbox.dart';
import 'package:pulse/core/engine/receipts/receipt_models.dart';
import 'package:pulse/core/engine/receipts/receipt_source.dart';
import 'package:pulse/core/engine/subscriptions.dart' show SubRadar;
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/receipt_service.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart' show subRadarProvider;
import 'package:pulse/features/review/review_list_screen.dart';
import 'package:pulse/features/review/review_state.dart';

/// Synthetic held receipts only (#404): a receipt with no matching charge
/// surfaces in Review, is honest that it is not counted, and can be linked
/// to a picked charge or dismissed without touching any payment.
class _FakeReceipts extends ReceiptService {
  _FakeReceipts(this.held, {this.waiting = 0})
    : super(
        db: PulseDatabase(NativeDatabase.memory()),
        source: InMemoryReceiptSource(),
        analytics: NoopAnalytics(),
      );

  final List<HeldReceipt> held;
  int waiting;
  final dismissed = <String>[];
  final added = <String>[];
  final linked = <(String, String)>[];

  @override
  Future<bool> addHeld(String messageId) async {
    added.add(messageId);
    held.removeWhere((h) => h.receipt.messageId == messageId);
    return true;
  }

  @override
  Future<List<HeldReceipt>> dueForReview() async => [...held];

  @override
  Future<int> waitingCount() async => waiting;

  @override
  Future<void> dismiss(String messageId) async {
    dismissed.add(messageId);
    held.removeWhere((h) => h.receipt.messageId == messageId);
  }

  @override
  Future<bool> linkManually(String messageId, String txId) async {
    linked.add((messageId, txId));
    held.removeWhere((h) => h.receipt.messageId == messageId);
    return true;
  }
}

void main() {
  late MockPulseRepository repo;
  late _FakeReceipts receipts;

  Transaction tx(String id, String merchant, DateTime d, double amount) =>
      Transaction(
        id: id,
        merchant: merchant,
        amount: amount,
        category: SpendCategory.shopping,
        date: d,
        source: TxSource.sms,
        cardId: 'test-card',
        accountLabel: 'Test ····1234',
        reviewed: true,
        confidence: 0.9,
      );

  HeldReceipt held(
    String id, {
    String merchant = 'talabat',
    String? venue = "McDonald's",
    int? totalMinor = 5400,
    List<String> ambiguousWith = const [],
    bool ask = false,
  }) => HeldReceipt(
    ParsedReceipt(
      messageId: id,
      kind: MerchantKind.talabat,
      stage: ReceiptStage.confirmed,
      merchantName: merchant,
      venue: venue,
      totalMinor: totalMinor,
      cardLast4: '1234',
      dining: true,
      when: DateTime(2026, 11, 20, 19, 30),
    ),
    DateTime(2026, 11, 20, 20),
    ambiguousWith: ambiguousWith,
    ask: ask,
  );

  Future<ProviderContainer> pump(
    WidgetTester t, {
    List<Transaction> seed = const [],
    ThemeData? theme,
  }) async {
    PulseTheme.useGoogleFonts = false;
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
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
    repo = MockPulseRepository(latency: Duration.zero);
    for (final x in await repo.transactions()) {
      await repo.setReviewed([x.id], true);
    }
    for (final s in seed) {
      repo.seedTransaction(s);
    }
    final container = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        subRadarProvider.overrideWith((ref) async => const SubRadar([])),
        kvStoreProvider.overrideWithValue(MemoryKvStore()),
        receiptServiceProvider.overrideWithValue(receipts),
      ],
    );
    addTearDown(container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: theme ?? PulseTheme.light,
          home: const ReviewListScreen(),
        ),
      ),
    );
    await t.pumpAndSettle();
    return container;
  }

  testWidgets('no matching charge: honest, not counted, dismissible', (
    t,
  ) async {
    receipts = _FakeReceipts([held('msg-1')]);
    final container = await pump(t);

    expect(find.text('Receipts with no matching charge'), findsOneWidget);
    expect(find.text("McDonald's"), findsOneWidget);
    expect(find.text('AED 54.00'), findsOneWidget);
    expect(find.textContaining('20 Nov'), findsOneWidget);
    expect(find.textContaining('via talabat'), findsOneWidget);
    expect(find.textContaining('No matching charge yet'), findsOneWidget);
    expect(find.textContaining('not counted'), findsOneWidget);
    // Merchant logo/monogram mark is on the card.
    expect(find.byType(MerchantMark), findsWidgets);
    expect(find.text('1 to check'), findsOneWidget);
    expect(container.read(reviewCountProvider).value, 1);

    final dismiss = find.byKey(const ValueKey('review-receipt-dismiss-msg-1'));
    expect(t.getSize(dismiss).height, greaterThanOrEqualTo(44));
    await t.tap(dismiss);
    await t.pumpAndSettle();

    expect(receipts.dismissed, ['msg-1']);
    expect(find.text('Receipts with no matching charge'), findsNothing);
    expect(find.text('All caught up'), findsOneWidget);
    expect(
      find.text('Receipt dismissed. No payment was changed.'),
      findsOneWidget,
    );
  });

  testWidgets('did you pay this: Add books it as a payment', (t) async {
    receipts = _FakeReceipts([held('msg-4', ask: true)]);
    await pump(t);

    expect(find.textContaining('Did you pay this?'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('review-receipt-dismiss-msg-4')),
      findsOneWidget,
    );
    expect(find.text('Not mine'), findsOneWidget);
    final add = find.byKey(const ValueKey('review-receipt-add-msg-4'));
    expect(add, findsOneWidget);
    expect(t.getSize(add).height, greaterThanOrEqualTo(44));
    await t.tap(add);
    await t.pumpAndSettle();

    expect(receipts.added, ['msg-4']);
    expect(receipts.dismissed, isEmpty);
    expect(
      find.text('Added as a payment from the receipt email.'),
      findsOneWidget,
    );
  });

  testWidgets('a same-amount charge: pick it, or add a new payment', (t) async {
    receipts = _FakeReceipts([
      held(
        'msg-5',
        merchant: 'Salik',
        venue: null,
        totalMinor: 5000,
        ambiguousWith: const ['cand-c'],
        ask: true,
      ),
    ]);
    await pump(
      t,
      seed: [tx('cand-c', 'GOVT SVC 0042', DateTime(2026, 11, 20, 19), 50)],
    );

    expect(find.textContaining('Did you pay this?'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('review-receipt-link-msg-5-cand-c')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('review-receipt-add-msg-5')),
      findsOneWidget,
    );
  });

  testWidgets('ambiguous receipt: pick the charge it belongs to', (t) async {
    receipts = _FakeReceipts([
      held(
        'msg-2',
        merchant: 'noon',
        venue: null,
        totalMinor: 12000,
        ambiguousWith: const ['cand-a', 'cand-b'],
      ),
    ]);
    await pump(
      t,
      seed: [
        tx('cand-a', 'NOON.COM', DateTime(2026, 11, 20, 19), 120),
        tx('cand-b', 'NOON.COM', DateTime(2026, 11, 21, 9), 118.50),
      ],
    );

    expect(find.textContaining('fits more than one charge'), findsOneWidget);
    expect(find.textContaining('not counted yet'), findsOneWidget);
    final pickB = find.byKey(
      const ValueKey('review-receipt-link-msg-2-cand-b'),
    );
    expect(pickB, findsOneWidget);
    expect(t.getSize(pickB).height, greaterThanOrEqualTo(44));
    expect(
      find.bySemanticsLabel(RegExp('Link this receipt to NOON')),
      findsWidgets,
    );

    await t.tap(pickB);
    await t.pumpAndSettle();

    expect(receipts.linked, [('msg-2', 'cand-b')]);
    expect(find.text('Receipts with no matching charge'), findsNothing);
    expect(
      find.text('Receipt linked. The amount has not changed.'),
      findsOneWidget,
    );
  });

  testWidgets('still waiting: visible, not counted, nothing to decide', (
    t,
  ) async {
    receipts = _FakeReceipts([], waiting: 2);
    await pump(t);

    expect(find.text('Still waiting for a charge'), findsOneWidget);
    expect(find.textContaining('2 receipts are waiting'), findsOneWidget);
    expect(find.textContaining('not counted'), findsOneWidget);
    expect(find.text('All caught up'), findsNothing);
    expect(find.textContaining('to check'), findsNothing);
  });

  testWidgets('renders in dark theme with no amount on the receipt', (t) async {
    receipts = _FakeReceipts([held('msg-3', totalMinor: null)]);
    await pump(t, theme: PulseTheme.dark);

    expect(find.text('No amount on receipt'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('review-receipt-dismiss-msg-3')),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });
}
