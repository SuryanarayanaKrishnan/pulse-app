import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';

/// What a journey body needs from whoever runs it: the real app on an
/// iPhone simulator or an Android emulator (integration_test/journeys_test.dart
/// through `QaJourneyDriver`), or the same app pumped in a widget test
/// (test/wealth_insurance/device_journeys/). One body, two runners, so a
/// logic mistake in a journey shows up on the dev machine before CI.
///
/// Every step is what a person does: open a tab, tap, type, pick a date.
/// Reads of the database (to check what was saved) go through [real].
abstract class JourneyDriver {
  WidgetTester get tester;

  /// The app's Riverpod container (the real one on a device).
  ProviderContainer get container;

  /// Today in Dubai, as the app sees it.
  CalDate get today;

  /// Runs real async work (the database) and returns its result.
  Future<T> real<T>(Future<T> Function() f);

  /// Lets the screen catch up after a change.
  Future<void> settle();

  /// Polls [test] until it is true (or [max] passes); returns the last
  /// answer.
  Future<bool> until(
    FutureOr<bool> Function() test, {
    Duration max = const Duration(seconds: 15),
  });

  /// Opens a screen the way a link or a tab does.
  Future<void> go(String location);

  /// Scrolls the top list until [f] is built, then taps it.
  Future<void> tap(Finder f, String what);

  Future<void> tapKey(String key, {String? what}) =>
      tap(find.byKey(Key(key)), what ?? '"$key"');

  /// Types [text] into the field [f], as the keyboard does.
  Future<void> type(Finder f, String text, String what);

  Future<void> typeKey(String key, String text) =>
      type(find.byKey(Key(key)), text, '"$key" field');

  /// Waits for [f] and fails with what was on screen when it never shows.
  Future<void> see(Finder f, String what);

  /// Scrolls the top list until [f] is built; true when it was found.
  Future<bool> reveal(Finder f);

  /// Accepts the open date picker's own suggestion (today).
  Future<void> pickToday();

  /// Picks [d] in the open date picker by typing it.
  Future<void> pickDate(CalDate d);

  /// Presses [label] in the open confirm dialog.
  Future<void> confirm(String label);

  /// Back from a pushed page.
  Future<void> back();

  Future<void> hideKeyboard();

  /// Proof for the run (a simulator screenshot on a device).
  Future<void> shot(String step);

  /// A line for the run's notes.
  void note(String line);

  /// Ids of reminders waiting to fire (on a device: the system's pending
  /// notifications).
  Future<Set<int>> pendingReminderIds();

  /// Text on screen now, for failure messages.
  String get screen;
}
