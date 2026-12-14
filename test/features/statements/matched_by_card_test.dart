import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';
import 'package:pulse/features/statements/statements_screen.dart';

class _Repo extends MockPulseRepository {
  _Repo(this.list, this.recons) : super(latency: Duration.zero);
  final List<Statement> list;
  final Map<String, Reconciliation> recons;

  @override
  Future<List<Statement>> statements() async => list;

  @override
  Future<Reconciliation> reconciliation(String id) async => recons[id]!;
}

Statement _st(String id, String label, int month) => Statement(
  id: id,
  institution: 'enbd',
  accountId: label,
  accountLabel: label,
  parse: ParseStatus.parsed,
  recon: ReconStatus.matched,
  periodStart: DateTime(2026, month, 1),
  periodEnd: DateTime(2026, month, 28),
);

void main() {
  testWidgets('one tile per card from its latest statement', (tester) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(1170, 4800);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final line = ReconLine(
      date: DateTime(2026, 11, 3),
      description: 'NOON',
      amount: 10,
      transactionId: 't',
    );
    final repo = _Repo(
      [
        _st('old', 'SIB Cashback', 10),
        _st('new', 'SIB Cashback', 11),
        _st('e', 'ENBD Visa', 11),
      ],
      {
        'new': Reconciliation(
          statementId: 'new',
          status: ReconStatus.matched,
          linked: 49,
          matchedPercent: 98,
          added: [line, line],
        ),
        'e': Reconciliation(
          statementId: 'e',
          status: ReconStatus.matched,
          linked: 10,
          matchedPercent: 100,
        ),
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: const StatementsScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('matched_by_card')), findsOneWidget);
    expect(find.byKey(const Key('match_tile_new')), findsOneWidget);
    expect(find.byKey(const Key('match_tile_old')), findsNothing);
    expect(find.text('98%'), findsOneWidget);
    expect(find.text('2 missing'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('Nothing missing'), findsOneWidget);
  });

  // #440: card names were cut to one line ("Emirates NBD Cur…"), so two
  // cards from one bank could not be told apart.
  testWidgets('long card names get two lines, values stay aligned', (
    tester,
  ) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(393, 1600);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final repo = _Repo(
      [
        _st('a', 'Emirates NBD Current Account', 11),
        _st('b', 'Mashreq Cashback', 11),
      ],
      {
        'a': Reconciliation(
          statementId: 'a',
          status: ReconStatus.matched,
          linked: 10,
          matchedPercent: 98,
        ),
        'b': Reconciliation(
          statementId: 'b',
          status: ReconStatus.matched,
          linked: 10,
          matchedPercent: 100,
        ),
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: const StatementsScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    Finder inGrid(String text) => find.descendant(
      of: find.byKey(const Key('matched_by_card')),
      matching: find.text(text),
    );
    for (final name in ['Emirates NBD Current Account', 'Mashreq Cashback']) {
      final label = tester.widget<Text>(inGrid(name));
      expect(label.maxLines, 2, reason: name);
    }
    // The two-line label really renders taller than one line at 1.5x…
    final long = tester.getSize(inGrid('Emirates NBD Current Account'));
    expect(long.height, greaterThan(30));
    // …and the reserved height keeps both values on one baseline.
    final a = tester.getTopLeft(inGrid('98%'));
    final b = tester.getTopLeft(inGrid('100%'));
    expect(a.dy, closeTo(b.dy, 0.5));
    expect(tester.takeException(), isNull);
  });
}
