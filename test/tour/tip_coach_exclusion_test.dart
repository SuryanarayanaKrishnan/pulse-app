import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/tour/tab_tip.dart';
import 'package:pulse/features/tour/tour_progress.dart';

/// #438: Budget and Splits could show two first-visit teaching cards at
/// once — the one-line tab tip, then the walkthrough opening over it —
/// because the tip never checked whether the walkthrough was still due.
Future<void> _pump(WidgetTester tester, MemoryKvStore kv) async {
  PulseTheme.useGoogleFonts = false;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tourKvProvider.overrideWithValue(kv),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: MaterialApp(
        theme: PulseTheme.light,
        home: const Scaffold(
          body: TipDock(
            current: TipTab.budget,
            child: TabTip(tab: TipTab.budget, child: Text('Budget body')),
          ),
        ),
      ),
    ),
  );
  // Well past the tip's 900ms delay.
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('tip waits while the walkthrough is still due', (tester) async {
    final kv = MemoryKvStore()..data['tour.seen'] = '1';
    await _pump(tester, kv);
    expect(find.byKey(const Key('tab_tip')), findsNothing);
    expect(find.text(tabTipCopy[TipTab.budget]!), findsNothing);
  });

  testWidgets('tip shows once the walkthrough has been seen', (tester) async {
    final kv = MemoryKvStore()
      ..data['tour.seen'] = '1'
      ..data['coach.seen.budget'] = '1';
    await _pump(tester, kv);
    expect(find.byKey(const Key('tab_tip')), findsOneWidget);
    expect(find.text(tabTipCopy[TipTab.budget]!), findsOneWidget);
  });

  testWidgets('tip still shows before the intro tour', (tester) async {
    await _pump(tester, MemoryKvStore());
    expect(find.byKey(const Key('tab_tip')), findsOneWidget);
  });
}
