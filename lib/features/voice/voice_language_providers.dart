import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../backup/backup_scheduler.dart' show onUnmeteredNetwork;
import '../../bugreport/bug_log.dart';
import '../../capture/providers.dart' show kvStoreProvider;
import '../../core/ai/ai_providers.dart' show deviceProfileProvider;
import 'offline_asr.dart';
import 'voice_language_model.dart';

final voiceLanguageStoreProvider = Provider<VoiceLanguageStore>(
  (ref) => VoiceLanguageStore(),
);

/// True on Wi-Fi. Replaced in tests.
final voiceLanguageWifiProvider = Provider<Future<bool> Function()>(
  (ref) => onUnmeteredNetwork,
);

/// Whether this phone has the memory for it. Null until known.
final voiceLanguageFitsProvider = Provider<bool?>((ref) {
  if (kIsWeb) return false;
  return switch (ref.watch(deviceProfileProvider)) {
    AsyncData(:final value) => voiceLanguageFits(value),
    AsyncError() => false,
    _ => null,
  };
});

/// The folder to run, or null: not downloaded, or not on this phone.
final voiceLanguageDirProvider = Provider<Future<String?> Function()>(
  (ref) => () async {
    final dir = await ref.read(voiceLanguageStoreProvider).installedDir();
    if (dir == null) return null;
    final phone = await ref.read(deviceProfileProvider.future);
    return voiceLanguageFits(phone) ? dir : null;
  },
);

sealed class VoiceLanguageState {
  const VoiceLanguageState();
}

/// Not looked at yet.
class VoiceLanguageUnknown extends VoiceLanguageState {
  const VoiceLanguageUnknown();
}

class VoiceLanguageAbsent extends VoiceLanguageState {
  const VoiceLanguageAbsent({this.arrived = 0, this.problem});

  /// How much an earlier try left here, 0 to 1.
  final double arrived;

  /// Why the last try ended, when it failed.
  final VoiceLanguageProblem? problem;
}

class VoiceLanguageBusy extends VoiceLanguageState {
  const VoiceLanguageBusy({required this.unpacking, required this.percent});
  final bool unpacking;
  final int percent;
}

class VoiceLanguageReady extends VoiceLanguageState {
  const VoiceLanguageReady({this.gaveUp = false});

  /// It took Pulse down twice, so it is not used any more.
  final bool gaveUp;
}

/// Downloads and removes it, only when told to.
class VoiceLanguageController extends Notifier<VoiceLanguageState> {
  VoiceLanguageCancel? _cancel;

  @override
  VoiceLanguageState build() {
    ref.onDispose(() => _cancel?.cancel());
    _look();
    return const VoiceLanguageUnknown();
  }

  VoiceLanguageStore get _store => ref.read(voiceLanguageStoreProvider);

  Future<void> _look([VoiceLanguageProblem? problem]) async {
    final dir = await _store.installedDir();
    final arrived = dir == null ? await _store.downloadedFraction() : 1.0;
    if (!ref.mounted || _cancel != null) return;
    state = dir != null
        ? VoiceLanguageReady(gaveUp: VoiceLanguageGuard(dir).gaveUp)
        : VoiceLanguageAbsent(arrived: arrived, problem: problem);
  }

  Future<void> download() async {
    if (_cancel != null) return;
    final cancel = _cancel = VoiceLanguageCancel();
    state = const VoiceLanguageBusy(unpacking: false, percent: 0);
    VoiceLanguageProblem? problem;
    try {
      await _store.install(
        cancel: cancel,
        onProgress: (unpacking, fraction) {
          final percent = (fraction * 100).floor().clamp(0, 100);
          final now = state;
          if (!ref.mounted ||
              now is VoiceLanguageBusy &&
                  now.unpacking == unpacking &&
                  now.percent == percent) {
            return;
          }
          state = VoiceLanguageBusy(unpacking: unpacking, percent: percent);
        },
      );
    } on VoiceLanguageCancelled {
      // What arrived is kept.
    } on Object catch (e, st) {
      debugPrint('Hindi voice download failed: $e');
      BugLog.instance.error('Hindi voice download: $e', st);
      problem = e is VoiceLanguageException
          ? e.problem
          : VoiceLanguageProblem.other;
    }
    _cancel = null;
    if (ref.mounted) await _look(problem);
  }

  void stop() => _cancel?.cancel();

  /// Removes the files, or what a stopped download left.
  Future<void> remove() async {
    if (_cancel != null) return;
    await OfflineAsrEngine.shared.freeLanguage();
    await _store.remove();
    if (ref.mounted) await _look();
  }
}

final voiceLanguageProvider =
    NotifierProvider<VoiceLanguageController, VoiceLanguageState>(
      VoiceLanguageController.new,
    );

/// The languages the phone is set to. Replaced in tests.
final phoneLanguagesProvider = Provider<List<String>>(
  (ref) => [
    for (final l in PlatformDispatcher.instance.locales) l.languageCode,
  ],
);

/// Whether the voice sheet mentions the download now: a phone that has Hindi
/// in its languages and the memory for it, not downloaded, and never
/// mentioned before. Once true it is marked as mentioned, whatever the
/// person does with it.
Future<bool> takeVoiceLanguageOffer(WidgetRef ref) async {
  const key = 'voice.hindi_offer.v1';
  try {
    if (!ref.read(phoneLanguagesProvider).contains('hi')) return false;
    final kv = ref.read(kvStoreProvider);
    final store = ref.read(voiceLanguageStoreProvider);
    final phone = ref.read(deviceProfileProvider.future);
    if (await kv.read(key) != null) return false;
    if (!voiceLanguageFits(await phone)) return false;
    if (await store.installedDir() != null) return false;
    await kv.write(key, 'shown');
    return true;
  } on Object catch (e) {
    debugPrint('Hindi voice not offered: $e');
    return false;
  }
}
