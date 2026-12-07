import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pulse/main.dart' as app;

/// The whole voice journey in the REAL app on an iPhone simulator, through
/// the real microphone: tap the mic, a recorded sentence plays into the
/// simulator's microphone (a virtual audio cable on the Mac, driven by
/// tool/voice_e2e_player.sh), Pulse's own model hears it, the payment is
/// saved and "Recorded" shows what was saved and what was heard.
///
/// Run by .github/workflows/ios-voice-e2e.yml with
/// --dart-define=DEV_SKIP_ONBOARDING=true (own household, not the demo).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> wait(WidgetTester t, Duration d) async {
    final end = DateTime.now().add(d);
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<bool> waitFor(WidgetTester t, Finder f, Duration max) async {
    final end = DateTime.now().add(max);
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 250));
      if (f.evaluate().isNotEmpty) return true;
    }
    return false;
  }

  String textOf(WidgetTester t, Key k) {
    final f = find.byKey(k);
    if (f.evaluate().isEmpty) return '';
    return t.widget<Text>(f).data ?? '';
  }

  testWidgets('say a payment into the real microphone, it is recorded', (
    t,
  ) async {
    app.main();
    expect(
      await waitFor(
        t,
        find.byKey(const Key('quick_voice')),
        const Duration(seconds: 40),
      ),
      isTrue,
      reason: 'home with the mic button',
    );
    await wait(t, const Duration(seconds: 2));
    final tmp = (await t.runAsync(getTemporaryDirectory))!;

    Future<Map<String, String>> say(String clip) async {
      await t.tap(find.byKey(const Key('quick_voice')));
      expect(
        await waitFor(
          t,
          find.byKey(const Key('voice_words')),
          const Duration(seconds: 10),
        ),
        isTrue,
        reason: 'listening sheet for $clip',
      );
      // Give the model a moment to load, then ask the Mac to play the clip.
      await wait(t, const Duration(milliseconds: 1500));
      await t.runAsync(
        () => File('${tmp.path}/pulse_play_$clip').writeAsString(clip),
      );
      final done = await waitFor(
        t,
        find.byKey(const Key('voice_recorded')).hitTestable(),
        const Duration(seconds: 40),
      );
      final shown = {
        'clip': clip,
        'recorded': '$done',
        'headline': textOf(t, const Key('voice_headline')),
        'split': textOf(t, const Key('voice_split')),
        'heard': textOf(t, const Key('voice_heard')),
        'words': textOf(t, const Key('voice_words')),
        'category': find
            .descendant(
              of: find.byKey(const Key('voice_category')),
              matching: find.byType(Text),
            )
            .evaluate()
            .map((e) => (e.widget as Text).data)
            .join(),
      };
      // ignore: avoid_print
      print('PROOF voice_e2e $shown');
      // Let "Recorded" close by itself, as it does for a person.
      await waitFor(
        t,
        find.byKey(const Key('quick_voice')).hitTestable(),
        const Duration(seconds: 8),
      );
      await wait(t, const Duration(seconds: 2));
      return shown;
    }

    final carrefour = await say('carrefour');
    expect(carrefour['recorded'], 'true', reason: '$carrefour');
    expect(carrefour['headline'], contains('50'));
    expect(carrefour['headline'], contains('Carrefour'));

    final dtf = await say('dintaifung');
    expect(dtf['recorded'], 'true', reason: '$dtf');
    expect(dtf['headline'], contains('50'));
    expect(
      dtf['headline'].toString().toLowerCase().replaceAll(' ', ''),
      contains('dintaifung'),
    );
    expect(dtf['split'], contains('KP'));
    expect(dtf['category'], contains('Dining'));

    final vox = await say('voxsplit');
    expect(vox['recorded'], 'true', reason: '$vox');
    expect(vox['headline'], contains('100'));
    expect(vox['split'], contains('KP'));

    final sham1 = await say('setalsham');
    expect(sham1['recorded'], 'true', reason: '$sham1');
    expect(sham1['headline'], contains('100'));
    expect(sham1['headline'], isNot(contains('108')));
  });
}
