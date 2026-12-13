import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/data/recurring_providers.dart';

import 'recurring_widget_test.dart' show Rec, open, reveal;

/// "Detection is a draft, the user is boss": add a subscription by hand,
/// edit one Pulse found, say you stopped one, delete one, each showing
/// wherever recurring payments show.
void main() {
  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> addGym(WidgetTester tester, {String price = '199'}) async {
    await reveal(tester, find.byKey(const Key('rec_add')));
    await tester.tap(find.byKey(const Key('rec_add')));
    await settle(tester);
    expect(find.text('Add a subscription'), findsWidgets);
    await tester.enterText(
      find.byKey(const Key('sub_edit_name')),
      'Example Racquet Club',
    );
    await tester.enterText(find.byKey(const Key('sub_edit_price')), price);
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('sub_edit_save')));
    await tester.tap(find.byKey(const Key('sub_edit_save')));
    await settle(tester);
  }

  testWidgets('add a subscription: it shows in Upcoming and Subscriptions', (
    tester,
  ) async {
    await open(tester, Rec());
    await addGym(tester);
    expect(find.text('Add a subscription'), findsOneWidget); // the row only
    final series = await container(tester).read(recurringSeriesProvider.future);
    final club = series.singleWhere(
      (s) => s.merchant == 'Example Racquet Club',
    );
    expect(club.manual, isTrue);
    expect(club.typicalAmountMinor, 19900);
    expect(club.cadence, 'monthly');
    // Starts today: in the list of what is still to come.
    await reveal(tester, find.text('Example Racquet Club'));
    expect(find.text('Example Racquet Club'), findsOneWidget);
    // And in the Subscriptions view, with its yearly cost on the sheet.
    // Back to the top, where the view switch is.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await settle(tester);
    await tester.tap(find.text('Subscriptions'));
    await settle(tester);
    await reveal(tester, find.text('Example Racquet Club'));
    await tester.tap(find.text('Example Racquet Club'));
    await settle(tester);
    expect(find.textContaining('added by you'), findsOneWidget);
    expect(find.text('About AED 2,388 a year.'), findsOneWidget);
    expect(find.byKey(const Key('rec_stop_hint')), findsOneWidget);
    expect(find.byKey(const Key('rec_history_empty')), findsOneWidget);
  });

  testWidgets('a custom cadence: every 10 days', (tester) async {
    await open(tester, Rec());
    await reveal(tester, find.byKey(const Key('rec_add')));
    await tester.tap(find.byKey(const Key('rec_add')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const Key('sub_edit_name')),
      'Example Water',
    );
    await tester.enterText(find.byKey(const Key('sub_edit_price')), '30');
    await tester.ensureVisible(
      find.byKey(const Key('sub_edit_cadence_custom')),
    );
    await tester.tap(find.byKey(const Key('sub_edit_cadence_custom')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('sub_edit_every')));
    await tester.enterText(find.byKey(const Key('sub_edit_every')), '10');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('sub_edit_save')));
    await tester.tap(find.byKey(const Key('sub_edit_save')));
    await settle(tester);
    final series = await container(tester).read(recurringSeriesProvider.future);
    final water = series.singleWhere((s) => s.merchant == 'Example Water');
    expect(water.cadence, 'custom:10');
    expect(water.intervalDays, 10);
  });

  testWidgets('edit one Pulse found, then undo my changes', (tester) async {
    await open(tester, Rec());
    await reveal(tester, find.text('FitBox Gym'));
    await tester.tap(find.text('FitBox Gym'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('rec_edit')));
    await settle(tester);
    expect(find.text('Edit subscription'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('sub_edit_price')), '299');
    await tester.ensureVisible(
      find.byKey(const Key('sub_edit_cadence_half_yearly')),
    );
    await tester.tap(find.byKey(const Key('sub_edit_cadence_half_yearly')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('sub_edit_save')));
    await tester.tap(find.byKey(const Key('sub_edit_save')));
    await settle(tester);
    // The open sheet follows the edit.
    expect(find.text('AED 299'), findsOneWidget);
    expect(find.textContaining('Every 6 months'), findsWidgets);
    expect(find.textContaining('edited by you'), findsOneWidget);
    var gym = (await container(tester).read(recurringSeriesProvider.future))
        .singleWhere((s) => s.merchant == 'FitBox Gym');
    expect(gym.typicalAmountMinor, 29900);
    expect(gym.cadence, 'half_yearly');
    // Only what changed is the user's.
    final o = (await container(tester).read(recurringOverridesProvider.future))
        .single;
    expect(o.amountMinor, 29900);
    expect(o.name, isNull);

    await tester.ensureVisible(find.byKey(const Key('rec_reset')));
    await tester.tap(find.byKey(const Key('rec_reset')));
    await settle(tester);
    gym = (await container(tester).read(recurringSeriesProvider.future))
        .singleWhere((s) => s.merchant == 'FitBox Gym');
    expect(gym.typicalAmountMinor, 34900);
    expect(gym.cadence, 'monthly');
    expect(find.text('Back to what Pulse found'), findsOneWidget);
  });

  testWidgets('"I stopped it" takes it out of what is to come', (tester) async {
    await open(tester, Rec());
    await reveal(tester, find.text('FitBox Gym'));
    await tester.tap(find.text('FitBox Gym'));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('rec_stop')));
    await tester.tap(find.byKey(const Key('rec_stop')));
    await settle(tester);
    expect(find.textContaining('You stopped it'), findsOneWidget);
    expect(find.byKey(const Key('rec_resume')), findsOneWidget);
    final month = await container(tester).read(recurringMonthProvider.future);
    expect(month.items.where((i) => i.title == 'FitBox Gym'), isEmpty);
    final radar = await container(tester).read(subRadarProvider.future);
    expect(radar.items.where((i) => i.merchant == 'FitBox Gym'), isEmpty);

    // Still going after all.
    await tester.tap(find.byKey(const Key('rec_resume')));
    await settle(tester);
    final again = await container(tester).read(recurringMonthProvider.future);
    expect(again.items.where((i) => i.title == 'FitBox Gym'), isNotEmpty);
  });

  testWidgets('"I paused it": out until the day it starts again', (
    tester,
  ) async {
    await open(tester, Rec());
    await reveal(tester, find.text('FitBox Gym'));
    await tester.tap(find.text('FitBox Gym'));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('rec_pause')));
    await tester.tap(find.byKey(const Key('rec_pause')));
    await settle(tester);
    expect(find.textContaining('How long is'), findsOneWidget);
    await tester.tap(find.byKey(const Key('rec_pause_2')));
    await settle(tester);
    expect(find.textContaining('Paused until'), findsWidgets);
    expect(find.text('It started again'), findsOneWidget);
    final c = container(tester);
    final gym = (await c.read(recurringSeriesProvider.future))
        .singleWhere((s) => s.merchant == 'FitBox Gym');
    expect(gym.stopped, isTrue);
    expect(gym.pausedUntil, isNotNull);
    final month = await c.read(recurringMonthProvider.future);
    expect(month.items.where((i) => i.title == 'FitBox Gym'), isEmpty);

    // It started again early: back in what is to come, no pause kept.
    await tester.tap(find.byKey(const Key('rec_resume')));
    await settle(tester);
    final back = (await c.read(recurringSeriesProvider.future))
        .singleWhere((s) => s.merchant == 'FitBox Gym');
    expect(back.stopped, isFalse);
    expect(back.pausedUntil, isNull);
  });

  testWidgets('the Stopped row lists what you stopped', (tester) async {
    await open(tester, Rec());
    final c = container(tester);
    final gym = (await c.read(recurringSeriesProvider.future))
        .singleWhere((s) => s.merchant == 'FitBox Gym');
    await c.read(recurringOverridesProvider.notifier).setStopped(gym, true);
    await settle(tester);
    await reveal(tester, find.byKey(const Key('rec_stopped')));
    expect(find.text('1 you stopped'), findsOneWidget);
    await tester.tap(find.byKey(const Key('rec_stopped')));
    await settle(tester);
    expect(find.byKey(Key('rec_stopped_${gym.key}')), findsOneWidget);
    await tester.tap(find.text('Still going'));
    await settle(tester);
    final back = (await c.read(recurringSeriesProvider.future))
        .singleWhere((s) => s.merchant == 'FitBox Gym');
    expect(back.stopped, isFalse);
    expect(await c.read(recurringOverridesProvider.future), isEmpty);
  });

  testWidgets('delete a hand-added one, then Undo', (tester) async {
    await open(tester, Rec());
    await addGym(tester);
    await reveal(tester, find.text('Example Racquet Club'));
    await tester.tap(find.text('Example Racquet Club'));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('rec_delete')));
    await tester.tap(find.byKey(const Key('rec_delete')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('rec_delete_confirm')));
    await settle(tester);
    final c = container(tester);
    expect(
      (await c.read(recurringSeriesProvider.future))
          .where((s) => s.merchant == 'Example Racquet Club'),
      isEmpty,
    );
    expect(find.text('Example Racquet Club deleted'), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
    await settle(tester);
    expect(
      (await c.read(recurringSeriesProvider.future))
          .where((s) => s.merchant == 'Example Racquet Club'),
      hasLength(1),
    );
  });
}
