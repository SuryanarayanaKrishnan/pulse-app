// Two phones, two different Pulse accounts, one real backend: the share relay
// end to end. CI job "Two phones (real server)" starts the backend from the
// pulse repository with Postgres, signs two users in and runs this file. It is
// skipped anywhere PULSE_LIVE_API is not set.
//
//   PULSE_LIVE_API=http://127.0.0.1:8000 PULSE_LIVE_TOKEN_A=... \
//   PULSE_LIVE_TOKEN_B=... flutter test test/live
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/household/household_keys.dart';
import 'package:pulse/core/household/household_scope.dart';
import 'package:pulse/core/household/household_store.dart';
import 'package:pulse/core/sync/sync_state.dart';
import 'package:pulse/data/household_service.dart';
import 'package:pulse/share/relay_transport.dart';

import '../flows/split_share_journey.dart';

final _env = Platform.environment;
final _api = _env['PULSE_LIVE_API'];

Dio _phone(String token) => Dio(
  BaseOptions(
    baseUrl: _api!,
    headers: {'Authorization': 'Bearer $token'},
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 20),
  ),
);

/// Everything the server holds for a channel, read back over HTTP.
Future<List<Uint8List>> _serverBytes(
  Dio dio,
  String channel,
  List<int> key,
  String prefix,
) async {
  final t = RelayTransport(dio, channel: channel, key: key);
  return [for (final n in await t.list(prefix)) (await t.read(n))!];
}

class _State implements ClearableStateStore {
  final _m = MemorySyncStateStore();
  @override
  Future<SyncState?> load() => _m.load();
  @override
  Future<void> save(SyncState s) => _m.save(s);
  @override
  Future<void> clear() async => _m.json = null;
}

void main() {
  final skip = _api == null
      ? 'PULSE_LIVE_API not set (runs in CI job "Two phones")'
      : null;
  final dioA = _api == null ? null : _phone(_env['PULSE_LIVE_TOKEN_A']!);
  final dioB = _api == null ? null : _phone(_env['PULSE_LIVE_TOKEN_B']!);

  test(
    'split group: two accounts share, settle and delete through the real relay',
    () async {
      await splitShareJourney(
        phoneA: (ch, key) => RelayTransport(dioA!, channel: ch, key: key),
        phoneB: (ch, key) => RelayTransport(dioB!, channel: ch, key: key),
        inspect: (ch, key) => _serverBytes(dioB!, ch, key, 'split/'),
      );
    },
    skip: skip,
  );

  test('relay refuses a phone without the invite key', () async {
    final key = List<int>.generate(32, (i) => i);
    final ch = List.generate(
      32,
      (i) => 'abcdef0123456789'[(i * 7) % 16],
    ).join();
    final owner = RelayTransport(dioA!, channel: ch, key: key);
    await owner.write(
      'split/0123456789abcdef/0000000001.seg',
      Uint8List.fromList(utf8.encode('ciphertext')),
    );
    final stranger = RelayTransport(
      dioB!,
      channel: ch,
      key: List<int>.filled(32, 9),
    );
    await expectLater(
      stranger.list('split/'),
      throwsA(
        isA<DioException>().having(
          (e) => e.response?.statusCode,
          'status',
          403,
        ),
      ),
    );
    await owner.deleteAll();
    expect(await owner.list('split/'), isEmpty);
  }, skip: skip);

  test(
    'couple mode: shared items reach the partner, private ones never leave',
    () async {
      var t = 1800000000000;
      int clock() => t += 7;
      HouseholdService phone(Dio dio, MemoryHouseholdStore store) =>
          HouseholdService(
            store: store,
            keys: MemoryHouseholdKeyStore(),
            analytics: NoopAnalytics(),
            transportFor: (id, key) =>
                RelayTransport(dio, channel: id, key: key),
            stateStoreFor: (_) => _State(),
            nowMs: clock,
            clock: () => DateTime.utc(2026, 12, 3),
          );
      HRow tx(String id, String merchant, int amount, {bool priv = false}) =>
          HRow(
            table: HTable.transactions,
            id: id,
            isPrivate: priv,
            values: {
              'category_id': 'groceries',
              'amount_minor': amount,
              'currency': 'AED',
              'direction': 'debit',
              'merchant': merchant,
              'posted_at': '2026-12-02T08:00:00.000Z',
              'excluded': false,
            },
          );
      final aStore = MemoryHouseholdStore(
        own: [
          tx('t_milk', 'Carrefour milk', 12000),
          tx('t_gift', 'Surprise ring SECRET', 450000, priv: true),
        ],
      );
      final bStore = MemoryHouseholdStore(
        own: [tx('s_fuel', 'ENOC fuel', 21000)],
      );
      final a = phone(dioA!, aStore), b = phone(dioB!, bStore);

      await a.create(householdName: 'Our home', myName: 'Surya');
      await a.sync();
      await b.join(code: (await a.inviteCode())!, myName: 'Partner');
      for (var i = 0; i < 3; i++) {
        await a.sync();
        await b.sync();
      }

      final jb = (await b.joint())!;
      final merchants = {for (final x in jb.txs) x.merchant};
      expect(merchants, containsAll(['Carrefour milk', 'ENOC fuel']));
      expect(merchants.any((m) => m.contains('SECRET')), isFalse);
      expect({for (final m in jb.members) m.name}, {'Surya', 'Partner'});
      final ja = (await a.joint())!;
      expect({for (final x in ja.txs) x.merchant}, contains('ENOC fuel'));

      final cfg = (await aStore.config())!;
      final key = (await a.keys.load())!;
      final blobs = await _serverBytes(
        dioB,
        cfg.id,
        key,
        'household/${cfg.id}/',
      );
      expect(blobs, isNotEmpty);
      for (final blob in blobs) {
        final s = latin1.decode(blob);
        for (final secret in [
          'Carrefour',
          'ENOC',
          'SECRET',
          'Surya',
          'Partner',
        ]) {
          expect(s.contains(secret), isFalse, reason: 'server saw "$secret"');
        }
      }
    },
    skip: skip,
  );
}
