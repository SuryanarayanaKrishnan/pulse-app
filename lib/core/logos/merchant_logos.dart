import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../env/env.dart';

/// Asks for one shop's logo by its website. Returns the PNG bytes, or null
/// when the service has no logo for it. Throws when the phone is offline or
/// the service fails, so the next try can come later.
typedef LogoFetch = Future<Uint8List?> Function(String domain);

/// The folder, inside Application Support, where saved logos are kept.
const merchantLogosFolder = 'merchant_logos';

/// Real shop logos, fetched from Logo.dev and kept on the phone.
///
/// On by default (the owner's choice, Dec 16), with an off switch under
/// Settings > Look and notifications > Shop logos, and hidden when the build
/// has no Logo.dev key. Someone who answered "Not now" before keeps them off. A request carries one thing: the website of a
/// well-known shop Pulse already recognised on the phone (see
/// brand_domains.dart). Never an amount, a date, a card or a raw bank message.
///
/// Each logo is saved in the app's own folder and reused for 30 days, so a
/// shop is asked for about once a month whatever the size of the list. A shop
/// with no logo is remembered for 7 days. Offline, or before a logo arrives,
/// the row shows its initials mark.
class MerchantLogos extends ChangeNotifier {
  MerchantLogos({
    LogoFetch? fetch,
    Future<Directory?> Function()? cacheDir,
    DateTime Function()? now,
  }) : _fetchOverride = fetch,
       _cacheDir = cacheDir ?? _defaultCacheDir,
       _now = now ?? DateTime.now;

  /// The one the app uses. Tests swap in their own.
  static MerchantLogos instance = MerchantLogos();

  static const prefsKey = 'merchant_logos.enabled';
  static const bankPrefsKey = 'bank_logos.enabled';
  static const promptPrefsKey = 'merchant_logos.prompt_seen';
  static const keep = Duration(days: 30);
  static const keepMiss = Duration(days: 7);
  static const retryAfterError = Duration(minutes: 10);

  /// Largest file accepted: a 128 px PNG is a few kB.
  static const maxBytes = 200 * 1024;

  /// Tests only: pretend the build has a Logo.dev key.
  @visibleForTesting
  static bool? debugAvailable;

  /// True when this build can fetch logos at all.
  static bool get available => debugAvailable ?? Env.logoDevKey.isNotEmpty;

  final LogoFetch? _fetchOverride;
  final Future<Directory?> Function() _cacheDir;
  final DateTime Function() _now;

  bool _on = true;
  bool _bankOn = true;
  bool _promptSeen = false;
  final _memory = <String, Uint8List>{};
  final _misses = <String>{};
  final _waitUntil = <String, DateTime>{};
  final _loading = <String, Future<void>>{};
  Dio? _dio;

  /// Whether rows should show shop logos. On by default; Settings turns it
  /// off, which stops fetching and deletes the saved logos.
  bool get enabled => _on && available;

  /// Whether bank plates may fetch bank logos. On by default: the only
  /// thing sent is a bank's public website, for a bank whose card the
  /// person already added — no shop, amount or account. Settings can
  /// turn it off, which stops fetching and shows typeset wordmarks.
  bool get bankEnabled => _bankOn && available;

  /// One-tap opt-in on Everything found: only when this build can fetch
  /// logos, they are still off, and the person has not answered before.
  /// Consent stays explicit; Settings keeps the switch either way.
  bool get showPrompt => available && !_on && !_promptSeen;

