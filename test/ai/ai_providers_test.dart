import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ai_providers.dart';
import 'package:pulse/core/ai/ai_settings.dart';
import 'package:pulse/core/ai/model_catalog.dart';
import 'package:pulse/core/ai/runtime.dart';
import 'package:pulse/core/entitlement/entitlement.dart';

class FakeRuntime implements ModelRuntime {
  FakeRuntime({this.answer = ''});
  String answer;
  final installed = <String>{};
  AiModelOption? active;
  int generated = 0;
  bool failInstall = false;

  @override
  Future<bool> get isReady async => active != null;
  @override
  Future<String> generate(String prompt, {int maxTokens = 256}) async {
    generated++;
    final e = generateError;
    if (e != null) {
      lastError = '$e';
      throw e;
    }
    return answer;
  }

  @override
  Future<bool> isInstalled(AiModelOption m) async => installed.contains(m.id);
  @override
  Future<void> install(AiModelOption m, void Function(int) onProgress) async {
    if (failInstall) throw StateError('offline');
    onProgress(50);
    installed.add(m.id);
  }

  @override
  Future<void> uninstall(AiModelOption m) async => installed.remove(m.id);
  @override
  void use(AiModelOption? m) => active = m;

  /// Set to make [generate] throw, as a phone out of memory would.
  Object? generateError;
  @override
  String? lastError;
  @override
  void retry() => lastError = null;
}

ProviderContainer make(
  FakeRuntime rt,
  DeviceProfile p, [
  KvStore? kv,
  bool plus = true,
]) {
  final c = ProviderContainer(
    overrides: [
      // The on-device AI is a Plus feature; these tests are about the phone
      // and the model, so they run with Plus unless they say otherwise.
      canUseProvider(PlusFeature.aiSummaries).overrideWithValue(plus),
      modelRuntimeProvider.overrideWithValue(rt),
      kvStoreProvider.overrideWithValue(kv ?? MemoryKvStore()),
      deviceProfileProvider.overrideWith((ref) async => p),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

const big = DeviceProfile(ramMb: 8000, is64Bit: true);
const tiny = DeviceProfile(ramMb: 2000, is64Bit: true);

const odd =
    'Dear customer, your Zeta Bank card ending 4821 has been used to settle 1,250.75 QAR with BLUE FALCON CAFE on 12-NOV-2026. Bal 9,000.00 QAR.';
const json =
    '{"is_transaction":true,"amount":"1250.75","currency":"QAR","direction":"debit","merchant":"BLUE FALCON CAFE","last4":"4821"}';

void main() {
  test(
    'nothing is allowed until the phone is capable AND a model is downloaded',
    () async {
      final rt = FakeRuntime(answer: json);
      final c = make(rt, big);
      await c.read(deviceProfileProvider.future);
      expect(c.read(aiTierProvider), AiTier.standard);
      expect(c.read(aiAllowedProvider), isFalse, reason: 'no model yet');
      expect(await c.read(aiLocalModelProvider).isReady, isFalse);

      await c.read(aiModelProvider.notifier).download(qwen05);
      expect(c.read(aiModelProvider), isA<AiInstalled>());
      expect(c.read(aiAllowedProvider), isTrue);
      expect(await c.read(aiSmsFallbackProvider).parse(odd), isNotNull);
      expect(rt.generated, 1);
    },
  );

  test(
    'without Plus the AI never runs, even when installed and switched on',
    () async {
      final rt = FakeRuntime(answer: json)..installed.add(qwen05.id);
      final c = make(rt, big, null, false);
      await c.read(deviceProfileProvider.future);
      await c.read(aiPreferenceProvider.notifier).set(AiPreference.on);
      expect(c.read(aiAllowedProvider), isFalse);
      expect(await c.read(aiSmsFallbackProvider).parse(odd), isNull);
      expect(rt.generated, 0);
    },
  );

  test('the off switch stops the model at once, even when installed', () async {
    final rt = FakeRuntime(answer: json);
    final c = make(rt, big);
    await c.read(deviceProfileProvider.future);
    await c.read(aiModelProvider.notifier).download(qwen05);
    await c.read(aiPreferenceProvider.notifier).set(AiPreference.off);
    expect(c.read(aiAllowedProvider), isFalse);
    expect(await c.read(aiSmsFallbackProvider).parse(odd), isNull);
    expect(rt.generated, 0);
    await c.read(aiPreferenceProvider.notifier).set(AiPreference.auto);
    expect(await c.read(aiSmsFallbackProvider).parse(odd), isNotNull);
  });

  test(
    'a weak phone is never allowed, even with a model file and switch on',
    () async {
      final rt = FakeRuntime(answer: json)..installed.add(qwen05.id);
      final c = make(rt, tiny);
      await c.read(deviceProfileProvider.future);
      await c.read(aiPreferenceProvider.notifier).set(AiPreference.on);
      await c.read(aiModelProvider.notifier).download(qwen05);
      expect(c.read(aiTierProvider), AiTier.none);
      expect(c.read(aiAllowedProvider), isFalse);
      expect(await c.read(aiSmsFallbackProvider).parse(odd), isNull);
    },
  );

  test('a failed download is calm and can be retried', () async {
    final rt = FakeRuntime()..failInstall = true;
    final c = make(rt, big);
    await c.read(aiModelProvider.notifier).download(qwen05);
    expect(c.read(aiModelProvider), isA<AiFailed>());
    rt.failInstall = false;
    await c.read(aiModelProvider.notifier).download(qwen05);
    expect(c.read(aiModelProvider), isA<AiInstalled>());
  });

  test('remove deletes the file and forgets it; a restart finds an installed model', () async {
    final kv = MemoryKvStore();
    final rt = FakeRuntime();
    final c = make(rt, big, kv);
    await c.read(aiModelProvider.notifier).download(qwen05);
    final c2 = make(rt, big, kv); // "restart": same storage and files
    c2.read(aiModelProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c2.read(aiModelProvider), isA<AiInstalled>());
    await c2.read(aiModelProvider.notifier).remove();
    expect(c2.read(aiModelProvider), isA<AiNotInstalled>());
    expect(rt.installed, isEmpty);
    expect(await kv.read('ai.model.id.v1'), isNull);
  });

  test('model offers by tier', () {
    expect(modelsFor(AiTier.none), isEmpty);
    expect(modelsFor(AiTier.small), [qwen05]);
    expect(modelsFor(AiTier.standard).first, qwen15);
  });
}
