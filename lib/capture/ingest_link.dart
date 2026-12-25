import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Query parameter that carries this install's link key on a
/// `pulse://ingest` link. A link with the right key saves without asking;
/// any other link shows "Add this payment?" first.
const ingestKeyParam = 't';

/// How a `pulse://ingest` link's key compares with this install's key.
enum IngestLinkKey {
  /// The link carries this phone's key: it was set up from this app.
  matches,

  /// The link carries no key: a Shortcut made before keys existed, or a
  /// link from somewhere else.
  missing,

  /// The link carries a key, but not this phone's (another phone's, or one
  /// replaced since).
  other,
}

/// True when [presented] equals [expected]. Both are hashed first and the
/// two digests compared byte by byte without stopping early, so the time
/// taken depends neither on the keys' lengths nor on how much of the key
/// was right.
bool constantTimeEquals(String presented, String expected) {
  final a = sha256.convert(utf8.encode(presented)).bytes;
  final b = sha256.convert(utf8.encode(expected)).bytes;
  var diff = a.length ^ b.length;
  for (var i = 0; i < a.length && i < b.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// [params] without the link key, for everything that reads, stores or
/// fingerprints a link's fields. The key is never kept with a payment, and
/// a Shortcut that gains the key still maps to the same payments.
Map<String, String> withoutIngestKey(Map<String, String> params) => {
  for (final e in params.entries)
    if (e.key != ingestKeyParam) e.key: e.value,
};

/// What to paste at the end of the link in a Shortcut's "Open URL" action
/// so its payments save without asking.
String ingestKeySuffix(String key) =>
    '&$ingestKeyParam=${Uri.encodeQueryComponent(key)}';
