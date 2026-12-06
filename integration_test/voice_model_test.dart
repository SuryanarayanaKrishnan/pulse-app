import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/features/voice/offline_asr.dart';

import 'voice_clips.g.dart';

Float32List _wav(String b64) {
  final b = base64Decode(b64);
  final d = ByteData.sublistView(b);
  var p = 12;
  while (p + 8 <= b.length) {
    final id = String.fromCharCodes(b.sublist(p, p + 4));
    final size = d.getUint32(p + 4, Endian.little);
    if (id == 'data') {
      final out = Float32List(size ~/ 2);
      for (var i = 0; i < out.length; i++) {
        out[i] = d.getInt16(p + 8 + i * 2, Endian.little) / 32768.0;
      }
      return out;
    }
    p += 8 + size + (size.isOdd ? 1 : 0);
  }
  throw StateError('no audio');
}

/// On a real iPhone simulator: the speech model bundled in the app is copied
/// out, loads through sherpa-onnx's iOS library, and reads recorded payment
/// sentences right. Run by .github/workflows/ios-voice-model.yml.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('bundled speech model reads payments on the phone', (t) async {
    late final String? dir;
    late final Map<String, String> heard;
    late final Duration took;
    await t.runAsync(() async {
      dir = await VoiceModel.ensureOnDevice();
      expect(dir, isNotNull, reason: 'model files missing from the app');
      final engine = OfflineAsrEngine();
      const people = ['KP'];
      const history = ['Set Al Sham'];
      await engine.prepare(
        dir!,
        voiceHints(people: people, merchants: history),
      );
      final sw = Stopwatch()..start();
      heard = {
        for (final e in voiceClips.entries)
          e.key: await engine.decode(_wav(e.value)),
      };
      took = sw.elapsed;
    });
    // ignore: avoid_print
    print('Heard on the simulator in ${took.inMilliseconds} ms: $heard');

    final carrefour = parseVoiceEntry(heard['s01_us_f_clean']!);
    expect(carrefour.amount, 50);
    expect(carrefour.merchant, 'Carrefour');

    final vox = parseVoiceEntry(
      heard['s02_gb_m_noisy']!,
      knownPeople: const ['KP'],
    );
    expect(vox.amount, 100);
    expect(vox.splitWith, ['KP']);
    expect(vox.myShare, 50);

    final sham = parseVoiceEntry(
      heard['s37_in_m2_clean']!,
      knownMerchants: const ['Set Al Sham'],
    );
    expect(sham.amount, 100);
    expect(sham.merchant, 'Set Al Sham');
  });
}
