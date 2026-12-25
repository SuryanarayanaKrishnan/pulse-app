import 'db_snapshot.dart';

/// What must never travel in Pulse's encrypted backup or the key-value
/// mirror, whatever else is added to them later (#651).
///
/// Plus follows the App Store or Google Play account, not the backup: a
/// backup restored onto another phone, or opened by someone signed in to a
/// different store account, must never unlock Plus. The store is asked
/// again instead.
///
/// Today none of these is copied anyway: the backup holds only the ledger
/// database, and the mirror copies only the allow-listed `mirroredKvKeys`
/// (the beta's flag lives in raw shared preferences, the store's cache in
/// the keystore). This list keeps it that way if someone later mirrors a key
/// or writes one into `app_settings`, and drops any such entry found in an
/// older or hand-made backup.
const entitlementStorageKeys = <String>{
  // The beta's mock Plus flag (MockEntitlementService, shared preferences).
  'entitlement_plan',
  'entitlement_offer',
  'entitlement_since',
  // The store build's verified cache (SecureEntitlementCache, keystore).
  'pulse.billing.entitlement.v1',
};

/// The database table of small key/value settings, mirror included.
const settingsTable = 'app_settings';

/// True for a key that holds, or could hold, the plan the person is on: any
/// [entitlementStorageKeys] entry and anything under an `entitlement` or
/// `billing.` name, as written raw, by `SharedPrefsKvStore` (`pulse.`) or by
/// the mirror (`kv.`).
bool isEntitlementKey(String key) {
  var k = key.trim().toLowerCase();
  for (var changed = true; changed;) {
    changed = false;
    for (final prefix in const ['kv.', 'pulse.']) {
      if (k.startsWith(prefix)) {
        k = k.substring(prefix.length);
        changed = true;
      }
    }
  }
  if (entitlementStorageKeys.contains(key) ||
      entitlementStorageKeys.contains(k) ||
      entitlementStorageKeys.contains('pulse.$k')) {
    return true;
  }
  return k.startsWith('entitlement') || k.startsWith('billing.');
}

/// [d] without any [settingsTable] row whose key [isEntitlementKey]. Other
/// tables are returned unchanged.
TableDump withoutEntitlementRows(TableDump d) {
  if (d.name != settingsTable) return d;
  final i = d.indexOfColumn('key');
  if (i < 0) return d;
  return TableDump(d.name, d.columns, [
    for (final row in d.rows)
      if (!(row[i] is String && isEntitlementKey(row[i] as String))) row,
  ]);
}
