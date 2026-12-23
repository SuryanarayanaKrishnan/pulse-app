import '../capture/kv_store.dart';
import '../data/local/database.dart';
import 'backup_exclusions.dart';

/// Preferences a person built up that live in the phone's key-value store, not
/// in the ledger database. The backup only copies the database, so on a new
/// phone these were silently lost: bank senders they had added stopped being
/// captured, the AI forgot what it learned, cashback-cap settings and
/// "this overspend was a one-off" answers reset. They are copied into the
/// database's settings table before a backup ([mirrorKvToDb]) and put back
/// when the app opens on a restored database ([restoreKvFromDb]).
///
/// Only things worth keeping across phones: not tokens, install ids, caches or
/// one-time "seen" flags. Never the plan the person is on: an entitlement key
/// ([isEntitlementKey]) is skipped even if listed here, both ways (#651).
const mirroredKvKeys = <String>[
  'capture.user_senders',
  'ai.memory',
  'ai.learned_templates.v1',
  'ai.preference.v1',
  'ai.changes',
  'learning.merchant_memory',
  'learning.super_app_habits',
  'caps.prefs',
  'budget.overrun_oneoffs',
  'splits.autosettle.answers',
  'upsell.dismissed',
  'home.dashboards',
  'dismissed_digits',
  'mood_preference',
  'appearance',
  'setup.skipped',
  'setup.voice_done',
  'roundups.prefs',
  'salary.sorter.plans',
  'home.currency',
];

const _prefix = 'kv.';

/// Copies the current value of each [mirroredKvKeys] entry into [db]. A key
/// that is not set is cleared from the mirror too, so a removed preference
/// does not come back from an old backup. Returns how many were written.
Future<int> mirrorKvToDb(KvStore kv, PulseDatabase db) async {
  var n = 0;
  for (final k in mirroredKvKeys) {
    if (isEntitlementKey(k)) continue;
    final v = await kv.read(k);
    if (v == null || v.isEmpty) {
      if (await db.setting('$_prefix$k') != null) {
        await db.putSetting('$_prefix$k', '');
      }
      continue;
    }
    await db.putSetting('$_prefix$k', v);
    n++;
  }
  return n;
}

/// Puts mirrored preferences back into [kv] where this phone has none. A
/// value already on the phone is never overwritten. Returns how many came back.
Future<int> restoreKvFromDb(KvStore kv, PulseDatabase db) async {
  var n = 0;
  for (final k in mirroredKvKeys) {
    if (isEntitlementKey(k)) continue;
    final v = await db.setting('$_prefix$k');
    if (v == null || v.isEmpty) continue;
    final here = await kv.read(k);
    if (here != null && here.isNotEmpty) continue;
    await kv.write(k, v);
    n++;
  }
  return n;
}
