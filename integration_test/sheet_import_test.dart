import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/budgets/budget_import_screen.dart';
import 'package:pulse/main.dart' as app;

import 'google_export_fixture.g.dart';

/// The real app on an iPhone simulator: import a budget from a Google Sheets
/// link, check where each line goes, import, and see the Budget tab.
///
/// * A private sheet's link really goes to Google, and the screen says what
///   to do next.
/// * Nobody can share a real sheet with a simulator, so one made-up sheet id
///   hands back a synthetic workbook shaped like a real Google export
///   (dates as month headers, GROUP TOTAL rows, Splits and Investments tabs).
///   Everything after the download is the real app.
///
/// .github/workflows/ios-sheet-import-proof.yml runs it while recording.
const _fixtureId = 'SyntheticBudgetSheet0000000000000000000000';

void _mark(String what) => debugPrint(
  'SHEET-IMPORT-PROOF ${DateTime.now().millisecondsSinceEpoch} $what',
);

Future<void> _pause(WidgetTester t, int ms) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _until(WidgetTester t, Finder f, {int seconds = 30}) async {
  for (var i = 0; i < seconds * 5; i++) {
    await t.pump(const Duration(milliseconds: 200));
    if (f.evaluate().isNotEmpty) return;
  }
  fail('never appeared: $f');
}

Future<void> _reveal(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(
    f,
    250,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 60,
  );
  await Scrollable.ensureVisible(t.element(f), alignment: 0.3);
  await _pause(t, 500);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('import a budget from a Google Sheets link', (tester) async {
    // Someone already set up, on their own (empty) ledger: not the demo.
    final kv = SharedPrefsKvStore();
    for (final k in [
      'session.onboarded',
      'session.sign_in_skipped',
      'session.connected',
    ]) {
      await kv.write(k, '1');
    }
    await kv.write('session.demo', '0');
    await kv.write('start.choice', 'fresh');
    debugSheetFetcher = (id) async => id == _fixtureId
        ? Uint8List.fromList(base64.decode(googleExportXlsxBase64))
        : fetchSheetFromGoogle(id);

    app.main();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(seconds: 1));
      if (i >= 6 && rootNavigatorKey.currentContext != null) break;
    }
    final root = rootNavigatorKey.currentContext!;
    final c = ProviderScope.containerOf(root);
    _mark('app open');

    // Budget tab > Manage > Import my sheet, the way a person gets there.
    GoRouter.of(root).go(Routes.budget);
    await _pause(tester, 1500);
    GoRouter.of(root).push(Routes.budgetImport);
    await _until(tester, find.byKey(const Key('import_link')));
    _mark('import screen');
    await _pause(tester, 1500);

    // 1. A private sheet: the real request to Google.
    await tester.enterText(
      find.byKey(const Key('import_link')),
      'https://docs.google.com/spreadsheets/d/1PrivateSheetPrivateSheetPrivate0000000/edit?usp=sharing',
    );
    await _pause(tester, 800);
    await tester.tap(find.text('Read the sheet'));
    // Google answers in seconds; a stalled connection gives up after 15 s
    // and a slow answer after 30 s, each with its own message, so 50 s is
    // always enough to see which one happened.
    await _until(tester, find.byKey(const Key('import_error')), seconds: 50);
    final err = tester
        .widget<Text>(find.byKey(const Key('import_error')))
        .data!;
    _mark('private link: $err');
    expect(err, contains('private'));
    await _reveal(tester, find.byKey(const Key('import_error')));
    await _pause(tester, 3000);

    // 2. A shared sheet's link.
    await _reveal(tester, find.byKey(const Key('import_link')));
    await tester.enterText(
      find.byKey(const Key('import_link')),
      'https://docs.google.com/spreadsheets/d/$_fixtureId/edit#gid=0',
    );
    await _pause(tester, 800);
    await tester.tap(find.text('Read the sheet'));
    await _until(tester, find.byKey(const Key('import_apply')));
    _mark('mapping shown');
    await _pause(tester, 2500);

    // Every budget line is there, with its monthly amount; no GROUP TOTAL,
    // nothing from the Investments or Splits tabs.
    for (final l in [
      'Rent',
      'Phone bill',
      'Groceries',
      'Parking',
      'Eating out',
      'Vitamins',
    ]) {
      await _reveal(tester, find.byKey(Key('map_$l')));
      _mark('line $l');
    }
    expect(
      find.byKey(const Key('map_GROUP TOTAL'), skipOffstage: false),
      findsNothing,
    );
    expect(
      find.byKey(const Key('map_Index fund'), skipOffstage: false),
      findsNothing,
    );
    expect(
      find.textContaining('AED 3,000 a month', skipOffstage: false),
      findsOneWidget,
    );
    await _pause(tester, 1500);

    await tester.tap(find.byKey(const Key('import_apply')));
    // Back on the Budget tab once the import screen closes.
    for (var i = 0; i < 150; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      if (find.byKey(const Key('import_apply')).evaluate().isEmpty) break;
    }
    expect(find.byKey(const Key('import_apply')), findsNothing);
    _mark('imported');
    await _pause(tester, 3000);

    // The Budget tab now holds the sheet's monthly budget.
    final plan = await tester.runAsync(() => c.read(budgetPlanProvider.future));
    _mark('plan planned=${plan!.plannedMinor} rows=${plan.rows.length}');
    expect(plan.plannedMinor, 443000);
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -350));
      await _pause(tester, 1500);
      _mark('budget tab scroll $i');
    }
    _mark('done');
    debugSheetFetcher = null;
  });
}
