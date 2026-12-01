import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/capture_health.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/features/wallet/wallet_sections.dart';

Future<void> _pump(WidgetTester tester, CaptureHealth h, Brightness b) async {
  PulseTheme.useGoogleFonts = false;
  await tester.pumpWidget(
    MaterialApp(
      theme: b == Brightness.dark ? PulseTheme.dark : PulseTheme.light,
      home: Scaffold(body: CaptureHealthRow(capture: h)),
    ),
  );
}

void main() {
  testWidgets('amber dot and hint when a path went quiet', (tester) async {
    await _pump(
      tester,
      const CaptureHealth(
        CaptureHealthLevel.attention,
        source: TxSource.sms,
        silentDays: 9,
        hint: 'No SMS from ENBD in 9 days, is forwarding still on?',
      ),
      Brightness.light,
    );
    expect(find.byKey(const Key('capture_dot_amber')), findsOneWidget);
    expect(find.textContaining('is forwarding still on?'), findsOneWidget);
  });

  testWidgets('green dot when healthy, in dark mode too', (tester) async {
    await _pump(
      tester,
      const CaptureHealth(
        CaptureHealthLevel.healthy,
        source: TxSource.sms,
        silentDays: 2,
      ),
      Brightness.dark,
    );
    expect(find.byKey(const Key('capture_dot_green')), findsOneWidget);
    expect(
      find.text('Capturing normally, last SMS 2 days ago'),
      findsOneWidget,
    );
  });

  testWidgets('shows nothing while still learning', (tester) async {
    await _pump(
      tester,
      const CaptureHealth(CaptureHealthLevel.learning),
      Brightness.light,
    );
    expect(find.byKey(const Key('capture_health_row')), findsNothing);
  });
}
