import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/backup/db_snapshot.dart';
import 'package:pulse/backup/kv_mirror.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart' show kvStoreProvider;
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/utils/money.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart' show priceBookProvider;

import '../../flows/flow_harness.dart';

ProviderContainer _container(KvStore kv) {
  final c = ProviderContainer(
    overrides: [kvStoreProvider.overrideWithValue(kv)],
  );
  addTearDown(c.dispose);
  return c;
}

/// Lets the controller's async read of the store finish.
Future<HomeCurrency> _settled(ProviderContainer c) async {
  c.read(homeCurrencyProvider);
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
  return c.read(homeCurrencyProvider);
}

void main() {
  group('HomeCurrency', () {
    test('codes and symbols', () {
      expect(HomeCurrency.aed.code, 'AED');
      expect(HomeCurrency.inr.code, 'INR');
      expect(HomeCurrency.aed.symbol, 'AED');
      expect(HomeCurrency.inr.symbol, '₹');
    });

    test('fromCode falls back to AED', () {
      expect(HomeCurrency.fromCode('INR'), HomeCurrency.inr);
      expect(HomeCurrency.fromCode(' inr '), HomeCurrency.inr);
      expect(HomeCurrency.fromCode('AED'), HomeCurrency.aed);
      expect(HomeCurrency.fromCode(null), HomeCurrency.aed);
      expect(HomeCurrency.fromCode(''), HomeCurrency.aed);
      expect(HomeCurrency.fromCode('USD'), HomeCurrency.aed);
    });
  });

  group('setting', () {
    test('defaults to AED for a phone that never picked', () async {
      final kv = MemoryKvStore();
      expect(_container(kv).read(homeCurrencyProvider), HomeCurrency.aed);
      expect(await _settled(_container(kv)), HomeCurrency.aed);
      expect(kv.data, isEmpty, reason: 'reading writes nothing');
    });

    test('an existing user with other settings still gets AED', () async {
      final kv = MemoryKvStore()
        ..data['home.dashboards'] = '{}'
        ..data['caps.prefs'] = '{"muted":[]}';
      expect(await _settled(_container(kv)), HomeCurrency.aed);
    });

    test('picking INR is saved and survives an app restart', () async {
      final kv = MemoryKvStore();
      final first = _container(kv);
      await first.read(homeCurrencyProvider.notifier).set(HomeCurrency.inr);
      expect(first.read(homeCurrencyProvider), HomeCurrency.inr);
      expect(kv.data[HomeCurrencyController.storageKey], 'INR');

      expect(await _settled(_container(kv)), HomeCurrency.inr);
    });

    test('switching back to AED is saved too', () async {
      final kv = MemoryKvStore()..data['home.currency'] = 'INR';
      final c = _container(kv);
      expect(await _settled(c), HomeCurrency.inr);
      await c.read(homeCurrencyProvider.notifier).set(HomeCurrency.aed);
      expect(kv.data['home.currency'], 'AED');
      expect(await _settled(_container(kv)), HomeCurrency.aed);
    });

    test('a pick made before the stored value loads is not overwritten', () {
      final kv = MemoryKvStore()..data['home.currency'] = 'AED';
      final c = _container(kv);
      c.read(homeCurrencyProvider);
      c.read(homeCurrencyProvider.notifier).set(HomeCurrency.inr);
      return Future<void>.delayed(Duration.zero).then((_) {
        expect(c.read(homeCurrencyProvider), HomeCurrency.inr);
      });
    });

    test('a store that throws leaves AED', () async {
      expect(await _settled(_container(_BrokenKv())), HomeCurrency.aed);
    });
  });

  group('backup', () {
    test('the key is in the backup list', () {
      expect(mirroredKvKeys, contains(HomeCurrencyController.storageKey));
    });

    test('travels to a new phone through a backup', () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final old = PulseDatabase(NativeDatabase.memory());
      addTearDown(old.close);
      final oldKv = MemoryKvStore();
      await _container(oldKv)
          .read(homeCurrencyProvider.notifier)
          .set(HomeCurrency.inr);
      await mirrorKvToDb(oldKv, old);

      final fresh = PulseDatabase(NativeDatabase.memory());
      addTearDown(fresh.close);
      await importTables(fresh, await dumpTables(old));
      final newKv = MemoryKvStore();
      await restoreKvFromDb(newKv, fresh);

      expect(await _settled(_container(newKv)), HomeCurrency.inr);
    });
  });

  group('HomeMoney', () {
    final book = PriceBook([
      PriceQuote(
        symbol: 'FX_INR_AED',
        price: 0.04,
        fetchedAt: DateTime.utc(2026, 12, 22),
      ),
    ]);

    test('AED formats exactly like Money.aed', () {
      final m = HomeMoney(HomeCurrency.aed, book);
      for (final v in [0, 1.5, -45, 1234.5, 1e6]) {
        expect(m.fmt(v), Money.aed(v));
        expect(m.fmt(v, compact: true), Money.aedCompact(v));
      }
      expect(m.fmtMinor(123450), 'AED 1,234.50');
      expect(m.isAed, isTrue);
    });

    test('INR formats with the rupee sign', () {
      final m = HomeMoney(HomeCurrency.inr, book);
      expect(m.fmt(123456.78), '₹1,23,456.78');
      expect(m.fmtMinor(45000000, compact: true), '₹4.5 L');
    });

    test('converts other currencies to the home currency', () {
      final inr = HomeMoney(HomeCurrency.inr, book);
      expect(inr.minorFrom(10000, 'AED'), 250000);
      expect(inr.minorFrom(500, 'INR'), 500);
      expect(inr.minorFrom(100, 'JPY'), isNull);
      expect(inr.fmtFrom(10000, 'AED'), '₹2,500.00');
      expect(inr.fmtFrom(100, 'JPY'), isNull);

      final aed = HomeMoney(HomeCurrency.aed, book);
      expect(aed.minorFrom(250000, 'INR'), 10000);
      expect(aed.minorFrom(777, 'AED'), 777);
      expect(aed.fmtFrom(250000, 'INR'), 'AED 100.00');
    });
  });

  group('in the real provider graph', () {
    test('homeMoneyProvider follows the setting and the price book', () async {
      final kv = MemoryKvStore();
      final f = await Flow.open(
        now: dubai(2026, 12, 22),
        overrides: [kvStoreProvider.overrideWithValue(kv)],
      );
      final book = await f.c.read(priceBookProvider.future);
      final before = f.c.read(homeMoneyProvider);
      expect(before.currency, HomeCurrency.aed);
      expect(before.fmtMinor(123450), Money.aed(1234.50));

      await f.c.read(homeCurrencyProvider.notifier).set(HomeCurrency.inr);
      final after = f.c.read(homeMoneyProvider);
      expect(after.currency, HomeCurrency.inr);
      final rate = book.fxTo('AED', 'INR')!;
      expect(after.minorFrom(10000, 'AED'), (10000 * rate).round());
      expect(after.fmtMinor(12345678), '₹1,23,456.78');
      expect(kv.data['home.currency'], 'INR');
    });
  });
}

class _BrokenKv implements KvStore {
  @override
  Future<String?> read(String key) => Future.error(StateError('no storage'));
  @override
  Future<void> write(String key, String value) =>
      Future.error(StateError('no storage'));
  @override
  Future<void> remove(String key) => Future.error(StateError('no storage'));
}
