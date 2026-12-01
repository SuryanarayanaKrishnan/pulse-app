import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/ai/ai_settings.dart';
import 'package:pulse/core/ai/gated_model.dart';
import 'package:pulse/core/ai/local_model.dart';

DeviceProfile d(int ram, {bool b64 = true, int? free, bool low = false}) =>
    DeviceProfile(
      ramMb: ram,
      is64Bit: b64,
      freeStorageMb: free,
      lowRamDevice: low,
    );

void main() {
  test('tiers by RAM, with safe defaults', () {
    expect(aiTierFor(d(8000)), AiTier.standard);
    expect(aiTierFor(d(6000)), AiTier.standard);
    expect(aiTierFor(d(5000)), AiTier.small);
    expect(aiTierFor(d(3000)), AiTier.none);
    expect(aiTierFor(d(0)), AiTier.none, reason: 'unknown RAM is not capable');
    expect(aiTierFor(d(8000, b64: false)), AiTier.none);
    expect(aiTierFor(d(8000, low: true)), AiTier.none);
    expect(
      aiTierFor(d(8000, free: 1000)),
      AiTier.none,
      reason: 'no room for the file',
    );
    expect(aiTierFor(d(8000, free: 9000)), AiTier.standard);
  });

  test('preference defaults to auto and persists', () async {
    final s = AiSettings(MemoryKvStore());
    expect(await s.preference(), AiPreference.auto);
    await s.setPreference(AiPreference.off);
    expect(await s.preference(), AiPreference.off);
  });

  test('off always wins; on cannot force a weak phone', () {
    bool allowed(AiPreference p, AiTier t, bool m) =>
        aiAllowed(preference: p, tier: t, modelInstalled: m);
    expect(allowed(AiPreference.off, AiTier.standard, true), isFalse);
    expect(allowed(AiPreference.on, AiTier.none, true), isFalse);
    expect(allowed(AiPreference.auto, AiTier.small, false), isFalse);
    expect(allowed(AiPreference.auto, AiTier.small, true), isTrue);
    expect(
      aiDownloadOffered(preference: AiPreference.auto, tier: AiTier.none),
      isFalse,
    );
    expect(
      aiDownloadOffered(preference: AiPreference.off, tier: AiTier.standard),
      isFalse,
    );
    expect(
      aiDownloadOffered(preference: AiPreference.auto, tier: AiTier.small),
      isTrue,
    );
  });

  test('gated model follows the switch live', () async {
    var on = true;
    final fake = FakeLocalModel(['a', 'b']);
    final g = GatedLocalModel(fake, () async => on);
    expect(await g.isReady, isTrue);
    expect(await g.generate('x'), 'a');
    on = false;
    expect(await g.isReady, isFalse);
    expect(() => g.generate('x'), throwsStateError);
    expect(fake.prompts.length, 1, reason: 'the model is not touched when off');
  });
}
