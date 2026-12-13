import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens the split pill's chevron (`quick_add`, #302) so its choices show:
/// `quick_add_manual` (type it), `quick_voice` (say it) and
/// `assistant_button` (Ask Pulse). The main segment (`quick_shortcut`)
/// runs the 1-tap shortcut instead. Does nothing when choices already show.
Future<void> openQuickActions(WidgetTester t) async {
  if (find.byKey(const Key('quick_voice')).evaluate().isNotEmpty) return;
  await t.tap(find.byKey(const Key('quick_add')));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

/// Taps one of the choices behind the "+", opening it first.
Future<void> tapQuickAction(WidgetTester t, String key) async {
  await openQuickActions(t);
  await t.tap(find.byKey(Key(key)));
}
