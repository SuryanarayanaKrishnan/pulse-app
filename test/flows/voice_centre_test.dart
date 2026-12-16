import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;
import '../support/quick_actions.dart';

/// #509: the voice log sheet sat left of centre on an iPhone 15 Pro. The
/// sheet lines its content up at the start edge and each stage is only as
/// wide as its own words, so the mic, the words and Done hugged the left.
/// Here the mic, the hint and Done must sit on the screen's centre line,
/// within 1 px, on the common iPhone widths, in light and dark and at large
/// text.
void main() {
  Future<void> expectCentred(
    WidgetTester tester, {
    required Size size,
    bool dark = false,
    double textScale = 1.0,
  }) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      dark: dark,
      size: size,
      dpr: 1,
      textScale: textScale,
      overrides: [
        voiceRecognizerProvider.overrideWithValue(FakeVoiceRecognizer()),
      ],
    );
    await qaGuard(app, () async {
      await tapQuickAction(tester, 'quick_voice');
      await app.settle(6);
      expect(find.byKey(const Key('voice_listening')), findsOneWidget);
      final mid = size.width / 2;
      final parts = {
        'mic button': find.byIcon(Icons.mic_rounded),
        'listening stage': find.byKey(const Key('voice_listening')),
        'words': find.byKey(const Key('voice_words')),
        'Done': find.byKey(const Key('voice_done')),
      };
      for (final MapEntry(key: name, value: f) in parts.entries) {
        expect(f, findsOneWidget, reason: name);
        final x = tester.getCenter(f).dx;
        expect(
          (x - mid).abs(),
          lessThanOrEqualTo(1.0),
          reason:
              '$name centre at $x, screen centre at $mid '
              '(${size.width.toInt()} wide, ${dark ? 'dark' : 'light'}, '
              'text x$textScale)',
        );
      }
    });
    await shutDown(tester);
  }

  testWidgets('centred on iPhone 15 Pro, 393 x 852', (tester) async {
    await expectCentred(tester, size: const Size(393, 852));
  });

  testWidgets('centred on iPhone Pro Max, 430 x 932', (tester) async {
    await expectCentred(tester, size: const Size(430, 932));
  });

  testWidgets('centred on a small iPhone, 375 x 667', (tester) async {
    await expectCentred(tester, size: const Size(375, 667));
  });

  testWidgets('centred in dark at 393', (tester) async {
    await expectCentred(tester, size: const Size(393, 852), dark: true);
  });

  testWidgets('centred at large text (x1.3) at 393 and 430', (tester) async {
    await expectCentred(tester, size: const Size(393, 852), textScale: 1.3);
    await expectCentred(tester, size: const Size(430, 932), textScale: 1.3);
  });
}
