import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';

import '../../qa/harness.dart';
import '../../qa/seed.dart';

void main() {
  testWidgets('a flat month reads "No change", not a green +0.0%', (
    tester,
  ) async {
    AppClock.source = () => DateTime(2026, 12, 11, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/wealth',
      size: const Size(1170, 3000),
    );
    await seedTypical(app);
    await app.settle(10);
    expect(find.text('No change this month'), findsOneWidget);
    expect(find.text('+0.0% this month'), findsNothing);
    await shutDown(tester);
  });
}
