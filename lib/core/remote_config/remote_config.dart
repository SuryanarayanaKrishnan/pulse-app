import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../capture/kv_store.dart';
import 'signed_content.dart';

export 'signed_content.dart';

/// One feature flag from the backend config.
class RemoteFlag {
  const RemoteFlag({required this.enabled, this.rolloutPct = 100, this.plan});
  final bool enabled;

  /// 0..100. Decided on this phone from a random local id, so the server
  /// never learns who is asking.
  final int rolloutPct;

  /// Optional hint ('plus') for flags that sit behind a paid plan.
  final String? plan;

  factory RemoteFlag.fromJson(Map<String, Object?> j) => RemoteFlag(
    enabled: j['enabled'] == true,
    rolloutPct: (j['rollout_pct'] as num?)?.toInt().clamp(0, 100) ?? 100,
    plan: j['plan'] as String?,
  );
}

/// A parsed config document (flags and params).
class RemoteConfig {
  const RemoteConfig({
    required this.version,
    this.flags = const {},
    this.params = const {},
    this.killSwitches = const [],
    this.minSupportedBuild = 0,
  });

  final int version;
  final Map<String, RemoteFlag> flags;
  final Map<String, Object?> params;
  final List<String> killSwitches;
  final int minSupportedBuild;

  factory RemoteConfig.fromJson(Map<String, Object?> j) => RemoteConfig(
    version: (j['version'] as num).toInt(),
    flags: {
      for (final e in ((j['flags'] as Map?) ?? const {}).entries)
        e.key as String: RemoteFlag.fromJson(
          Map<String, Object?>.from(e.value as Map),
        ),
    },
    params: Map<String, Object?>.from((j['params'] as Map?) ?? const {}),
    killSwitches: [
      for (final k in (j['kill_switches'] as List?) ?? const []) '$k',
    ],
    minSupportedBuild: (j['min_supported_build'] as num?)?.toInt() ?? 0,
  );
}

/// Stable 0..99 bucket for [installId] and [flag] (FNV-1a), so a flag at
/// 20% reaches the same 20% of phones every time and different flags
/// pick different phones.
int rolloutBucket(String installId, String flag) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode('$installId:$flag')) {
    h = ((h ^ b) * 0x01000193) & 0xffffffff;
  }
  return h % 100;
}

/// Feature flags and tunable parameters from the backend, usable offline.
///
/// Order of trust: last verified download, else the bundled
/// `assets/config/remote_config.json`. A download is applied only when its
/// signature checks out under [mode] (see [SignedContentMode]) and its
/// version is newer. Release builds accept only content signed by the key
/// built into the app ([publicKeyB64]). Nothing identifying is ever sent.
class RemoteConfigService {
  RemoteConfigService({
    required this.kv,
    this.dio,
    this.publicKeyB64 = '',
    SignedContentMode? mode,
    this.bundled,
    this.path = '/v1/config',
    this.randomId,
  }) : verifier = SignedContentVerifier(
         publicKeyB64: publicKeyB64,
         mode: mode,
         pinStore: kv,
         pinKey: _pinKey,
       );

  final KvStore kv;
  final Dio? dio;
  final String publicKeyB64;

  /// Checks downloads and saved copies; shared with [ContentPackService].
  final SignedContentVerifier verifier;
  SignedContentMode get mode => verifier.mode;
  final Future<String> Function()? bundled;
  final String path;
  final String Function()? randomId;

  static const _cacheKey = 'remote_config.cached';
  static const _cacheSigKey = 'remote_config.cached_sig';
  static const _pinKey = 'remote_config.pinned_key';
  static const _idKey = 'remote_config.install_id';

  RemoteConfig _config = const RemoteConfig(version: 0);
  String _installId = '';
  RemoteConfig get config => _config;

  /// Whether [name] is switched off by a kill switch (`name` itself or `pack:name`).
  bool isKilled(String name) => _config.killSwitches.contains(name);

  /// True when this phone is inside [pct] percent for [key] (stable per phone).
  bool inRollout(String key, int pct) =>
      pct >= 100 || (pct > 0 && rolloutBucket(_installId, key) < pct);

  /// Loads cached or bundled config. Call once at startup; never throws.
  Future<void> load() async {
    _installId = await kv.read(_idKey) ?? '';
    if (_installId.isEmpty) {
      _installId =
          randomId?.call() ??
          DateTime.now().microsecondsSinceEpoch.toRadixString(36);
      await kv.write(_idKey, _installId);
    }
    final bundledCfg = await _parse(await (bundled ?? _bundledAsset)());
    var best = bundledCfg;
    final cached = await kv.read(_cacheKey);
    if (cached != null) {
      final c = await _trustedCached(cached);
      if (c != null && (best == null || c.version >= best.version)) best = c;
    }
    _config = best ?? _config;
  }

  Future<String> _bundledAsset() =>
      rootBundle.loadString('assets/config/remote_config.json');

  /// The saved download, when [verifier] still trusts it.
  Future<RemoteConfig?> _trustedCached(String raw) async {
    try {
      final payload = Map<String, Object?>.from(jsonDecode(raw) as Map);
      if (!await verifier.storedCopyIsTrusted(
        payload,
        await kv.read(_cacheSigKey),
      )) {
        return null;
      }
      return RemoteConfig.fromJson(payload);
    } on Object {
      return null;
    }
  }

  Future<RemoteConfig?> _parse(String raw) async {
    try {
      return RemoteConfig.fromJson(
        Map<String, Object?>.from(jsonDecode(raw) as Map),
      );
    } on Object {
      return null;
    }
  }

  /// Checks a `{payload, signature}` envelope from the backend and returns
  /// its payload, or null when it must not be used (see
  /// [SignedContentVerifier.open]).
  Future<Map<String, Object?>?> verifyEnvelope(
    Map<String, Object?> data,
  ) async => (await verifier.open(data))?.payload;

  /// Like [verifyEnvelope], keeping the signature so a saved copy can be
  /// checked again on the next start.
  Future<SignedPayload?> openEnvelope(Map<String, Object?> data) =>
      verifier.open(data);

  /// Fetches a newer signed config. True when one was applied.
  Future<bool> refresh() async {
    final client = dio;
    // Without a built-in key a release build could not use the answer.
    if (client == null || !verifier.canAcceptDownloads) return false;
    try {
      final res = await client.get<Object?>(path);
      final data = res.data;
      if (data is! Map) return false;
      final opened = await openEnvelope(Map<String, Object?>.from(data));
      if (opened == null) return false;
      final payload = opened.payload;
      final next = RemoteConfig.fromJson(payload);
      if (next.version <= _config.version) return false;
      await kv.write(_cacheKey, jsonEncode(payload));
      await _writeSig(_cacheSigKey, opened.signature);
      _config = next;
      return true;
    } on Object {
      return false;
    }
  }

  Future<void> _writeSig(String key, String? sig) async {
    if (sig == null) {
      await kv.remove(key);
    } else {
      await kv.write(key, sig);
    }
  }

  /// Whether [flag] is on for this phone. Unknown flags, kill-switched
  /// flags and disabled flags are off.
  bool isOn(String flag) {
    if (_config.killSwitches.contains(flag)) return false;
    final f = _config.flags[flag];
    if (f == null || !f.enabled) return false;
    if (f.rolloutPct >= 100) return true;
    return rolloutBucket(_installId, flag) < f.rolloutPct;
  }

  T param<T>(String key, T fallback) {
    final v = _config.params[key];
    return v is T ? v : fallback;
  }
}
