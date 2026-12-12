import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';

import '../../qa/harness.dart';
import '../../qa/seed.dart';

void main() {
  testWidgets('Home shows today\'s spending under Safe to spend', (
    tester,
  ) async {
    AppClock.source = () => DateTime(2026, 12, 11, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      size: const Size(786, 1704),
      dpr: 2,
    );
    await seedTypical(app);
    await app.settle(6);
    final line = find.byKey(const Key('hero_spent_today'));
    expect(line, findsOneWidget);
    expect(find.textContaining('Spent today: AED '), findsOneWidget);
    expect(find.textContaining('already taken off.'), findsOneWidget);
    await shutDown(tester);
  });
}
