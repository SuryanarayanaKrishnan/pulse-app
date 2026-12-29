import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/due_reminders.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/widgets.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/cards/due_days_sheet.dart';
import 'package:pulse/features/cards/quick_pick_sheet.dart';

import '../../qa/harness.dart';

/// #727 on screen: adding a card asks for its due day, says the reminder
/// dates in words, and a card with no bill never reads as paid.
void main() {
  for (final (scale, dark) in [(1.0, false), (2.0, false), (2.0, true)]) {
    testWidgets('add a card, give the due day, x$scale dark $dark', (
      tester,
    ) async {
      AppClock.source = () => DateTime(2026, 12, 11, 10);
      addTearDown(() => AppClock.source = DateTime.now);
      final reminders = RecordingReminders();
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/cards',
        size: const Size(750, 1334),
        dpr: 2,
        textScale: scale,
        dark: dark,
        overrides: [remindersProvider.overrideWithValue(reminders)],
      );
      showQuickPickCards(tester.element(find.byType(Navigator).last));
      await app.settle(8);
      await tester.tap(find.byType(ListRow).hitTestable().first);
      await app.settle(2);
      await tester.tap(find.text('Add 1 card'));
      await app.settle(8);

      expect(find.text('When is the bill due?'), findsOneWidget);
      final field = find.descendant(
        of: find.byKey(const Key('due_days_sheet')),
        matching: find.byType(TextField),
      );
      final save = find.byKey(const Key('due_days_save'));
      await tester.enterText(field, '45');
      await tester.ensureVisible(save);
      await app.settle(2);
      await tester.tap(save);
      await app.settle(2);
      expect(find.byKey(const Key('due_days_error')), findsOneWidget);
      await tester.enterText(field, '5');
      await app.settle(2);
      await tester.ensureVisible(save);
      await app.settle(2);
      await tester.tap(save);
      await app.settle(6);
      final yes = find.byKey(const Key('reminders-yes'));
      await tester.ensureVisible(yes);
      await app.settle(2);
      await tester.tap(yes);
      await app.settle(6);

      expect(
        find.text('Reminders on 2 Jan, 4 Jan and 5 Jan at 9 am.'),
        findsOneWidget,
      );
      expect(reminders.scheduled, hasLength(3));
      expect(find.textContaining('ill not in yet'), findsWidgets);
      expect(find.textContaining('Paid up'), findsNothing);
      expect(find.textContaining('Nothing owed'), findsNothing);
      final id = (await app.real(
        () => app.container.read(repositoryProvider).myCards(),
      )).single.id;
      final unknown = find.byKey(Key('card_glance_unknown_$id'));
      await tester.scrollUntilVisible(
        unknown,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(unknown, findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(app.errors.drain(), isEmpty);
      await shutDown(tester);
    });
  }

  test('the reminder line says only what will happen', () {
    final plan = planDueReminders([
      const DueCardInput(accountId: 'a', label: 'A', dueDay: 5),
      const DueCardInput(accountId: 'b', label: 'B', dueDay: 9),
    ], DateTime(2026, 12, 11, 10));
    expect(toDubaiDate(plan.first.at), const CalDate(2027, 1, 2));
    expect(dueRemindersText(plan, const {'zzz'}), isNull);
    expect(
      dueRemindersText(plan, const {'a', 'b'}),
      'Reminders set for 2 cards. The first is on 2 Jan at 9 am.',
    );
    expect(
      dueRemindersText(plan, const {'a'}, allowed: false),
      startsWith('Notifications are off'),
    );
  });
}
