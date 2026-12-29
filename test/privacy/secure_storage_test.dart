import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/backup_keystore.dart';
import 'package:pulse/backup/recovery_secret_store.dart';
import 'package:pulse/core/privacy/reset_everything.dart';
import 'package:pulse/core/privacy/secure_storage.dart';
import 'package:pulse/data/local/db_key.dart';
import 'package:pulse/data/statement_password_store.dart';
import 'package:pulse/household/secure_household_key_store.dart';

import 'secure_storage_fakes.dart';

/// The exact options each store used up to build 4c9b43d.
const _oldFirstUnlock = FlutterSecureStorage(
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
);
const _oldStatementPasswords = FlutterSecureStorage(
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
  aOptions: AndroidOptions(migrateWithBackup: false),
);
const _oldReset = FlutterSecureStorage();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('one shared secure storage configuration', () {
    test('iOS: this device only, readable after the first unlock', () {
      final m = pulseIOSOptions.toMap();
      expect(m['accessibility'], 'first_unlock_this_device');
      expect(m['synchronizable'], 'false');
      // Same keychain service and group as before.
      expect(m['accountName'], const IOSOptions().toMap()['accountName']);
      expect(m.containsKey('groupId'), isFalse);
    });

    test('Android: an unreadable value is reported, never deleted', () {
      expect(pulseAndroidOptions.toMap()['resetOnError'], 'false');
    });

    test('Android: only the error behaviour differs from what was used', () {
      final now = pulseAndroidOptions.toMap()..remove('resetOnError');
      final before = const AndroidOptions().toMap()..remove('resetOnError');
      expect(now, before);
      final statementBefore = const AndroidOptions(
        migrateWithBackup: false,
      ).toMap()..remove('resetOnError');
      expect(now, statementBefore);
    });
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    group('items written by build 4c9b43d still read (${platform.name})', () {
      late PlacedSecureStorage fake;
      setUp(() {
        debugDefaultTargetPlatformOverride = platform;
        fake = PlacedSecureStorage()..install();
      });
      tearDown(() => debugDefaultTargetPlatformOverride = null);

      test('the old and new options address the same place', () {
        final now = PlacedSecureStorage.placeOf(_paramsOf(pulseSecureStorage));
        for (final old in [
          _oldFirstUnlock,
          _oldStatementPasswords,
          _oldReset,
        ]) {
          expect(PlacedSecureStorage.placeOf(_paramsOf(old)), now);
        }
      });

      test('database key', () async {
        final before = SecureStorageKeyStore(storage: _oldFirstUnlock);
        final key = await before.loadOrCreate();
        await before.replace(key); // also leaves a .prev copy
        final writesBefore = fake.writes;

        final after = SecureStorageKeyStore();
        expect(await after.loadOrCreate(), key);
        expect(await after.previousKey(), key);
        expect(fake.writes, writesBefore, reason: 'no new key was made');
      });

      test('backup data key and household key', () async {
        final data = Uint8List.fromList(List.generate(32, (i) => i));
        await SecureBackupKeyStore(storage: _oldFirstUnlock).save(data);
        await SecureHouseholdKeyStore(storage: _oldFirstUnlock).save(data);

        expect(await SecureBackupKeyStore().load(), data);
        expect(await SecureHouseholdKeyStore().load(), data);
      });

      test('recovery phrase', () async {
        final dir = await Directory.systemTemp.createTemp('pulse_rp');
        addTearDown(() => dir.delete(recursive: true));
        await SecureRecoverySecretStore(
          storage: _oldFirstUnlock,
          android: false,
          androidFilesDir: () async => dir,
        ).save('alpha bravo charlie');

        final after = SecureRecoverySecretStore(
          android: false,
          androidFilesDir: () async => dir,
        );
        expect(await after.load(), 'alpha bravo charlie');
      });

      test('statement passwords and details', () async {
        final before = SecureStatementPasswordStore(
          storage: _oldStatementPasswords,
        );
        await before.save('synthbank', 'synthetic-pw');
        final after = SecureStatementPasswordStore();
        expect(await after.read('synthbank'), 'synthetic-pw');
        expect((await after.saved()).single.institution, 'synthbank');
      });

      test('erasing the phone still finds and clears them', () async {
        await _oldFirstUnlock.write(key: 'pulse.household.key.v1', value: 'x');
        await _oldFirstUnlock.write(key: 'pulse.db.key.v1', value: 'k');
        await _oldStatementPasswords.write(
          key: 'pulse.statement_pw.v1.synthbank',
          value: 'p',
        );
        await _oldReset.write(key: 'pulse.backup.datakey.v1', value: 'd');
        expect(
          await wipeSecureStorage(pulseSecureStorage, keep: isDatabaseKey),
          isEmpty,
        );
        expect(fake.everything.keys, ['pulse.db.key.v1']);
        expect(await wipeSecureStorage(pulseSecureStorage), isEmpty);
        expect(fake.everything, isEmpty);
      });
    });
  }

  group('a failed keystore read never costs the database key', () {
    late PlacedSecureStorage fake;
    setUp(() => fake = PlacedSecureStorage()..install());

    test(
      'reports a recoverable error, keeps the key, works on retry',
      () async {
        await pulseSecureStorage.write(key: 'pulse.db.key.v1', value: 'orig');
        fake.failReads = true;
        final keys = SecureStorageKeyStore();

        final err = await keys.loadOrCreate().then<Object?>(
          (_) => null,
          onError: (Object e) => e,
        );
        expect(err, isA<SecureStorageReadError>());
        expect('$err', contains('Nothing was deleted'));
        expect('$err', isNot(contains('orig')));
        expect(fake.writes, 1, reason: 'no replacement key was written');
        expect(fake.everything['pulse.db.key.v1'], 'orig');

        fake.failReads = false;
        expect(await keys.loadOrCreate(), 'orig');
      },
    );

    test('replace() does not run blind when the old key is unreadable', () {
      fake.failReads = true;
      expect(
        SecureStorageKeyStore().replace('new'),
        throwsA(isA<SecureStorageReadError>()),
      );
    });

    test('the recovery phrase reports a failed read, never "none"', () async {
      final dir = await Directory.systemTemp.createTemp('pulse_rp_lock');
      addTearDown(() => dir.delete(recursive: true));
      final ios = SecureRecoverySecretStore(
        android: false,
        androidFilesDir: () async => dir,
      );
      await ios.save('alpha bravo charlie');
      fake.failReads = true;
      await expectLater(ios.load(), throwsA(isA<SecureStorageReadError>()));
      expect(fake.everything['pulse.backup.phrase.v1'], 'alpha bravo charlie');
      fake.failReads = false;
      expect(await ios.load(), 'alpha bravo charlie');
    });

    test('Android falls back to its file copy while the keystore is '
        'unreadable, and rewrites nothing', () async {
      final dir = await Directory.systemTemp.createTemp('pulse_rp_file');
      addTearDown(() => dir.delete(recursive: true));
      final android = SecureRecoverySecretStore(
        android: true,
        androidFilesDir: () async => dir,
      );
      await android.save('delta echo foxtrot');
      final writes = fake.writes;
      fake.failReads = true;
      expect(await android.load(), 'delta echo foxtrot');
      expect(fake.writes, writes);
      // Nothing anywhere: a failed read still says so.
      File('${dir.path}/$androidRecoveryFileName').deleteSync();
      await expectLater(android.load(), throwsA(isA<SecureStorageReadError>()));
    });

    test('readSecure tells "missing" from "could not read"', () async {
      expect(await readSecure(pulseSecureStorage, 'pulse.none'), isNull);
      fake.failReads = true;
      await expectLater(
        readSecure(pulseSecureStorage, 'pulse.none'),
        throwsA(
          isA<SecureStorageReadError>().having(
            (e) => e.key,
            'key',
            'pulse.none',
          ),
        ),
      );
    });
  });

  test('no store builds its own secure storage options any more', () {
    // Everything goes through pulseSecureStorage so the stores can't drift
    // apart again (one with different options could not see the others).
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.endsWith('core/privacy/secure_storage.dart')) continue;
      final src = f.readAsStringSync();
      if (RegExp(r'FlutterSecureStorage\(').hasMatch(src) ||
          RegExp(r'\b(IOSOptions|AndroidOptions)\(').hasMatch(src)) {
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty);
  });
}

Map<String, String> _paramsOf(FlutterSecureStorage s) =>
    defaultTargetPlatform == TargetPlatform.iOS
    ? s.iOptions.params
    : s.aOptions.params;
