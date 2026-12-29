import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/recovery_secret_store.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/privacy/reset_everything.dart';
import 'package:pulse/core/privacy/secure_storage.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/protected_files.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'secure_storage_fakes.dart';

/// A native capture buffer behind its method channel, like Android's
/// `CaptureStore` (200 at a time) and the iPhone inbox.
class _FakeBuffer {
  _FakeBuffer(this.channel, int items)
    : ids = [for (var i = 0; i < items; i++) 'id-$i'];
  final MethodChannel channel;
  final List<String> ids;

  void install() {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'peekPending':
          return [
            for (final id in ids.take(200)) {'id': id, 'body': 'synthetic'},
          ];
        case 'ackPending':
          final gone = ((call.arguments as Map)['ids'] as List).toSet();
          ids.removeWhere(gone.contains);
          return null;
      }
      return null;
    });
    addTearDown(() => m.setMockMethodCallHandler(channel, null));
  }
}

void _write(Directory dir, String path, [String body = 'synthetic']) {
  final f = File('${dir.path}/$path');
  f.parent.createSync(recursive: true);
  f.writeAsStringSync(body);
}

List<String> _names(Directory d) => d.existsSync()
    ? (d.listSync().map((e) => e.path.split('/').last).toList()..sort())
    : const [];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test(
    'wipeLedger removes every row, including settings and accounts',
    () async {
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.appSettings)
          .insert(AppSettingsCompanion.insert(key: 'name', value: 'Sam'));
      expect(await db.select(db.appSettings).get(), isNotEmpty);

      await wipeLedger(db);

      expect(await db.select(db.categories).get(), isEmpty);
      expect(await db.select(db.appSettings).get(), isEmpty);
      expect(await db.select(db.transactions).get(), isEmpty);
      expect(await db.select(db.accounts).get(), isEmpty);
      // Foreign keys are back on afterwards.
      final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
      expect(fk.data.values.first, 1);
    },
  );

  test('the database key is told apart from everything else', () {
    expect(isDatabaseKey('pulse.db.key.v1'), isTrue);
    expect(isDatabaseKey('pulse.db.key.v1.prev'), isTrue);
    expect(isDatabaseKey('pulse.backup.datakey.v1'), isFalse);
    expect(isDatabaseKey('pulse.backup.phrase.v1'), isFalse);
    expect(isDatabaseKey('pulse.household.key.v1'), isFalse);
  });

  test('only Pulse data files are picked out of Application Support', () {
    for (final n in [
      'pulse.db',
      'pulse.db-wal',
      'pulse.db-shm',
      'pulse.db-journal',
      'pulse.db.before-restore',
      'pulse.db.restore-wal',
      'pulse-household-h1.json',
      'pulse-split-g1.json',
      'pulse-sync-state.json',
      androidRecoveryFileName,
    ]) {
      expect(isPulseDataFile(n), isTrue, reason: n);
    }
    for (final n in ['voice', 'flutter_assets', 'notes.txt']) {
      expect(isPulseDataFile(n), isFalse, reason: n);
    }
  });

  group('Erase everything on this phone', () {
    late Directory root, support, documents, temp;
    late PlacedSecureStorage secure;
    late PulseDatabase db;
    late _FakeBuffer android, iphone;
    var widgetCleared = false;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('pulse_erase');
      support = Directory('${root.path}/support')..createSync();
      documents = Directory('${root.path}/documents')..createSync();
      temp = Directory('${root.path}/tmp')..createSync();
      secure = PlacedSecureStorage()..install();
      android = _FakeBuffer(const MethodChannel('pulse/ingest'), 450)
        ..install();
      iphone = _FakeBuffer(const MethodChannel('pulse/shortcut_inbox'), 3)
        ..install();
      widgetCleared = false;

      // A phone that has been used for a while.
      db = PulseDatabase(NativeDatabase(File('${support.path}/pulse.db')));
      await db.putSetting('device.ai.askHistory', '["synthetic"]');
      for (final k in [
        'pulse.db.key.v1',
        'pulse.backup.datakey.v1',
        'pulse.backup.key.v1',
        'pulse.backup.phrase.v1',
        'pulse.household.key.v1',
        'pulse.statement_pw.v1.synthbank',
        'pulse.statement_details.v1',
        'pulse.auth.session.v1',
        'pulse.vault.release.v1',
      ]) {
        await pulseSecureStorage.write(key: k, value: 'synthetic');
      }
      _write(support, 'pulse.db.before-restore');
      _write(support, '$protectedFilesFolder/doc.pdf.enc');
      _write(support, 'locked_statements/st.pdf');
      _write(support, 'PulseInbox/1.json');
      _write(support, 'merchant_logos/shop.png');
      _write(support, 'pulse-household-h1.json');
      _write(support, 'pulse-split-g1.json');
      _write(support, 'pulse-sync-state.json');
      _write(support, androidRecoveryFileName);
      _write(support, 'voice/v1/model.onnx'); // bundled model copy, not theirs
      _write(documents, '$legacyAttachmentsFolder/id-scan.jpg');
      _write(temp, 'pulse-export/backup.pulse');
      _write(temp, 'picked.jpg');
      SharedPreferences.setMockInitialValues({
        'pulse.session.onboarded': '1',
        'pulse.capture.user_senders': '["SYNTHBANK"]',
      });
    });

    tearDown(() async {
      try {
        await db.close();
      } catch (_) {}
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    LocalDataEraser eraser({Future<Directory> Function()? supportDir}) =>
        LocalDataEraser(
          recovery: SecureRecoverySecretStore(
            android: true,
            androidFilesDir: () async => support,
          ),
          supportDir: supportDir ?? () async => support,
          documentsDir: () async => documents,
          scratchDirs: () async => [temp],
          clearWidget: () async => widgetCleared = true,
          files: true,
        );

    test('leaves no secure item, preference, document or buffer', () async {
      final result = await eraser().erase(db: db);

      expect(result.left, isEmpty);
      expect(secure.everything, isEmpty, reason: 'keys and passwords gone');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
      expect(_names(support), ['voice']);
      expect(
        Directory('${documents.path}/$legacyAttachmentsFolder').existsSync(),
        isFalse,
      );
      expect(_names(temp), isEmpty);
      expect(android.ids, isEmpty, reason: 'more than one batch of 200');
      expect(iphone.ids, isEmpty);
      expect(widgetCleared, isTrue);
    });

    test('the next start opens a new, empty database', () async {
      await eraser().erase(db: db);
      final fresh = PulseDatabase(
        NativeDatabase(File('${support.path}/pulse.db')),
      );
      addTearDown(fresh.close);
      expect(await fresh.setting('device.ai.askHistory'), isNull);
    });

    test(
      'keeps the database key while the database file is still there',
      () async {
        final result = await eraser(
          supportDir: () async => throw const FileSystemException('synthetic'),
        ).erase(db: db);

        expect(result.complete, isFalse);
        expect(result.left, containsAll(['app files', 'database file']));
        expect(secure.everything.keys, ['pulse.db.key.v1']);
        // Its rows are gone all the same (opening seeds the defaults again).
        final reopened = PulseDatabase(
          NativeDatabase(File('${support.path}/pulse.db')),
        );
        addTearDown(reopened.close);
        expect(await reopened.setting('device.ai.askHistory'), isNull);
        expect(
          (await reopened.select(reopened.appSettings).get()).map((r) => r.key),
          everyElement('seeded_at'),
        );
      },
    );

    test('shows the quiet screen while the database is still open', () async {
      var readWhileQuiet = false;
      appQuiesceHook = () async {
        await db.select(db.appSettings).get();
        readWhileQuiet = true;
      };
      addTearDown(() => appQuiesceHook = null);
      final result = await eraser().erase(db: db);
      expect(readWhileQuiet, isTrue);
      expect(result.complete, isTrue);
    });

    test('signs out, erases and starts the app again', () async {
      var restarted = false;
      appRestartHook = () async => restarted = true;
      addTearDown(() => appRestartHook = null);
      final session = SessionController(
        onboarded: true,
        signedIn: true,
        connected: true,
        requireSignIn: false,
        store: MemoryKvStore(),
      );
      final result = await eraseEverything(
        session: session,
        db: db,
        eraser: eraser(),
      );
      expect(result.complete, isTrue);
      expect(session.signedIn, isFalse);
      expect(session.connected, isFalse);
      expect(restarted, isTrue);
    });
  });

  test('Sign out keeps everything on this phone and the setup done', () async {
    final kv = MemoryKvStore()..data['session.connected'] = '1';
    final session = SessionController(
      onboarded: true,
      signedIn: true,
      connected: true,
      requireSignIn: true,
      store: kv,
    );
    await session.signOut(keepSetup: true);
    await Future<void>.delayed(Duration.zero);
    expect(session.signedIn, isFalse);
    expect(session.connected, isTrue);
    expect(kv.data['session.connected'], '1');
    expect(session.mustSignIn, isTrue, reason: 'signing back in is offered');

    session.signIn();
    expect(session.mustSignIn, isFalse);
    expect(session.connected, isTrue, reason: 'straight back home');
  });

  test('clearing capture buffers is harmless where there are none', () async {
    await clearNativeCaptureBuffers(
      channels: const [MethodChannel('pulse/none')],
    );
  });
}
