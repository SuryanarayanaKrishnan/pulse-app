import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';
import 'package:pulse/features/statements/statements_screen.dart';

class _Repo extends MockPulseRepository {
  _Repo(this.recon) : super(latency: Duration.zero);
  Reconciliation recon;
  final calls = <String>[];

  @override
  Future<Reconciliation> reconciliation(String statementId) async => recon;

  @override
  Future<void> keepCapturedTransaction(String txId, {bool keep = true}) async {
    calls.add('keep $txId');
    recon = _without(txId);
  }

  @override
  Future<void> deleteTransaction(String txId) async {
    calls.add('remove $txId');
    recon = _without(txId);
  }

  @override
  Future<void> restoreTransaction(String txId) async {
    calls.add('restore $txId');
  }

  @override
  Future<void> mergeStatementDuplicate({
    required String capturedId,
    required String statementRowId,
  }) async {
    calls.add('merge $capturedId $statementRowId');
    recon = Reconciliation(
      statementId: recon.statementId,
      status: ReconStatus.matched,
      linked: recon.linked + 1,
      matchedPercent: 100,
    );
  }

  Reconciliation _without(String id) => Reconciliation(
    statementId: recon.statementId,
    status: ReconStatus.matched,
    linked: recon.linked,
    matchedPercent: recon.matchedPercent,
    capturedOnly: [
      for (final l in recon.capturedOnly)
        if (l.transactionId != id) l,
    ],
  );
}

void main() {
  final statement = Statement(
    id: 's1',
    institution: 'enbd',
    accountLabel: 'Emirates NBD',
    parse: ParseStatus.parsed,
    recon: ReconStatus.matched,
    periodStart: DateTime(2026, 3, 1),
    periodEnd: DateTime(2026, 3, 31),
  );

  Future<_Repo> open(WidgetTester tester, Reconciliation r) async {
    PulseTheme.useGoogleFonts = false;
    tester.view.physicalSize = const Size(1170, 4800);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = _Repo(r);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [repositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: Scaffold(body: ReconciliationSheet(statement: statement)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    return repo;
  }

  ReconLine line(String id, String name, double amount, {int day = 12}) =>
      ReconLine(
        date: DateTime(2026, 3, day),
        description: name,
        amount: amount,
        transactionId: id,
      );

  testWidgets('says "98% matched" with the missing and extra counts', (
    tester,
  ) async {
    await open(
      tester,
      Reconciliation(
        statementId: 's1',
        status: ReconStatus.matched,
        linked: 49,
        matchedPercent: 98,
        added: [line('a1', 'NOON.COM', 238)],
        capturedOnly: [line('c1', 'Ghost Shop', 777)],
      ),
    );
    expect(find.text('98% matched'), findsOneWidget);
    expect(find.text('1 missing · 1 extra'), findsOneWidget);
    expect(
      find.text('Missed by capture, added from the statement'),
      findsOneWidget,
    );
    expect(find.text('Captured, not on the statement'), findsOneWidget);
  });

  testWidgets('nothing else captured: no percentage, a plain explanation', (
    tester,
  ) async {
    await open(
      tester,
      Reconciliation(
        statementId: 's1',
        status: ReconStatus.matched,
        added: [line('a1', 'NOON.COM', 238)],
      ),
    );
    expect(find.textContaining('% matched'), findsNothing);
    expect(find.textContaining('statement is your record'), findsOneWidget);
  });

  testWidgets('Remove and Keep fix an extra in one tap', (tester) async {
    final repo = await open(
      tester,
      Reconciliation(
        statementId: 's1',
        status: ReconStatus.matched,
        linked: 10,
        matchedPercent: 83,
        capturedOnly: [
          line('c1', 'Ghost Shop', 777),
          line('c2', 'Old Cafe', 40),
        ],
      ),
    );
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('recon_extra_c1')),
        matching: find.text('Remove'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(repo.calls, ['remove c1']);
    expect(find.text('Ghost Shop'), findsNothing);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('recon_extra_c2')),
        matching: find.text('Keep'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(repo.calls, ['remove c1', 'keep c2']);
    expect(find.text('Old Cafe'), findsNothing);
    expect(find.text('Nothing missing, nothing extra'), findsOneWidget);
  });

  testWidgets('"Same purchase" merges the pair', (tester) async {
    final repo = await open(
      tester,
      Reconciliation(
        statementId: 's1',
        status: ReconStatus.matched,
        linked: 5,
        matchedPercent: 83,
        added: [line('a1', 'AMAZON.AE', 103)],
        capturedOnly: [line('c1', 'Amazon', 100, day: 11)],
        merges: [
          ReconMerge(
            statementLine: line('a1', 'AMAZON.AE', 103, day: 12),
            captured: line('c1', 'Amazon', 100, day: 11),
            why: 'Amount differs slightly (card conversion or rounding)',
          ),
        ],
      ),
    );
    // The pair is shown once, under the merge prompt, not again as extra.
    expect(find.text('Probably the same purchase'), findsOneWidget);
    expect(find.text('Captured, not on the statement'), findsNothing);
    await tester.tap(find.text('Same purchase'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(repo.calls, ['merge c1 a1']);
    expect(find.text('100% matched'), findsOneWidget);
  });
}
