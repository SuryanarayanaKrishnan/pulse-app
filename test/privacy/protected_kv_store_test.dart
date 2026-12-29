import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/kv_mirror.dart';
import 'package:pulse/capture/apple_shortcut.dart';
import 'package:pulse/capture/ingest_queue.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ai_memory.dart';
import 'package:pulse/core/ai/ask_history.dart';
import 'package:pulse/core/demo/demo_gate.dart';
import 'package:pulse/core/privacy/protected_kv_store.dart';
import 'package:pulse/data/api/ingest_api.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/family/pending_invites.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Synthetic values only. Each is distinctive so a stray copy is easy to find.
const _rawSms =
    'SYNTHBANK: AED 123.45 spent on card ending 4321 at Synthetic Cafe';
const _phone = '+971500000001';
const _invitee = 'Testperson Alpha';
const _askLine = 'How much did I spend at Synthetic Cafe?';
const _memoryText = 'Payday is the 25th (synthetic)';
const _token = 'pls_synthetic_token_value';

PendingIngest _item(String id) => PendingIngest(
  id: id,
  channel: IngestChannel.sms,
  payload: const {
    'raw_text': _rawSms,
    'fields': {'amount_minor': 12345, 'currency': 'AED', 'last4': '4321'},
  },
  createdAt: DateTime.utc(2026, 12, 20, 9),
);

Future<SendOutcome> _keep(PendingIngest _) async => SendOutcome.retry;

/// What build 4c9b43d left behind: the same storage classes, unchanged since
/// then, writing through plain preferences.
Future<void> _useOldBuild() async {
  final kv = SharedPrefsKvStore();
  await IngestQueue(store: kv, sender: _keep).enqueue(_item('sms:1'));
  await AskHistory(kv).add(
    AskChatRecord(
      id: 'chat-1',
      at: DateTime.utc(2026, 12, 20, 10),
      lines: const [(true, _askLine), (false, 'AED 40 this month.')],
    ),
  );
  await AiMemory(kv).add(MemoryKind.note, _memoryText);
  await PendingInvites(kv)
      .add(name: _invitee, relation: 'partner', phoneInput: _phone);
  await kv.write('ingest_token', _token);
  await kv.write('capture.user_senders', '["SYNTHBANK"]');
}

/// Plain preference keys a capture and Ask Pulse session may leave behind.
/// Anything else (a new key added later) must be looked at and either added
/// here or kept in the database.
const _sessionPrefsAllowList = <String>{};

final _amount = RegExp(r'\b(AED|INR|USD|EUR)\s?\d', caseSensitive: false);
final _uaePhone = RegExp(r'\+?971\s?5\d{8}');
final _cardEnding = RegExp(r'ending\s+\d{4}', caseSensitive: false);

