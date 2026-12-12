import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens the floating "+" (`quick_add`) so its choices show: `quick_add_manual`
/// (type it), `quick_voice` (say it) and `assistant_button` (Ask Pulse).
/// Does nothing when they already show.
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
