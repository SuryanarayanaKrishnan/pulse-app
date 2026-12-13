import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/utils/app_clock.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// The "+" belongs on the five tabs only. A screen pushed on top of a tab
/// (Budget > Import my sheet) kept the tab's address, so the "+" sat over
/// the Import screen (iPhone import proof, 2026-12-13).
void main() {
  setUp(() {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 12, 9);
    addTearDown(() => AppClock.source = prev);
  });

  for (final (tab, pushed) in [
    (Routes.budget, Routes.budgetImport),
    (Routes.home, Routes.budgetImport),
  ]) {
    testWidgets('no + on $pushed pushed over $tab, and back on $tab after', (
      tester,
    ) async {
      final app = await launchApp(tester, data: QaData.demo, location: tab);
      await qaGuard(app, () async {
        final add = find.byKey(const Key('quick_add'));
        expect(add, findsOneWidget);
        GoRouter.of(rootNavigatorKey.currentContext!).push(pushed);
        await app.settle(8);
        expect(add, findsNothing, reason: '+ over $pushed');
        GoRouter.of(rootNavigatorKey.currentContext!).pop();
        await app.settle(8);
        expect(add, findsOneWidget, reason: '+ back on $tab');
      });
    });
  }
}
