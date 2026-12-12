import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pulse/features/voice/offline_voice_recognizer.dart';
import 'package:pulse/main.dart' as app;

/// The whole voice journey in the REAL app on an iPhone simulator: tap the
/// mic, a recorded sentence is heard, Pulse's own model reads it, the
/// payment is saved and "Recorded" shows what was saved and what was heard.
///
/// The sentences reach the app one of two ways:
/// - `VOICE_E2E_CLIPS=<folder on the Mac>`: each clip streams in, in real
///   time, where the microphone's audio would (OfflineVoiceRecognizer.
///   debugMic). Everything after the microphone is the real app.
/// - otherwise: the test prints `PULSE_PLAY <clip>` and
///   tool/voice_e2e_player.sh plays it into the Mac's microphone.
///
/// Run by .github/workflows/ios-voice-e2e.yml with
/// --dart-define=DEV_SKIP_ONBOARDING=true (own household, not the demo).
const _clips = String.fromEnvironment('VOICE_E2E_CLIPS');

/// A recorded sentence where the microphone would be: 100 ms chunks in real
/// time, then quiet, as when a person stops talking.
class _ClipMic implements PcmSource {
  Float32List next = Float32List(0);
  Timer? _t;

  @override
  Future<bool> start(void Function(Float32List chunk) onChunk) async {
    final samples = next;
    var at = 0;
    _t?.cancel();
    _t = Timer.periodic(const Duration(milliseconds: 100), (_) {
      const n = 1600;
      if (at < samples.length) {
        final end = at + n < samples.length ? at + n : samples.length;
        onChunk(Float32List.sublistView(samples, at, end));
        at = end;
      } else {
        onChunk(Float32List(n));
      }
    });
    return true;
  }

  @override
  Future<void> stop() async => _t?.cancel();
}

