import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/widgets.dart';

import '../../qa/harness.dart';
import '../../qa/seed.dart';

void main() {
  setUp(() => AppClock.source = () => DateTime(2026, 12, 11, 10));
  tearDown(() => AppClock.source = DateTime.now);

  testWidgets('Home answers which card for everyday categories', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      size: const Size(1170, 5200),
    );
    await seedTypical(app);
    await app.settle(10);

    expect(find.byKey(const Key('which-card-answers')), findsOneWidget);
    final dining = find.byKey(const Key('which-card-answer-dining'));
    expect(dining, findsOneWidget);
    expect(
      find.descendant(of: dining, matching: find.textContaining('%')),
      findsOneWidget,
    );

    // A line opens the full answer with that category already chosen.
    await tester.ensureVisible(dining);
    await tester.tap(dining);
    await app.settle(6);
    final pill = tester.widget<Pill>(
      find.widgetWithText(Pill, 'Dining & Delivery'),
    );
    expect(pill.selected, isTrue);
    expect(tester.takeException(), isNull);
    await shutDown(tester);
  });

  testWidgets('a link with an unknown category falls back to groceries', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/which-card?category=nonsense',
      size: const Size(1170, 3000),
    );
    await seedTypical(app);
    await app.settle(6);
    expect(
      tester.widget<Pill>(find.widgetWithText(Pill, 'Groceries')).selected,
      isTrue,
    );
    await shutDown(tester);
  });
}
