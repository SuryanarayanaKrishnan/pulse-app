import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// An in-memory secure storage behind the plugin's method channel that files
/// each value where the real plugin would, so a value written with one set
/// of options is only found again with options that address the same place.
///
/// Where values live, per flutter_secure_storage 11.2 (read in its sources):
/// * Android (`FlutterSecureStorageConfig`): the shared-preferences file and
///   key prefix come from `storageNamespace` and `preferencesKeyPrefix`, and
///   the value is encrypted with `keyCipherAlgorithm` and
///   `storageCipherAlgorithm`. `resetOnError`, `migrateOnAlgorithmChange` and
///   `migrateWithBackup` only steer what happens after an error or an
///   algorithm change.
/// * iOS (`FlutterSecureStorage.swift`): the keychain item is found by
///   account (key), service (`accountName`), access group (`groupId`) and
///   `synchronizable`. A read also searches every other accessibility level
///   (`crossAccessibilityQueries`), so `accessibility` does not hide an item.
///
/// [failReads] makes every read throw like a keystore that can't decrypt;
/// [failWrites] does the same for writes. Successful writes are counted.
class PlacedSecureStorage {
  final places = <String, Map<String, String>>{};
  bool failReads = false;
  bool failWrites = false;
  int writes = 0;

  static const channel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );

  /// Routes the plugin's channel here until the test ends.
  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, _handle);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  static String placeOf(Map<String, String> o) {
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return 'apple|${o['accountName'] ?? ''}|${o['groupId'] ?? ''}|'
            '${o['synchronizable'] ?? 'false'}';
      default:
        return 'android|${o['storageNamespace'] ?? ''}|'
            '${o['preferencesKeyPrefix'] ?? ''}|'
            '${o['keyCipherAlgorithm'] ?? ''}|'
            '${o['storageCipherAlgorithm'] ?? ''}';
    }
  }

  /// Every value, wherever it was filed.
  Map<String, String> get everything => {for (final p in places.values) ...p};

  Future<Object?> _handle(MethodCall call) async {
    final args = (call.arguments as Map?) ?? const {};
    final options = Map<String, String>.from(
      (args['options'] as Map?)?.cast<String, String>() ?? const {},
    );
    final at = places.putIfAbsent(placeOf(options), () => {});
    final key = args['key'] as String?;
    void readGate() {
      if (failReads) {
        throw PlatformException(code: 'read_failed', message: 'synthetic');
      }
    }

    switch (call.method) {
      case 'read':
        readGate();
        return at[key];
      case 'readAll':
        readGate();
        return Map<String, String>.of(at);
      case 'containsKey':
        readGate();
        return at.containsKey(key);
      case 'write':
        if (failWrites) {
          throw PlatformException(code: 'write_failed', message: 'synthetic');
        }
        writes++;
        at[key!] = args['value'] as String;
        return null;
      case 'delete':
        at.remove(key);
        return null;
      case 'deleteAll':
        at.clear();
        return null;
    }
    return null;
  }
}

/// A made-up but well-formed session whose access token expires in an hour,
/// so gotrue takes it as is without calling the server.
String syntheticSessionJson({String refreshToken = 'synthetic-refresh-1'}) {
  String b64(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(hours: 1));
  final jwt = [
    b64({'alg': 'HS256', 'typ': 'JWT'}),
    b64({
      'sub': '00000000-0000-0000-0000-000000000001',
      'role': 'authenticated',
      'exp': exp.millisecondsSinceEpoch ~/ 1000,
    }),
    'synthetic-signature',
  ].join('.');
  final session = Session(
    accessToken: jwt,
    refreshToken: refreshToken,
    expiresIn: 3600,
    tokenType: 'bearer',
    user: const User(
      id: '00000000-0000-0000-0000-000000000001',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-12-01T00:00:00Z',
    ),
  );
  return jsonEncode(session.toJson());
}