/// 16-bit PCM WAV at any rate -> 16 kHz mono samples.
Float32List _readWav(String path) {
  final b = File(path).readAsBytesSync();
  final d = ByteData.sublistView(b);
  var rate = 16000, channels = 1, p = 12;
  while (p + 8 <= b.length) {
    final id = String.fromCharCodes(b.sublist(p, p + 4));
    final size = d.getUint32(p + 4, Endian.little);
    if (id == 'fmt ') {
      channels = d.getUint16(p + 10, Endian.little);
      rate = d.getUint32(p + 12, Endian.little);
    } else if (id == 'data') {
      final frames = size ~/ (2 * channels);
      final src = Float32List(frames);
      for (var i = 0; i < frames; i++) {
        src[i] = d.getInt16(p + 8 + i * 2 * channels, Endian.little) / 32768;
      }
      if (rate == 16000) return src;
      // Average over each output sample's span (a simple low-pass).
      final ratio = rate / 16000;
      final out = Float32List((frames / ratio).floor());
      for (var i = 0; i < out.length; i++) {
        final a = (i * ratio).floor(), z = ((i + 1) * ratio).floor();
        var sum = 0.0;
        for (var k = a; k < z && k < frames; k++) {
          sum += src[k];
        }
        out[i] = sum / (z - a);
      }
      return out;
    }
    p += 8 + size + (size.isOdd ? 1 : 0);
  }
  throw StateError('no audio in $path');
}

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

  testWidgets('say a payment, it is recorded right', (t) async {
    final mic = _clips.isEmpty ? null : _ClipMic();
    OfflineVoiceRecognizer.debugMic = mic;
    app.main();
    // A new install opens on the welcome page first: go on into the demo.
    final welcome = find.byKey(const Key('welcome_demo'));
    await waitFor(
      t,
      find.byWidgetPredicate(
        (w) =>
            w.key == const Key('welcome_demo') ||
            w.key == const Key('quick_add'),
      ),
      const Duration(seconds: 40),
    );
    if (welcome.evaluate().isNotEmpty) {
      await t.tap(welcome);
      await wait(t, const Duration(seconds: 2));
    }
    expect(
      await waitFor(
        t,
        find.byKey(const Key('quick_add')),
        const Duration(seconds: 40),
      ),
      isTrue,
      reason: 'home with the "+" button',
    );
    await wait(t, const Duration(seconds: 2));

    Future<Map<String, String>> say(String clip) async {
      if (mic != null) mic.next = _readWav('$_clips/$clip.wav');
      // Say it waits behind the floating "+".
      if (find.byKey(const Key('quick_voice')).evaluate().isEmpty) {
        await t.tap(find.byKey(const Key('quick_add')));
        await wait(t, const Duration(milliseconds: 600));
      }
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
      if (mic == null) {
        // ignore: avoid_print
        print('PULSE_PLAY $clip');
      }
      final done = await waitFor(
        t,
        // Not hitTestable: the centre of a taller split result is a gap.
        find.byKey(const Key('voice_recorded')),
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
        find.byKey(const Key('quick_add')).hitTestable(),
        const Duration(seconds: 8),
      );
      await wait(t, const Duration(seconds: 2));
      return shown;
    }

    String flat(Object? v) => '$v'.toLowerCase().replaceAll(' ', '');
    final failed = <String>[];
    void want(Map<String, String> r, bool ok, String what) {
      if (!ok) failed.add('${r['clip']}: $what in $r');
    }

    Future<Map<String, String>> said(String clip) async {
      final r = await say(clip);
      want(r, r['recorded'] == 'true', 'recorded');
      return r;
    }

    // The four sentences from surya's reports (US/UK/Indian voices).
    final carrefour = await said('carrefour');
    want(carrefour, carrefour['headline']!.contains('50'), '50');
    want(carrefour, carrefour['headline']!.contains('Carrefour'), 'Carrefour');

    final dtf = await said('dintaifung');
    want(dtf, dtf['headline']!.contains('50'), '50');
    want(dtf, flat(dtf['headline']).contains('dintaifung'), 'Din Tai Fung');
    want(dtf, dtf['split']!.contains('KP'), 'split with KP');
    want(dtf, dtf['category']!.contains('Dining'), 'Dining');

    final vox = await said('voxsplit');
    want(vox, vox['headline']!.contains('100'), '100');
    want(vox, vox['split']!.contains('KP'), 'split with KP');

    final sham = await said('setalsham');
    want(sham, sham['headline']!.contains('100'), '100');
    want(sham, !sham['headline']!.contains('108'), 'not 108');

    // Harder ones from the phrase set, in an Indian English voice.
    final p074 = await said('p074'); // "one fifty at Carrefour"
    want(p074, p074['headline']!.contains('150'), '150');
    want(p074, p074['headline']!.contains('Carrefour'), 'Carrefour');

    final p104 = await said(
      'p104',
    ); // "... 89 dirhams on my Mashreq card at Noon"
    want(p104, p104['headline']!.contains('89'), '89');
    want(p104, p104['headline']!.contains('Noon'), 'Noon');

    final p013 = await said('p013'); // Zuma 640 split with Rahul and Sara
    want(p013, p013['headline']!.contains('640'), '640');
    want(p013, p013['headline']!.contains('Zuma'), 'Zuma');
    want(p013, p013['split']!.contains('Rahul'), 'Rahul');

    final p083 = await said('p083'); // "KP paid 100 at Vox"
    want(p083, p083['headline']!.contains('100'), '100');
    want(p083, p083['split']!.contains('KP'), 'KP paid');

    final p092 = await said('p092'); // "Lunch with Ali 60 dirhams at Al Safadi"
    want(p092, p092['headline']!.contains('60'), '60');
    want(p092, flat(p092['headline']).contains('alsafadi'), 'Al Safadi');

    final p096 = await said('p096'); // "50 at Carrefour yesterday"
    want(p096, p096['headline']!.contains('50'), '50');
    want(p096, p096['headline']!.contains('Carrefour'), 'Carrefour');

    expect(failed, isEmpty, reason: failed.join('\n'));
  });
}
