/// Signature checks for content the backend delivers: `/v1/config`, content
/// packs and the shared merchant map (docs/SIGNED_CONTENT.md).
library;

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;

import '../../capture/kv_store.dart';

/// How downloaded content is checked before the app uses it.
enum SignedContentMode {
  /// Release builds: a download is used only when it is signed by the
  /// Ed25519 key built into the app (`CONFIG_PUBLIC_KEY`). A key sent by the
  /// server is never used. With no key built in, nothing downloaded is used
  /// and the app runs on its bundled copies.
  builtInKeyOnly,

  /// Debug builds and tests only, chosen explicitly: the built-in key when
  /// there is one, else a key pinned on first contact, else unsigned content
  /// is accepted. Lets local development run against a backend that does
  /// not sign yet.
  development;

  /// The mode for this build. Release builds are always [builtInKeyOnly];
  /// other builds use [development] only when `--dart-define=
  /// ALLOW_UNSIGNED_CONTENT=true` is passed.
  static SignedContentMode forBuild({
    bool release = kReleaseMode,
    bool allowUnsigned = const bool.fromEnvironment('ALLOW_UNSIGNED_CONTENT'),
  }) => !release && allowUnsigned
      ? SignedContentMode.development
      : SignedContentMode.builtInKeyOnly;
}

/// Canonical JSON identical to the backend's: sorted keys, no spaces.
String canonicalJson(Object? v) {
  Object? norm(Object? x) {
    if (x is Map) {
      final keys = x.keys.map((k) => '$k').toList()..sort();
      return {for (final k in keys) k: norm(x[k])};
    }
    if (x is List) return [for (final e in x) norm(e)];
    return x;
  }

  return jsonEncode(norm(v));
}

/// True when [b64] is a base64 Ed25519 public key (32 bytes).
bool isEd25519PublicKey(String b64) {
  if (b64.isEmpty) return false;
  try {
    return base64.decode(b64).length == 32;
  } on FormatException {
    return false;
  }
}

/// Whether [signatureB64] is a valid Ed25519 signature of the canonical JSON
/// of [payload] under [publicKeyB64]. Never throws.
Future<bool> verifyConfigSignature({
  required Map<String, Object?> payload,
  required String signatureB64,
  required String publicKeyB64,
}) async {
  try {
    if (!isEd25519PublicKey(publicKeyB64)) return false;
    final sig = base64.decode(signatureB64);
    if (sig.length != 64) return false;
    return await Ed25519().verify(
      utf8.encode(canonicalJson(payload)),
      signature: Signature(
        sig,
        publicKey: SimplePublicKey(
          base64.decode(publicKeyB64),
          type: KeyPairType.ed25519,
        ),
      ),
    );
  } on Object {
    return false;
  }
}

/// A payload whose signature was checked, with that signature (null only in
/// [SignedContentMode.development] for unsigned content) so a cached copy
/// can be checked again on the next start.
class SignedPayload {
  const SignedPayload(this.payload, this.signature);
  final Map<String, Object?> payload;
  final String? signature;
}

/// Opens `{payload, signature}` envelopes and checks stored copies.
class SignedContentVerifier {
  SignedContentVerifier({
    required this.publicKeyB64,
    SignedContentMode? mode,
    this.pinStore,
    this.pinKey = 'remote_config.pinned_key',
  }) : mode = mode ?? SignedContentMode.forBuild();

  /// The key built into the app (base64), or empty.
  final String publicKeyB64;
  final SignedContentMode mode;

  /// Development mode only: where a key seen on first contact is pinned.
  final KvStore? pinStore;
  final String pinKey;

  bool get _strict => mode == SignedContentMode.builtInKeyOnly;

  /// True when downloads can be used at all in this build.
  bool get canAcceptDownloads => !_strict || isEd25519PublicKey(publicKeyB64);

  /// Checks an envelope from the backend. Returns the payload and its
  /// signature, or null when the content must not be used.
  ///
  /// [SignedContentMode.builtInKeyOnly]: only the built-in key; the
  /// envelope's `public_key` and any pinned key are ignored.
  /// [SignedContentMode.development]: built-in key, else the pinned key,
  /// else (first contact) the key the server sent, then pinned; with no key
  /// anywhere, unsigned content is accepted.
  Future<SignedPayload?> open(Map<String, Object?> data) async {
    final rawPayload = data['payload'];
    if (rawPayload is! Map) return null;
    final payload = Map<String, Object?>.from(rawPayload);
    final sig = data['signature'];
    final sigB64 = sig is String && sig.isNotEmpty ? sig : null;

    if (_strict) {
      if (sigB64 == null || !isEd25519PublicKey(publicKeyB64)) return null;
      final ok = await verifyConfigSignature(
        payload: payload,
        signatureB64: sigB64,
        publicKeyB64: publicKeyB64,
      );
      return ok ? SignedPayload(payload, sigB64) : null;
    }

    final pins = pinStore;
    final pinned = pins == null ? null : await pins.read(pinKey);
    final key = publicKeyB64.isNotEmpty ? publicKeyB64 : (pinned ?? '');
    final offered = data['public_key'];
    final candidate = key.isNotEmpty ? key : (offered is String ? offered : '');
    if (candidate.isEmpty) return SignedPayload(payload, sigB64);
    if (sigB64 == null ||
        !await verifyConfigSignature(
          payload: payload,
          signatureB64: sigB64,
          publicKeyB64: candidate,
        )) {
      return null;
    }
    if (key.isEmpty && pins != null) await pins.write(pinKey, candidate);
    return SignedPayload(payload, sigB64);
  }

  /// Whether a copy saved earlier (payload plus the signature saved beside
  /// it) may be used. Development mode keeps today's behaviour and trusts
  /// the saved copy; release builds check it again with the built-in key, so
  /// a copy saved without a signature, or under another key, is ignored and
  /// the bundled copy is used instead.
  Future<bool> storedCopyIsTrusted(
    Map<String, Object?> payload,
    String? signatureB64,
  ) async {
    if (!_strict) return true;
    if (signatureB64 == null || signatureB64.isEmpty) return false;
    return verifyConfigSignature(
      payload: payload,
      signatureB64: signatureB64,
      publicKeyB64: publicKeyB64,
    );
  }
}
