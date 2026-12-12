import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/repository.dart';
import 'package:pulse/features/cards/card_widgets.dart';
import 'package:pulse/features/cards/mark_paid_sheet.dart';

CreditCard _card({double total = 1250, double min = 63}) => CreditCard(
  id: 'k1',
  issuer: 'Mashreq',
  name: 'Cashback',
  last4: '6601',
  network: CardNetwork.visa,
  gradient: const [Color(0xFF000000), Color(0xFF111111)],
  limit: 20000,
  balance: total,
  dueDate: DateTime(2027, 1, 5),
  minDue: min,
  rewardsLabel: 'Cashback this cycle',
  rewardPoints: 0,
  rewardValueAed: 0,
  categoryRates: const {},
);

class _Repo implements PulseRepository {
  _Repo({this.already = false});
  final bool already;
  final calls = <(String, double, DateTime?)>[];

  @override
  Future<MarkPaidResult> markCardPaid({
    required String accountId,
    required double amount,
    DateTime? date,
  }) async {
    calls.add((accountId, amount, date));
    return (
      transaction: Transaction(
        id: 't1',
        merchant: 'Card payment',
        amount: amount,
        category: SpendCategory.other,
        date: date ?? DateTime(2026, 12, 12),
        source: TxSource.manual,
        cardId: accountId,
        accountLabel: 'Cashback',
      ),
      alreadyLogged: already,
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => null;
}

Future<void> _open(WidgetTester tester, _Repo repo, CreditCard card) async {
  PulseTheme.useGoogleFonts = false;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: PulseTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => SingleChildScrollView(
              child: PaymentDetails(
                card,
                onMarkPaid: () => showMarkPaid(context, card),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('mark_paid')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Mark as paid logs the minimum on this card', (tester) async {
    final repo = _Repo();
    await _open(tester, repo, _card());
    expect(find.text('Mark AED 1,250.00 as paid'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mark_paid_minimum')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('mark_paid_save')));
    await tester.pumpAndSettle();
    expect(repo.calls.single.$1, 'k1');
    expect(repo.calls.single.$2, 63);
    // Today: no date sent, the phone's clock decides.
    expect(repo.calls.single.$3, isNull);
    expect(find.textContaining('Marked AED 63.00 as paid'), findsOneWidget);
  });

  testWidgets('another amount, and a payment already there is said so', (
    tester,
  ) async {
    final repo = _Repo(already: true);
    await _open(tester, repo, _card(min: 0));
    // No minimum known: no minimum to pick.
    expect(find.byKey(const Key('mark_paid_minimum')), findsNothing);
    await tester.tap(find.byKey(const Key('mark_paid_other')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('mark_paid_amount')), '400');
    await tester.pump();
    await tester.tap(find.byKey(const Key('mark_paid_save')));
    await tester.pumpAndSettle();
    expect(repo.calls.single.$2, 400);
    expect(find.textContaining('Already there'), findsOneWidget);
    expect(find.textContaining('Nothing new added'), findsOneWidget);
  });

  testWidgets('without a way to log it, the row is not shown', (tester) async {
    PulseTheme.useGoogleFonts = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: PulseTheme.light,
        home: Scaffold(body: PaymentDetails(_card())),
      ),
    );
    expect(find.byKey(const Key('mark_paid')), findsNothing);
  });
}
