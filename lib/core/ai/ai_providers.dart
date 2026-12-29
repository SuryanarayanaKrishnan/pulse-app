/// Riverpod wiring for the on-device AI: the person's switch, the phone's
/// capability, the downloaded model, and the gated model the rest of the app
/// uses. Nothing here starts the native runtime until the person downloads a
/// model or the AI is already installed and allowed.
library;

import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bugreport/bug_log.dart';
import '../../capture/providers.dart';
import '../entitlement/entitlement.dart';
import 'ai_settings.dart';
import 'engine/edge_engine.dart';
import 'gated_model.dart';
import 'local_model.dart';
import 'model_catalog.dart';
import 'runtime.dart';
import 'sms_fallback.dart';

/// The native runtime. Replaced in tests.
final modelRuntimeProvider = Provider<ModelRuntime>(
  (ref) => kIsWeb ? const NoRuntime() : EdgeEngine(),
);

/// What this phone can carry. Unknown (any error) means none.
final deviceProfileProvider = FutureProvider<DeviceProfile>((ref) async {
  const none = DeviceProfile(ramMb: 0, is64Bit: false);
  if (kIsWeb) return none;
  try {
    final info = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final a = await info.androidInfo;
      return DeviceProfile(
        ramMb: a.physicalRamSize,
        is64Bit: a.supported64BitAbis.isNotEmpty,
        lowRamDevice: a.isLowRamDevice,
      );
    }
    if (Platform.isIOS) {
      final i = await info.iosInfo;
      return DeviceProfile(
        ramMb: i.physicalRamSize,
        // Every iPhone that runs Pulse (iOS 16+) is 64-bit, and so is the
        // simulator on a Mac. Tying this to isPhysicalDevice made the
        // simulator "too weak", so the real app could never be proven there.
        is64Bit: true,
      );
    }
  } on Object catch (e) {
    debugPrint('Device profile failed: $e');
  }
  return none;
});

final aiTierProvider = Provider<AiTier>(
  (ref) => switch (ref.watch(deviceProfileProvider)) {
    AsyncData(:final value) => aiTierFor(value),
    _ => AiTier.none,
  },
);

/// The off switch. Loads from storage; "auto" until it has.
class AiPreferenceNotifier extends Notifier<AiPreference> {
  /// Set once the person has chosen in this run, so a slow load of the stored
  /// value can never overwrite their choice.
  bool _chosen = false;

  @override
  AiPreference build() {
    AiSettings(ref.read(kvStoreProvider))
        .preference()
        .then((p) {
          if (ref.mounted && !_chosen) state = p;
        })
        // Unreadable storage keeps "auto" (the AI still needs a model).
        .catchError((Object e) => debugPrint('AI switch not read: $e'));
    return AiPreference.auto;
  }

  Future<void> set(AiPreference p) async {
    _chosen = true;
    state = p;
    await AiSettings(ref.read(kvStoreProvider)).setPreference(p);
  }
}

final aiPreferenceProvider =
    NotifierProvider<AiPreferenceNotifier, AiPreference>(
      AiPreferenceNotifier.new,
    );

sealed class AiModelState {
  const AiModelState();
}

class AiNotInstalled extends AiModelState {
  const AiNotInstalled();
}

class AiDownloading extends AiModelState {
  const AiDownloading(this.option, this.percent);
  final AiModelOption option;
  final int percent;
}

class AiInstalled extends AiModelState {
  const AiInstalled(this.option);
  final AiModelOption option;
}

class AiFailed extends AiModelState {
  const AiFailed(this.message);
  final String message;
}

/// Downloads, remembers and removes the model file.
class AiModelController extends Notifier<AiModelState> {
  static const _key = 'ai.model.id.v1';

  /// '1' after the person removed the model: it does not come back by itself.
  static const removedKey = 'ai.model.removed';

  /// Done once it is known whether a model is already on this phone.
  late Future<void> restored;
  static final _all = [qwen05, qwen15];

  @override
  AiModelState build() {
    restored = _restore();
    return const AiNotInstalled();
  }

  Future<void> _restore() async {
    try {
      final id = await ref.read(kvStoreProvider).read(_key);
      final option = _all.where((m) => m.id == id).firstOrNull;
      if (option == null) return;
      final rt = ref.read(modelRuntimeProvider);
      if (await rt.isInstalled(option) && ref.mounted) {
        rt.use(option);
        state = AiInstalled(option);
      }
    } on Object catch (e) {
      debugPrint('AI restore failed: $e');
    }
  }

  Future<void> download(AiModelOption option) async {
    if (state is AiDownloading) return;
    final rt = ref.read(modelRuntimeProvider);
    state = AiDownloading(option, 0);
    try {
      await rt.install(option, (p) {
        if (ref.mounted) state = AiDownloading(option, p);
      });
      await ref.read(kvStoreProvider).write(_key, option.id);
      await ref.read(kvStoreProvider).remove(removedKey);
      rt.use(option);
      if (ref.mounted) state = AiInstalled(option);
    } on Object catch (e, st) {
      debugPrint('AI download failed: $e');
      BugLog.instance.error('AI download: $e', st);
      if (ref.mounted) {
        state = AiFailed(
          'The download did not finish. Keep Pulse open on Wi-Fi with '
          '${option.sizeMb * 2} MB free, then try again.',
        );
      }
    }
  }

  Future<void> remove() async {
    final s = state;
    if (s is! AiInstalled) return;
    final rt = ref.read(modelRuntimeProvider);
    rt.use(null);
    await rt.uninstall(s.option);
    await ref.read(kvStoreProvider).remove(_key);
    await ref.read(kvStoreProvider).write(removedKey, '1');
    if (ref.mounted) state = const AiNotInstalled();
  }
}

final aiModelProvider = NotifierProvider<AiModelController, AiModelState>(
  AiModelController.new,
);

/// The one yes/no: Plus, switch, phone and model all agree. The on-device
/// AI is a Plus feature (Surya, 2026-12-13): without Plus it is not offered
/// for download, and a model already on the phone waits unused until Plus.
/// Everything else (bank texts, emails, statements, voice) works without it.
final aiAllowedProvider = Provider<bool>(
  (ref) =>
      ref.watch(canUseProvider(PlusFeature.aiSummaries)) &&
      aiAllowed(
        preference: ref.watch(aiPreferenceProvider),
        tier: ref.watch(aiTierProvider),
        modelInstalled: ref.watch(aiModelProvider) is AiInstalled,
      ),
);

/// The model the app uses. Asks the switch on every call.
final aiLocalModelProvider = Provider<LocalModel>(
  (ref) => GatedLocalModel(
    ref.watch(modelRuntimeProvider),
    () async => ref.read(aiAllowedProvider),
  ),
);

final learnedTemplatesProvider = Provider<LearnedTemplateStore>(
  (ref) => LearnedTemplateStore(ref.watch(kvStoreProvider)),
);

/// Learned wordings first, then the model, for messages the rules cannot read.
final aiSmsFallbackProvider = Provider<AiSmsFallback>(
  (ref) => AiSmsFallback(
    model: ref.watch(aiLocalModelProvider),
    store: ref.watch(learnedTemplatesProvider),
  ),
);
