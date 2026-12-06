import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/app.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';

class _NoCards extends MockPulseRepository {
  _NoCards() : super(latency: Duration.zero);
  @override
  Future<List<CreditCard>> myCards() async => const [];
}

class _NoAccounts extends MockPulseRepository {
  _NoAccounts() : super(latency: Duration.zero);
  @override
  Future<List<BankAccount>> bankAccounts() async => const [];
}

Future<void> _pump(
  WidgetTester tester,
  String location, {
  MockPulseRepository? repo,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(
          repo ?? MockPulseRepository(latency: Duration.zero),
        ),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: PulseApp(initialLocation: location),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 3));
}

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  // surya, 2026-12-06: balances belong next to the cards you pay from.
  testWidgets('Cards > Wallet shows bank accounts and their balances', (
    tester,
  ) async {
    await _pump(tester, '/cards');
    final section = find.byKey(const Key('cards-accounts'));
    await _scrollTo(tester, section);
    expect(find.text('Your accounts'), findsOneWidget);
    expect(find.byKey(const Key('cards-accounts-balance')), findsOneWidget);
    expect(find.text('In this month'), findsOneWidget);
  });

  testWidgets('accounts show on Cards even with no cards yet', (tester) async {
    await _pump(tester, '/cards', repo: _NoCards());
    expect(find.text('No cards yet'), findsOneWidget);
    await _scrollTo(tester, find.byKey(const Key('cards-accounts')));
    expect(find.text('Your accounts'), findsOneWidget);
  });

  testWidgets('no accounts: Cards offers one row to add the first', (
    tester,
  ) async {
    await _pump(tester, '/cards', repo: _NoAccounts());
    await _scrollTo(tester, find.byKey(const Key('cards-add-account')));
    await tester.tap(find.byKey(const Key('cards-add-account')));
    await tester.pumpAndSettle();
    expect(find.text('Add an account'), findsWidgets);
  });

  testWidgets('Wealth > Bank and cash opens the same accounts list', (
    tester,
  ) async {
    await _pump(tester, '/wealth-section/cash');
    expect(find.text('Total balance'), findsOneWidget);
    expect(find.text('Your accounts'), findsOneWidget);
  });
}
