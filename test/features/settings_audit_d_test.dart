// UI audit thread D (Settings/connections/statements/sync/privacy): the
// empty and off states must say so honestly and always offer a next step.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/statements/statements_screen.dart';

import 'household/household_widget_test.dart' show Rig, pumpApp, reveal;

void main() {
  testWidgets('empty statements: no Close button, no false "all match"',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [statementsProvider.overrideWith((ref) async => [])],
        child: MaterialApp(
          theme: PulseTheme.light,
          home: const StatementsScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('No statements yet.'), findsOneWidget);
    expect(find.byKey(const Key('statements_empty_close_note')),
        findsOneWidget);
    expect(find.textContaining('Close '), findsNothing);
    expect(
        find.text('Every statement matches what Pulse captured.'),
        findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('sync without backup offers the backup step, not a dead end',
      (tester) async {
    await pumpApp(tester, Rig(), '/sync');
    final cta = find.byKey(const Key('sync_turn_on_backup'));
    await reveal(tester, cta);
    expect(cta, findsOneWidget);
    expect(find.text('Turn on encrypted backup'), findsOneWidget);
  });

  testWidgets('privacy "stays on this phone" copy is not truncated',
      (tester) async {
    await pumpApp(tester, Rig(), '/privacy');
    final t = tester.widget<Text>(
      find.textContaining('never uploaded').first,
    );
    // Null maxLines means unlimited (#442): stronger than the old 5-line cap.
    expect(t.maxLines == null || t.maxLines! >= 5, isTrue,
        reason: 'trust copy must render in full, not ellipsise at 2 lines');
  });

  testWidgets('Look shows the real app-lock state (off by default)',
      (tester) async {
    await pumpApp(tester, Rig(), '/settings/look');
    expect(find.textContaining('App lock off'), findsOneWidget);
    expect(find.textContaining('Face ID on'), findsNothing);
  });

  testWidgets('a failed Shortcut payment offers the setup guide',
      (tester) async {
    await pumpApp(tester, Rig(), '/apple-ingest?merchant=Synthetic');
    expect(find.text('Could not read that payment'), findsOneWidget);
    expect(find.byKey(const Key('apple_ingest_setup_guide')), findsOneWidget);
  });
}
