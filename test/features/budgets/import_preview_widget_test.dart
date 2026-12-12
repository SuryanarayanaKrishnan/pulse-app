// The import screen shows every payment before it comes in, and unticking
// one leaves it out. Synthetic fixture only.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/budgets/budget_import_screen.dart';

Uint8List _file(String name) =>
    File('test/fixtures/sheets/$name').readAsBytesSync();

void main() {
  testWidgets(
    'payments are listed with a count, and unticking one leaves it out',
    (tester) async {
      PulseTheme.useGoogleFonts = false;
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(
              MockPulseRepository(latency: Duration.zero),
            ),
            analyticsProvider.overrideWithValue(NoopAnalytics()),
            kvStoreProvider.overrideWithValue(MemoryKvStore()),
            sessionProvider.overrideWith(
              (ref) => SessionController(
                onboarded: true,
                signedIn: true,
                connected: true,
              ),
            ),
            sheetFetcherProvider.overrideWithValue(
              (_) async => _file('google_export.xlsx'),
            ),
          ],
          child: const PulseApp(initialLocation: '/budget-import'),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.enterText(
        find.byKey(const Key('import_link')),
        'https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789/edit',
      );
      await tester.tap(find.text('Read the sheet'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(seconds: 1));

      final row = find.byKey(const Key('import_payments'));
      await tester.scrollUntilVisible(row, 200);
      expect(row, findsOneWidget);
      int coming() {
        final t = tester
            .widgetList<Text>(
              find.descendant(of: row, matching: find.byType(Text)),
            )
            .map((w) => w.data ?? '')
            .firstWhere((s) => s.contains('coming in'));
        return int.parse(RegExp(r'(\d+) coming in').firstMatch(t)!.group(1)!);
      }

      final before = coming();
      expect(before, greaterThan(0));
      await tester.tap(row);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Payments to bring in'), findsOneWidget);
      final box = find.descendant(
        of: find.byKey(const Key('import_row_0')),
        matching: find.byType(Checkbox),
      );
      expect(tester.widget<Checkbox>(box).value, isTrue);
      await tester.ensureVisible(box);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(box);
      await tester.pump();
      expect(tester.widget<Checkbox>(box).value, isFalse);
      Navigator.of(tester.element(find.text('Payments to bring in'))).pop();
      await tester.pump(const Duration(milliseconds: 600));
      expect(coming(), before - 1);
    },
  );
}
