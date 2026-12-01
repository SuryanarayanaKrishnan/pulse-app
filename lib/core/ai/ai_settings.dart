/// Whether the on-device AI may run on this phone, and the person's switch.
///
/// Two separate questions:
///  * can this phone run it well? ([DeviceProfile] -> [AiTier]), and
///  * does the person want it? ([AiPreference], the off switch).
///
/// The AI runs only when both say yes. On a phone that cannot run it well the
/// download is not offered and the app uses rules only, exactly as before.
library;

import '../../capture/kv_store.dart';

/// What we know about the phone. Filled in by the platform layer; tests build
/// it by hand.
class DeviceProfile {
  const DeviceProfile({
    required this.ramMb,
    required this.is64Bit,
    this.freeStorageMb,
    this.lowRamDevice = false,
  });

  /// Total RAM in megabytes. 0 or less means unknown.
  final int ramMb;
  final bool is64Bit;

  /// Free storage for the model file. Null when unknown.
  final int? freeStorageMb;

  /// Android's own "low RAM device" flag.
  final bool lowRamDevice;
}

/// How much model this phone can carry.
enum AiTier {
  /// Rules only. The download is not offered.
  none,

  /// A very small model (about 0.5 to 0.6 billion parameters).
  small,

  /// A 1 to 2 billion parameter model.
  standard,
}

/// Picks the tier. Unknown RAM is treated as not capable (safe default).
AiTier aiTierFor(DeviceProfile d) {
  if (!d.is64Bit || d.lowRamDevice || d.ramMb <= 0) return AiTier.none;
  final storage = d.freeStorageMb;
  if (storage != null && storage < 2500) return AiTier.none;
  if (d.ramMb >= 6000) return AiTier.standard;
  if (d.ramMb >= 4000) return AiTier.small;
  return AiTier.none;
}

/// The person's choice. [auto] follows the phone: on only once a model has
/// been downloaded on a capable phone.
enum AiPreference { auto, on, off }

class AiSettings {
  AiSettings(this._kv);
  final KvStore _kv;
  static const _key = 'ai.preference.v1';

  Future<AiPreference> preference() async {
    final v = await _kv.read(_key);
    return AiPreference.values.where((p) => p.name == v).firstOrNull ??
        AiPreference.auto;
  }

  Future<void> setPreference(AiPreference p) => _kv.write(_key, p.name);
}

/// The single yes/no the rest of the app asks.
///
///  * [AiPreference.off]: never.
///  * [AiPreference.auto] / [AiPreference.on]: only when the phone is capable
///    and a model is installed. "On" cannot force the AI onto a phone that
///    cannot run it.
bool aiAllowed({
  required AiPreference preference,
  required AiTier tier,
  required bool modelInstalled,
}) => preference != AiPreference.off && tier != AiTier.none && modelInstalled;

/// True when the app may offer the model download at all.
bool aiDownloadOffered({
  required AiPreference preference,
  required AiTier tier,
}) => preference != AiPreference.off && tier != AiTier.none;
