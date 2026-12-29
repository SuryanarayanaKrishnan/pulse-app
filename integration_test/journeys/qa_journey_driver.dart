import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/confirm_dialog.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/providers.dart';

import '../qa/qa_driver.dart';
import 'journey_driver.dart';

/// Runs journey bodies in the REAL app on a simulator or emulator, through
/// the release QA driver ([Qa]): real time, real database, real
/// notifications.
class QaJourneyDriver extends JourneyDriver {
  QaJourneyDriver(this.qa);
  final Qa qa;

  @override
  WidgetTester get tester => qa.t;

  @override
  ProviderContainer get container => qa.c;

  @override
  CalDate get today => toDubaiDate(AppClock.now());

  @override
  Future<T> real<T>(Future<T> Function() f) => f();

  @override
  Future<void> settle() => qa.wait(const Duration(milliseconds: 900));

  @override
  Future<bool> until(
    FutureOr<bool> Function() test, {
    Duration max = const Duration(seconds: 15),
  }) => qa.until(test, max: max);

  @override
  Future<void> go(String location) => qa.go(location);

  /// The list a finger would drag: the last vertical one that can be hit
  /// (a sheet's list when a sheet is open, else the page's).
  Finder get _list => find
      .byWidgetPredicate(
        (w) =>
            w is Scrollable &&
            axisDirectionToAxis(w.axisDirection) == Axis.vertical,
      )
      .hitTestable();

  @override
  Future<bool> reveal(Finder f) async {
    if (f.evaluate().isNotEmpty) return true;
    for (final dy in const [-300.0, 300.0]) {
      for (var i = 0; i < 14 && f.evaluate().isEmpty; i++) {
        final l = _list;
        if (l.evaluate().isEmpty) return false;
        await tester.drag(l.last, Offset(0, dy), warnIfMissed: false);
        await qa.wait(const Duration(milliseconds: 350));
      }
      if (f.evaluate().isNotEmpty) return true;
    }
    return f.evaluate().isNotEmpty;
  }

  @override
  Future<void> tap(Finder f, String what) async {
    if (f.evaluate().isEmpty) {
      // Give a screen that is still loading a moment before scrolling.
      if (!await qa.waitFor(f, max: const Duration(seconds: 3))) {
        await reveal(f);
      }
    }
    await qa.tap(f, what);
  }

  @override
  Future<void> type(Finder f, String text, String what) async {
    if (f.evaluate().isEmpty) await reveal(f);
    await qa.type(f, text, what);
  }

  @override
  Future<void> see(Finder f, String what) async {
    if (!await qa.waitFor(f, max: const Duration(seconds: 4))) {
      await reveal(f);
    }
    await qa.see(f, what);
  }

  @override
  Future<void> pickToday() async {
    final dialog = find.byType(DatePickerDialog);
    await qa.see(dialog, 'the date picker');
    await qa.tap(
      find.descendant(of: dialog, matching: find.text('OK')),
      'OK in the date picker',
    );
  }

  @override
  Future<void> pickDate(CalDate d) async {
    final dialog = find.byType(DatePickerDialog);
    await qa.see(dialog, 'the date picker');
    await qa.tap(
      find.descendant(of: dialog, matching: find.byIcon(Icons.edit_outlined)),
      'type a date (pencil in the date picker)',
    );
    String two(int n) => n.toString().padLeft(2, '0');
    await qa.type(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      '${two(d.month)}/${two(d.day)}/${d.year}',
      'the date',
    );
    await qa.tap(
      find.descendant(of: dialog, matching: find.text('OK')),
      'OK in the date picker',
    );
  }

  @override
  Future<void> confirm(String label) => qa.tap(
    find.descendant(of: find.byType(ConfirmDialog), matching: find.text(label)),
    '"$label" in the dialog',
  );

  @override
  Future<void> back() => qa.tap(find.byTooltip('Back').last, 'Back');

  @override
  Future<void> hideKeyboard() => qa.hideKeyboard();

  @override
  Future<void> shot(String step) => qa.shot(step);

  @override
  void note(String line) => qa.note(line);

  @override
  Future<Set<int>> pendingReminderIds() async {
    final r = container.read(remindersProvider);
    if (r is! LocalNotificationReminders) {
      throw TestFailure(
        'Reminders are switched off in this build (${r.runtimeType}), so '
        'no date can ever remind anyone.',
      );
    }
    await r.init();
    final pending = await FlutterLocalNotificationsPlugin()
        .pendingNotificationRequests();
    return {for (final p in pending) p.id};
  }

  @override
  String get screen => qa.screen;
}
