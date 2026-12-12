// Pulse's on-device speech model on recorded payment sentences.
//
// 40 sentences people say to log a payment in the UAE ("50 AED in
// Carrefour", "100 AED at Vox split with KP equally", "100 at Set Al Sham"),
// each in a different voice (US, UK and Indian English, men and women), half
// with cafe-like noise. The model reads each clip exactly as the app does
// (OfflineAsrEngine, hints as hotwords) and the app's parser turns the words
// into a payment. Runs when the model files are present
// (tool/fetch_voice_model.sh); CI fetches them first.
@TestOn('linux')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/features/voice/offline_asr.dart';

import 'voice_clip_helpers.dart';

const _people = ['KP', 'Ali', 'Rahul', 'Sara'];

/// Places a person has paid at before (their own history feeds the hints).
const _history = [
  'Set Al Sham',
  'Allo Beirut',
  'Operation Falafel',
  'Al Safadi',
  'Zuma',
  'Ravi',
  'Karak House',
  'Reel Cinemas',
];

void main() {
  final model = Directory('assets/voice');
  final have = File('${model.path}/${VoiceModel.encoder}').existsSync();

  group('on-device model on recorded payments', () {
    late OfflineAsrEngine engine;
    late List<List<String>> rows;

    setUpAll(() async {
      engine = OfflineAsrEngine(libDir: await sherpaLibDir());
      rows = File('test/voice/clips/clips.tsv')
          .readAsLinesSync()
          .skip(1)
          .where((l) => l.trim().isNotEmpty)
          .map((l) => l.split('\t'))
          .toList();
    });

    Future<({int right, List<String> wrong, Map<String, String> heard})> run(
      List<String> merchants,
    ) async {
      final hints = voiceHints(people: _people, merchants: merchants);
      await engine.prepare(model.absolute.path, hints);
      var right = 0;
      final wrong = <String>[];
      final heard = <String, String>{};
      for (final r in rows) {
        final text = await engine.decode(
          readWav(File('test/voice/clips/${r[0]}')),
        );
        heard[r[0]] = text;
        final d = parseVoiceEntry(
          text,
          knownPeople: _people,
          knownMerchants: merchants,
          spoken: true,
        );
        final m = clipKey(d.merchant ?? '');
        final want = clipKey(r[3]);
        final split = [
          if (d.paidBy != null) d.paidBy!,
          ...d.splitWith,
        ].map(clipKey).toSet().toList()..sort();
        final wantSplit = r.length > 4 && r[4].isNotEmpty
            ? (r[4].split(',').map(clipKey).toList()..sort())
            : <String>[];
        final ok =
            d.amount == double.parse(r[2]) &&
            d.currency == 'AED' &&
            m.isNotEmpty &&
            (m.contains(want) || want.contains(m)) &&
            split.join(',') == wantSplit.join(',');
        if (ok) {
          right++;
        } else {
          wrong.add('${r[0]}: heard "$text" -> $d');
        }
      }
      return (right: right, wrong: wrong, heard: heard);
    }

    test('reads a sentence three ways, the hinted reading first', () async {
      final hints = voiceHints(people: _people);
      await engine.prepare(model.absolute.path, hints);
      final clip = readWav(File('test/voice/clips/${rows.first[0]}'));
      final all = await engine.decodeAll(clip);
      expect(all, hasLength(3));
      expect(all.first, await engine.decode(clip));
    });

    test('first use: built-in UAE merchant hints only', () async {
      final r = await run(const []);
      // ignore: avoid_print
      print(
        'First use: ${r.right}/${rows.length} payments right\n'
        '${r.wrong.join('\n')}',
      );
      final carrefour = parseVoiceEntry(
        r.heard['s01_us_f_clean.wav']!,
        knownPeople: _people,
        spoken: true,
      );
      expect(carrefour.amount, 50);
      expect(carrefour.merchant, 'Carrefour');
      expect(r.right, greaterThanOrEqualTo((rows.length * 0.70).ceil()));
    });

    test('with the places this person paid at before', () async {
      final r = await run(_history);
      // ignore: avoid_print
      print(
        'With history: ${r.right}/${rows.length} payments right\n'
        '${r.wrong.join('\n')}',
      );
      // surya, 7 Dec: "100 at Set Al Sham" was saved as AED 108 at "Saal Syam".
      final sham = parseVoiceEntry(
        r.heard['s37_in_m2_clean.wav']!,
        knownPeople: _people,
        knownMerchants: _history,
        spoken: true,
      );
      expect(sham.amount, 100);
      expect(sham.merchant, 'Set Al Sham');
      // "100 AED at Vox split with KP equally".
      final vox = parseVoiceEntry(
        r.heard['s02_gb_m_noisy.wav']!,
        knownPeople: _people,
        knownMerchants: _history,
        spoken: true,
      );
      expect(vox.amount, 100);
      expect(vox.splitWith, ['KP']);
      expect(r.right, greaterThanOrEqualTo((rows.length * 0.80).ceil()));
    });
  }, skip: have ? false : 'voice model not fetched (tool/fetch_voice_model.sh)');
}