  /// Reads the saved choice. Safe to call without storage.
  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final bank = p.getBool(bankPrefsKey) ?? true;
      final seen = p.getBool(promptPrefsKey) ?? false;
      // No saved choice: on, unless they answered "Not now" on the old
      // Everything found prompt, which only saved that it was seen.
      final v = p.getBool(prefsKey) ?? !seen;
      if (v != _on || bank != _bankOn || seen != _promptSeen) {
        _on = v;
        _bankOn = bank;
        _promptSeen = seen;
        notifyListeners();
      }
    } catch (_) {
      // No storage: keeps the default.
    }
  }

  /// Turns logos on or off. Off also deletes the saved logos.
  Future<void> setEnabled(bool on) async {
    _on = on;
    _promptSeen = true;
    if (!on) {
      _memory.clear();
      _misses.clear();
      _waitUntil.clear();
    }
    // The switch and every row change at once; deleting the saved files
    // can take a moment on a slow disk and must not hold the switch back.
    notifyListeners();
    if (!on) await _clearDisk();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(prefsKey, on);
      await p.setBool(promptPrefsKey, true);
    } catch (_) {}
  }

  /// Turns bank logos on or off (default on; see [bankEnabled]).
  Future<void> setBankEnabled(bool on) async {
    _bankOn = on;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(bankPrefsKey, on);
    } catch (_) {}
  }

  /// The logo for [domain] if it is ready. When it is not, starts getting it
  /// (from the phone first, then the service) and returns null; listeners
  /// hear when it arrives.
  Uint8List? logoFor(String domain, {bool bank = false}) {
    if (!(bank ? bankEnabled : enabled)) return null;
    final hit = _memory[domain];
    if (hit != null) return hit;
    if (_misses.contains(domain) || _loading.containsKey(domain)) return null;
    final wait = _waitUntil[domain];
    if (wait != null && _now().isBefore(wait)) return null;
    // A block, not an arrow: an arrow would hand whenComplete the removed
    // future (this one), which would then wait on itself.
    _loading[domain] = _get(domain, bank: bank).whenComplete(() {
      _loading.remove(domain);
    });
    return null;
  }

  /// Tests only: waits for every logo being fetched.
  @visibleForTesting
  Future<void> settle() => Future.wait(_loading.values.toList());

  Future<void> _get(String domain, {bool bank = false}) async {
    final dir = await _safeDir();
    final file = dir == null ? null : File('${dir.path}/$domain.png');
    final missFile = dir == null ? null : File('${dir.path}/$domain.none');
    Uint8List? stale;
    try {
      if (file != null && file.existsSync()) {
        final bytes = await file.readAsBytes();
        if (_fresh(file, keep)) return _found(domain, bytes, bank: bank);
        stale = bytes;
      } else if (missFile != null &&
          missFile.existsSync() &&
          _fresh(missFile, keepMiss)) {
        _misses.add(domain);
        return;
      }
    } catch (_) {
      // A broken cache file is fetched again.
    }
    try {
      final bytes = await (_fetchOverride ?? _fetch)(domain);
      if (!(bank ? _bankOn : _on)) return;
      if (bytes == null || !_looksLikePng(bytes)) {
        _misses.add(domain);
        await _write(missFile, Uint8List(0));
        if (stale != null) await _delete(file);
        return;
      }
      await _write(file, bytes);
      await _delete(missFile);
      _found(domain, bytes, bank: bank);
    } catch (_) {
      // Offline or the service failed: keep an older logo if there is one,
      // otherwise the initials, and try again later.
      _waitUntil[domain] = _now().add(retryAfterError);
      if (stale != null) _found(domain, stale, bank: bank);
    }
  }

  void _found(String domain, Uint8List bytes, {bool bank = false}) {
    if (!(bank ? _bankOn : _on)) return;
    _memory[domain] = bytes;
    notifyListeners();
  }

  bool _fresh(File f, Duration age) =>
      _now().difference(f.lastModifiedSync()) < age;

  Future<Uint8List?> _fetch(String domain) async {
    final dio = _dio ??= Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
        responseType: ResponseType.bytes,
        validateStatus: (s) => s != null && s < 500,
      ),
    );
    final res = await dio.get<List<int>>(
      'https://img.logo.dev/${Uri.encodeComponent(domain)}',
      queryParameters: {
        'token': Env.logoDevKey,
        'size': 64,
        'retina': true,
        'format': 'png',
        'fallback': 404,
      },
    );
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200 || res.data == null) {
      throw StateError('logo ${res.statusCode}');
    }
    final data = res.data!;
    if (data.length > maxBytes) return null;
    return Uint8List.fromList(data);
  }

  static bool _looksLikePng(Uint8List b) =>
      b.length > 8 &&
      b.length <= maxBytes &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47;

  Future<Directory?> _safeDir() async {
    try {
      final d = await _cacheDir();
      if (d != null && !d.existsSync()) d.createSync(recursive: true);
      return d;
    } catch (_) {
      return null;
    }
  }

  static Future<Directory?> _defaultCacheDir() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/$merchantLogosFolder');
  }

  Future<void> _write(File? f, Uint8List bytes) async {
    if (f == null) return;
    try {
      await f.writeAsBytes(bytes, flush: true);
      // Stamp with the same clock _fresh judges by, so cache age never
      // depends on two different notions of "now".
      f.setLastModifiedSync(_now());
    } catch (_) {}
  }

  Future<void> _delete(File? f) async {
    if (f == null) return;
    try {
      if (f.existsSync()) await f.delete();
    } catch (_) {}
  }

  Future<void> _clearDisk() async {
    try {
      final d = await _cacheDir();
      if (d != null && d.existsSync()) await d.delete(recursive: true);
    } catch (_) {}
  }

  /// "Not now" on the Everything found prompt: never ask again there;
  /// the Settings switch remains available.
  Future<void> dismissPrompt() async {
    _promptSeen = true;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(promptPrefsKey, true);
    } catch (_) {}
  }
}
