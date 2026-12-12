import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';

import '../../qa/harness.dart';
import '../../qa/seed.dart';

void main() {
  testWidgets('first-run Home says what each setup step fills in', (
    tester,
  ) async {
    AppClock.source = () => DateTime(2026, 12, 11, 10);
    addTearDown(() => AppClock.source = DateTime.now);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/onboarding',
      size: const Size(786, 1704),
      dpr: 2,
    );
    await app.settle(6);
    expect(find.byKey(const Key('home-setup-card')), findsOneWidget);
    expect(find.byKey(const Key('home-setup-preview')), findsOneWidget);
    expect(find.text('Safe to spend today'), findsOneWidget);
    expect(find.text('Card bills and the card to use'), findsOneWidget);
    expect(
      find.textContaining('Needs your salary and payday.'),
      findsOneWidget,
    );

    // A row opens the step that fills it in.
    await tester.tap(find.byKey(const Key('home-preview-cards')));
    await app.settle(6);
    expect(find.text('Which cards do you hold?'), findsOneWidget);
    await shutDown(tester);
  });

  testWidgets('Home with data shows no preview', (tester) async {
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
    expect(find.byKey(const Key('home-setup-preview')), findsNothing);
    await shutDown(tester);
  });
}