/// Every key and value in plain preferences that looks personal.
Future<List<String>> _personalInPrefs() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final out = <String>[];
  for (final k in prefs.getKeys()) {
    final short = k.startsWith('pulse.') ? k.substring(6) : k;
    if (protectedKvKeys.contains(short)) out.add('key $k');
    final v = '${prefs.get(k)}';
    for (final marker in [_rawSms, _phone, _invitee, _askLine, _memoryText]) {
      if (v.contains(marker)) out.add('$k holds a synthetic marker');
    }
    if (v.contains(_token)) out.add('$k holds the token');
    for (final re in [_amount, _uaePhone, _cardEnding]) {
      if (re.hasMatch(v)) out.add('$k matches ${re.pattern}');
    }
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late PulseDatabase db;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = PulseDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  ProtectedKvStore store() =>
      ProtectedKvStore(plain: SharedPrefsKvStore(), database: () => db);

  group('upgrade from build 4c9b43d', () {
    test('the old build kept these in plain preferences', () async {
      await _useOldBuild();
      final prefs = await SharedPreferences.getInstance();
      for (final k in protectedKvKeys) {
        expect(prefs.getString('pulse.$k'), isNotNull, reason: k);
      }
    });

    test(
      'start-up moves every value into the database and keeps it all',
      () async {
        await _useOldBuild();

        final r = await migrateProtectedKv(plain: SharedPrefsKvStore(), db: db);
        expect(r.moved, protectedKvKeys);
        expect(r.failed, isEmpty);

        for (final k in protectedKvKeys) {
          expect(await db.setting(protectedSettingKey(k)), isNotNull);
        }
        expect(await _personalInPrefs(), isEmpty);
        // Other preferences are left where they were.
        expect(
          await SharedPrefsKvStore().read('capture.user_senders'),
          '["SYNTHBANK"]',
        );

        // The app reads everything back as before.
        final kv = store();
        final queued = await IngestQueue(store: kv, sender: _keep).items();
        expect(queued.single.payload['raw_text'], _rawSms);
        expect((await AskHistory(kv).all()).single.title, _askLine);
        expect((await AiMemory(kv).all()).single.text, _memoryText);
        final invite = (await PendingInvites(kv).all()).single;
        expect(invite.name, _invitee);
        expect(invite.phone, _phone);
        expect(await IngestTokenStore(kv).token(), _token);
      },
    );

    test('a reader that runs before start-up moves the value itself', () async {
      await _useOldBuild();
      final kv = store();
      expect((await AskHistory(kv).all()).single.title, _askLine);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pulse.ai.askHistory'), isNull);
      expect(await db.setting(protectedSettingKey('ai.askHistory')), isNotNull);
    });

    test('running it again changes nothing', () async {
      await _useOldBuild();
      await migrateProtectedKv(plain: SharedPrefsKvStore(), db: db);
      final before = await db.select(db.appSettings).get();
      final r = await migrateProtectedKv(plain: SharedPrefsKvStore(), db: db);
      expect(r.moved, isEmpty);
      expect(await db.select(db.appSettings).get(), before);
    });

    test('a move that fails keeps the plain copy for the next start', () async {
      await _useOldBuild();
      final failing = _FailingWrites();
      addTearDown(failing.close);
      final r = await migrateProtectedKv(
        plain: SharedPrefsKvStore(),
        db: failing,
      );
      expect(r.failed, protectedKvKeys);
      final prefs = await SharedPreferences.getInstance();
      for (final k in protectedKvKeys) {
        expect(prefs.getString('pulse.$k'), isNotNull, reason: k);
      }
      // The next start, with a working database, finishes the move.
      final again = await migrateProtectedKv(
        plain: SharedPrefsKvStore(),
        db: db,
      );
      expect(again.moved, protectedKvKeys);
    });

    test('the plain copy goes only once the new copy reads back', () async {
      final plain = MemoryKvStore()..data['ai.memory'] = '[1]';
      final noReadBack = _NoReadBack();
      addTearDown(noReadBack.close);
      final moved = await moveProtectedValue(
        plain: plain,
        db: noReadBack,
        key: 'ai.memory',
      );
      expect(moved, '[1]');
      expect(plain.data['ai.memory'], '[1]', reason: 'kept: not verified');
    });

    test('two first reads at once both see the moved value', () async {
      await _useOldBuild();
      final kv = store();
      final both = await Future.wait([
        kv.read('ai.askHistory'),
        kv.read('ai.askHistory'),
      ]);
      expect(both[0], isNotNull);
      expect(both[1], both[0]);
    });

    test('a read whose move fails still returns the old value', () async {
      await _useOldBuild();
      final failing = _FailingWrites();
      addTearDown(failing.close);
      final kv = ProtectedKvStore(
        plain: SharedPrefsKvStore(),
        database: () => failing,
      );
      expect(await kv.read('ingest_token'), _token);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pulse.ingest_token'), _token, reason: 'kept');
    });

    test('a newer database copy wins over an old plain one', () async {
      await db.putSetting(protectedSettingKey('ai.memory'), '["new"]');
      final plain = MemoryKvStore()..data['ai.memory'] = '["old"]';
      final kv = ProtectedKvStore(plain: plain, database: () => db);
      expect(await kv.read('ai.memory'), '["new"]');
      expect(plain.data, isEmpty);
    });
  });

  group('what Ask Pulse remembers, from a backup an earlier build made', () {
    test('comes back from its mirror copy, which is then cleared', () async {
      await db.putSetting('kv.ai.memory', '["restored"]');
      final r = await migrateProtectedKv(plain: MemoryKvStore(), db: db);
      expect(r.adoptedFromMirror, {'ai.memory'});
      expect(await store().read('ai.memory'), '["restored"]');
      expect(await db.setting('kv.ai.memory'), isNull);
    });

    test('a mirror copy never overrides the value in use', () async {
      await db.putSetting(protectedSettingKey('ai.memory'), '["current"]');
      await db.putSetting('kv.ai.memory', '["stale"]');
      await migrateProtectedKv(plain: MemoryKvStore(), db: db);
      expect(await store().read('ai.memory'), '["current"]');
      expect(await db.setting('kv.ai.memory'), isNull);
    });

    test('backups no longer make a second copy', () async {
      final kv = MemoryKvStore()..data['ai.memory'] = '["x"]';
      await mirrorKvToDb(kv, db);
      expect(await db.setting('kv.ai.memory'), isNull);
      expect(mirroredKvKeys, isNot(contains('ai.memory')));
    });
  });

  group('the store', () {
    test(
      'protected keys live in the database, others in preferences',
      () async {
        final kv = store();
        await kv.write('ai.askHistory', '[]');
        await kv.write('session.onboarded', '1');
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('pulse.ai.askHistory'), isNull);
        expect(prefs.getString('pulse.session.onboarded'), '1');
        expect(await db.setting('device.ai.askHistory'), '[]');
      },
    );

    test('remove clears the database copy and any old plain one', () async {
      final plain = MemoryKvStore();
      final kv = ProtectedKvStore(plain: plain, database: () => db);
      await kv.write('ai.memory', '[1]');
      plain.data['ai.memory'] = '[0]';
      await kv.remove('ai.memory');
      expect(await kv.read('ai.memory'), isNull);
      expect(plain.data, isEmpty);
      expect(await db.setting(protectedSettingKey('ai.memory')), isNull);
    });

    test('without a ledger of their own, values stay in preferences', () async {
      final plain = MemoryKvStore();
      final kv = ProtectedKvStore(plain: plain, database: () => null);
      await kv.write('ai.memory', '[1]');
      expect(plain.data['ai.memory'], '[1]');
      expect(await kv.read('ai.memory'), '[1]');
    });

    test('a restored database is picked up without rebuilding', () async {
      var current = db;
      final kv = ProtectedKvStore(
        plain: MemoryKvStore(),
        database: () => current,
      );
      await kv.write('ai.memory', '["before"]');
      final restored = PulseDatabase(NativeDatabase.memory());
      addTearDown(restored.close);
      await restored.putSetting(protectedSettingKey('ai.memory'), '["backup"]');
      current = restored;
      expect(await kv.read('ai.memory'), '["backup"]');
    });
  });

  group('the app wiring', () {
    test(
      'a capture and Ask Pulse session leaves nothing personal in preferences',
      () async {
        final c = ProviderContainer(
          overrides: [
            databaseHolderProvider.overrideWith(() => DatabaseHolder(db)),
            ingestSenderProvider.overrideWithValue(_keep),
          ],
        );
        addTearDown(c.dispose);
        final kv = c.read(kvStoreProvider);

        await c.read(ingestQueueProvider).enqueue(_item('sms:2'));
        await c.read(ingestQueueProvider).flush();
        await AskHistory(kv).add(
          AskChatRecord(
            id: 'chat-2',
            at: DateTime.utc(2026, 12, 21),
            lines: const [(true, _askLine), (false, 'AED 12.00')],
          ),
        );
        await AiMemory(kv).add(MemoryKind.note, _memoryText);
        await c
            .read(pendingInvitesProvider)
            .add(name: _invitee, relation: 'partner', phoneInput: _phone);
        await c.read(ingestTokenStoreProvider).token();

        expect(await _personalInPrefs(), isEmpty);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getKeys().difference(_sessionPrefsAllowList),
          isEmpty,
          reason: 'only these may be left in plain preferences',
        );
        final stored = jsonEncode([
          for (final r in await db.select(db.appSettings).get()) r.value,
        ]);
        expect(stored, contains('4321'));
        expect(stored, contains(_invitee));
      },
    );

    test(
      'while the demo household shows, values still go to the own ledger',
      () async {
        final demo = PulseDatabase(NativeDatabase.memory());
        addTearDown(demo.close);
        DemoGate.db = demo;
        addTearDown(() => DemoGate.db = null);
        final c = ProviderContainer(
          overrides: [
            databaseHolderProvider.overrideWith(() => DatabaseHolder(demo, db)),
          ],
        );
        addTearDown(c.dispose);
        await c.read(kvStoreProvider).write('ai.memory', '["mine"]');
        expect(await db.setting(protectedSettingKey('ai.memory')), '["mine"]');
        expect(await demo.setting(protectedSettingKey('ai.memory')), isNull);
      },
    );

    test('a ledger that is only the demo household is never used', () async {
      final demo = PulseDatabase(NativeDatabase.memory());
      addTearDown(demo.close);
      DemoGate.db = demo;
      addTearDown(() => DemoGate.db = null);
      final c = ProviderContainer(
        overrides: [
          databaseHolderProvider.overrideWith(() => DatabaseHolder(demo)),
        ],
      );
      addTearDown(c.dispose);
      await c.read(kvStoreProvider).write('ai.memory', '["x"]');
      expect(await demo.setting(protectedSettingKey('ai.memory')), isNull);
    });
  });
}

/// A database whose settings never read back what was written.
class _NoReadBack extends PulseDatabase {
  _NoReadBack() : super(NativeDatabase.memory());
  @override
  Future<String?> setting(String key) async => null;
}

/// A database that cannot be written just now.
class _FailingWrites extends PulseDatabase {
  _FailingWrites() : super(NativeDatabase.memory());
  @override
  Future<void> putSetting(String key, String value) =>
      Future.error(StateError('synthetic write failure'));
}
