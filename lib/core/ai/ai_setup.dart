import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../backup/backup_scheduler.dart' show onUnmeteredNetwork;
import '../../capture/providers.dart' show kvStoreProvider;
import '../entitlement/entitlement.dart';
import 'ai_providers.dart';
import 'ai_settings.dart';
import 'model_catalog.dart';

/// Whether the phone is on Wi-Fi (or a cable). False when that is not known.
final aiOnWifiProvider = Provider<Future<bool> Function()>(
  (ref) => onUnmeteredNetwork,
);

/// Where setting up the on-device AI stands before its download runs. The
/// download itself is [aiModelProvider]'s state.
enum AiSetup {
  /// Not looked at yet.
  checking,

  /// Not on Wi-Fi: say the size and wait for a yes.
  askFirst,

  /// The person removed it: only their tap brings it back.
  removed,

  /// The person's switch is off.
  switchedOff,

  /// This phone cannot run it.
  cannotRun,

  /// Nothing to ask: it is downloading, or already there.
  running,
}

/// Sets up the on-device AI for someone with the paid plan, without asking
/// which model (#730).
class AiSetupController extends Notifier<AiSetup> {
  @override
  AiSetup build() => AiSetup.checking;

  /// Starts the download when nothing speaks against it. [tapped]: the
  /// person asked for it, so a removed or failed one may come back.
  /// [anyNetwork]: they saw the size and said yes to mobile data.
  Future<void> start({bool tapped = false, bool anyNetwork = false}) async {
    if (!ref.read(canUseProvider(PlusFeature.aiSummaries))) return;
    final models = ref.read(aiModelProvider.notifier);
    final kv = ref.read(kvStoreProvider);
    // Read together, so a model already here is never downloaded again.
    await models.restored;
    final profile = await ref.read(deviceProfileProvider.future);
    var off = false, removed = false;
    try {
      off = await AiSettings(kv).preference() == AiPreference.off;
      removed = await kv.read(AiModelController.removedKey) == '1';
    } on Object catch (e) {
      debugPrint('AI setup not read: $e');
    }
    if (!ref.mounted) return;
    final now = ref.read(aiModelProvider);
    if (now is AiInstalled || now is AiDownloading) {
      state = off ? AiSetup.switchedOff : AiSetup.running;
      return;
    }
    final option = defaultModelFor(aiTierFor(profile));
    if (option == null) {
      state = AiSetup.cannotRun;
      return;
    }
    if (off) {
      state = AiSetup.switchedOff;
      return;
    }
    if (!tapped) {
      // A failed download waits for "Try again" instead of looping.
      if (now is AiFailed) return;
      if (removed) {
        state = AiSetup.removed;
        return;
      }
    }
    if (!anyNetwork && !await ref.read(aiOnWifiProvider)()) {
      if (ref.mounted) state = AiSetup.askFirst;
      return;
    }
    if (!ref.mounted) return;
    state = AiSetup.running;
    await models.download(option);
  }

  Future<void> switchOn() async {
    await ref.read(aiPreferenceProvider.notifier).set(AiPreference.auto);
    if (ref.mounted) await start(tapped: true);
  }
}

final aiSetupProvider = NotifierProvider<AiSetupController, AiSetup>(
  AiSetupController.new,
);
