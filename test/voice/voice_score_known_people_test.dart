import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/voice_entry.dart';

/// The sheet reads one sentence several ways and keeps the best payment.
/// When two readings are equally whole, the one that splits with a friend
/// already in Splits wins (iOS voice journey p083, 2026-12-09: the final
/// read was "gay b paid", the live read "KP paid").
void main() {
  const people = ['KP', 'Rahul'];
  VoiceDraft read(String t) => parseVoiceEntry(t, knownPeople: people);

  test('a known payer beats a misheard one', () {
    final wrong = read('GAY B PAID ONE HUNDRED AD VOX');
    final right = read('KP PAID ONE HUNDRED AT VOX');
    expect(right.paidBy, 'KP');
    expect(
      voiceDraftScoreFor(right, people),
      greaterThan(voiceDraftScoreFor(wrong, people)),
    );
  });

  test('a more whole payment still wins over a known name', () {
    final whole = read('fifty at carrefour');
    final partial = read('fifty with KP');
    expect(
      voiceDraftScoreFor(whole, people),
      greaterThan(voiceDraftScoreFor(partial, people)),
    );
  });

  test('no split, no bonus: equal readings keep the first', () {
    final a = read('fifty at carrefour');
    final b = read('fifteen at carrefour');
    expect(voiceDraftScoreFor(a, people), voiceDraftScoreFor(b, people));
  });
}
