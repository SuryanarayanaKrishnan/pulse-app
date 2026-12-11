import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';

import '../../qa/harness.dart';
import '../../qa/seed.dart';

void main() {
  testWidgets('Cards hero names the next card and what is due on it', (
    tester,
  ) async {
    AppClock.source = () => DateTime(2026, 12, 11, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/cards',
      size: const Size(786, 1704),
      dpr: 2,
    );
    await seedTypical(app);
    await app.settle(8);
    final line = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          (w.data ?? '').startsWith('Next: ') &&
          (w.data ?? '').contains('AED'),
    );
    expect(line, findsOneWidget);
    final text = tester.widget<Text>(line).data!;
    // "Next: FAB Cashback, AED 2,350 on 5 Jan": card, amount, then when.
    expect(
      text,
      matches(RegExp(r'^Next: .+, AED [\d,]+ (today|tomorrow|on \d+ \w+)$')),
    );
    await shutDown(tester);
  });
}
