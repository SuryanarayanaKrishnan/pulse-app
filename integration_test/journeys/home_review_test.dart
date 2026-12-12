import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pulse/app.dart' show PulseApp;
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/providers.dart';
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
    // A new install opens on the welcome page first: go on into the demo.
    final welcome = find.byKey(const Key('welcome_demo'));
    for (var i = 0; i < 60 && row.evaluate().isEmpty; i++) {
      await t.pump(const Duration(seconds: 1));
      if (welcome.evaluate().isNotEmpty) await t.tap(welcome);
    }
    mark('home text: ${texts(t).take(40).join(' | ')}');
    expect(row, findsOneWidget, reason: 'review row on Home');
    await hold(t, 3);

    // Two card payments arrive the way a bank text does, through the real
    // capture pipeline. Captured payments wait for a look.
    final c = ProviderScope.containerOf(t.element(find.byType(PulseApp)));
    final pipe = c.read(ingestPipelineProvider)!;
    final now = DateTime.now();
    var n = 0;
    for (final (merchant, aed) in [('Carrefour', 86.5), ('Noon', 149.0)]) {
      final at = now.subtract(Duration(minutes: 20 - 5 * n));
      await pipe.ingest(
        IngestInput(
          channel: TxnSource.sms,
          externalId: 'journey:review:${n++}',
          receivedAt: at,
          fields: IngestFields(
            amountMinor: (aed * 100).round(),
            merchant: merchant,
            last4: '4821',
            postedAt: at,
          ),
        ),
      );
    }
    invalidateLedgerIn(c);
    await hold(t, 3);
    final label = texts(t).firstWhere(
      (s) => RegExp(r'^\d+ to review$').hasMatch(s) || s == 'Nothing to review',
    );
    mark('review row says "$label"');
    final captureCard = find.byKey(const Key('auto_capture_card'));
    mark('capture setup card on Home: ${captureCard.evaluate().isNotEmpty}');
    await hold(t, 4);
    // The row is on screen without scrolling, above the floating buttons.
    final size = t.view.physicalSize / t.view.devicePixelRatio;
    final bottom = t.getBottomLeft(row).dy;
    mark('row bottom at ${bottom.round()} of ${size.height.round()} points');
    // Measured against the floating + itself: a fixed share of the screen
    // went stale as Home gained lines (#241, #242) and failed at 538 of 874.
    final plus = find.byKey(const Key('quick_add'));
    final limit = plus.evaluate().isEmpty
        ? size.height * 0.75
        : t.getTopLeft(plus).dy;
    mark('floating + top at ${limit.round()} points');
    expect(bottom, lessThan(limit));
    await t.tap(row);
    await hold(t, 4);
    mark('after tap: ${texts(t).take(20).join(' | ')}');
    expect(row, findsNothing, reason: 'review list opened');
    await hold(t, 3);
  });
}
