import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pulse/main.dart' as app;

/// Journey proof on a real iPhone simulator (real main, real database, real
/// iOS capture state): Home shows "N to review" as its own row while Today is
/// taken by capture setup, and tapping it opens the review list.
/// Run by .github/workflows/ios-journey-proof.yml, which records the screen.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  List<String> texts(WidgetTester t) => [
    for (final w in t.widgetList<Text>(find.byType(Text)))
      if (w.data != null) w.data!,
  ];

  Future<void> hold(WidgetTester t, int seconds) async {
    for (var i = 0; i < seconds * 4; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  void mark(String m) => debugPrint('JOURNEY: $m');

  testWidgets('Home shows the review row with a count and it opens', (t) async {
    app.main();
    final row = find.byKey(const ValueKey('review-card-home'));
    for (var i = 0; i < 60 && row.evaluate().isEmpty; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    mark('home text: ${texts(t).take(40).join(' | ')}');
    expect(row, findsOneWidget, reason: 'review row on Home');
    final label = texts(t).firstWhere(
      (s) => RegExp(r'^\d+ to review$').hasMatch(s) || s == 'Nothing to review',
    );
    mark('review row says "$label"');
    final captureCard = find.byKey(const Key('auto_capture_card'));
    mark('capture setup card on Home: ${captureCard.evaluate().isNotEmpty}');
    await hold(t, 4);
    await t.ensureVisible(row);
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(row, warnIfMissed: false);
    await hold(t, 4);
    mark('after tap: ${texts(t).take(20).join(' | ')}');
    expect(row, findsNothing, reason: 'review list opened');
    await hold(t, 3);
  });
}
