// Renders Log by voice (Home with the mic, listening, Recorded, split) to PNG.
// Skipped unless SCREENS_DIR is set:
//
//   SCREENS_DIR=/mnt/project-files/audit/voice flutter test test/screens/voice_screens_test.dart
@TestOn('vm')
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

import '../flows/flow_harness.dart' show dubai;
import '../qa/harness.dart';
import '../support/quick_actions.dart';

final _dir = Platform.environment['SCREENS_DIR'];

void main() {
  for (final dark in [false, true]) {
    testWidgets('voice screens, ${dark ? 'dark' : 'light'}', (tester) async {
      final prev = AppClock.source;
      AppClock.source = () => dubai(2026, 12, 5, 9);
      addTearDown(() => AppClock.source = prev);
      final mic = FakeVoiceRecognizer();
      final app = await launchApp(
        tester,
        data: QaData.empty,
        location: '/home',
        dark: dark,
        size: const Size(1170, 2532),
        overrides: [voiceRecognizerProvider.overrideWithValue(mic)],
      );
      Future<void> shot(String name) async {
        await tester.pump(const Duration(milliseconds: 700));
        await tester.runAsync(() async {
          final view = tester.binding.renderViews.first;
          final layer = view.debugLayer! as OffsetLayer;
          // The root layer is in physical pixels (1170 x 2532).
          final img = await layer.toImage(
            Offset.zero & (view.size * 3),
            pixelRatio: 2 / 3,
          );
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          final f = File('$_dir/${dark ? 'dark' : 'light'}_$name.png');
          await f.create(recursive: true);
          await f.writeAsBytes(data!.buffer.asUint8List());
        });
      }

      await shot('1_home');
      await tapQuickAction(tester, 'quick_voice');
      await app.settle(6);
      mic.sayPartial('100 aed at vox split');
      await app.settle(2);
      await shot('2_listening');
      mic.say('100 aed at vox split with kp equally');
      await app.settle(4);
      await shot('3_recorded_split');
      await tester.tap(find.byKey(const Key('voice_again')));
      await app.settle(6);
      mic.say('50 aed in carrefour');
      await app.settle(4);
      await shot('4_recorded');
      await tester.tap(find.byKey(const Key('voice_again')));
      await app.settle(6);
      mic.say('20 dollars at amazon');
      await app.settle(4);
      await shot('5_check');
      await shutDown(tester);
    }, skip: _dir == null);
  }
}
