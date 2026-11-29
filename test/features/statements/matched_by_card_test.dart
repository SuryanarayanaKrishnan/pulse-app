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
}
