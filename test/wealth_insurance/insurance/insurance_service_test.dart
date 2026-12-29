import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/core/vault/release.dart';
import 'package:pulse/core/vault/vault_models.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/insurance_service.dart';
import 'package:pulse/data/local/attachments.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/local/vault_store.dart';
import 'package:pulse/data/vault_service.dart';

/// Records what was imported and deleted, like the real private storage.
class RecordingStorage implements AttachmentStorage {
  final imported = <String>[];
  final deleted = <String>[];
  @override
  Future<String> import(String sourcePath) async {
    imported.add(sourcePath);
    return 'private/${sourcePath.split('/').last}';
  }

  @override
  Future<void> delete(Iterable<String> paths) async => deleted.addAll(paths);

  @override
  Future<Uint8List?> read(String path) async => null;
}

// 12:00 in Dubai on 22 Dec 2026.
final _now = DateTime.utc(2026, 12, 22, 8);
const _today = CalDate(2026, 12, 22);

InsurancePolicy _policy({
  String id = '',
  PolicyKind kind = PolicyKind.health,
  String insurer = 'Sample Health',
  CalDate? renewsOn,
  CalDate? maturesOn,
  CalDate? startOn,
  int? premiumMinor,
  PremiumFrequency frequency = PremiumFrequency.yearly,
  String currency = 'AED',
  bool employer = false,
  List<String> files = const [],
  String number = '',
}) => InsurancePolicy(
  id: id,
  kind: kind,
  insurer: insurer,
  renewsOn: renewsOn,
  maturesOn: maturesOn,
  startOn: startOn,
  premiumMinor: premiumMinor,
  premiumFrequency: frequency,
  currency: currency,
  employerProvided: employer,
  filePaths: files,
  policyNumber: number,
);

void main() {
  late MemoryInsuranceStore store;
  late RecordingReminders reminders;
  late RecordingStorage storage;
  late InsuranceService svc;

  setUp(() {
    store = MemoryInsuranceStore();
    reminders = RecordingReminders();
    storage = RecordingStorage();
    svc = InsuranceService(
      store: store,
      reminders: reminders,
      storage: storage,
      clock: () => _now,
    );
  });

  group('reminders', () {
    test('schedules 30, 7 and 1 days before the renewal', () async {
      final p = await svc.savePolicy(
        _policy(renewsOn: const CalDate(2027, 3, 1)),
      );
      final ids = InsuranceService.reminderIds(p.id);
      expect(ids.toSet(), hasLength(3));
      expect(reminders.scheduled.keys.toSet(), ids.toSet());
      expect(reminders.scheduled[ids[0]]!.$3, DateTime(2027, 1, 30, 9));
      expect(reminders.scheduled[ids[1]]!.$3, DateTime(2027, 2, 22, 9));
      expect(reminders.scheduled[ids[2]]!.$3, DateTime(2027, 2, 28, 9));
      expect(reminders.scheduled[ids[2]]!.$2, contains('renews tomorrow'));
    });

    test('ids are derived from the policy id and differ by policy', () {
      expect(
        InsuranceService.reminderIds('a'),
        InsuranceService.reminderIds('a'),
      );
      expect(
        InsuranceService.reminderIds('a')
            .toSet()
            .intersection(InsuranceService.reminderIds('b').toSet()),
        isEmpty,
      );
    });

    test('a savings plan is reminded before it matures', () async {
      final p = await svc.savePolicy(
        _policy(
          kind: PolicyKind.lifeSavings,
          maturesOn: const CalDate(2027, 6, 10),
        ),
      );
      final ids = InsuranceService.reminderIds(p.id);
      expect(reminders.scheduled[ids[0]]!.$3, DateTime(2027, 5, 11, 9));
      expect(reminders.scheduled[ids[0]]!.$2, contains('matures'));
    });

    test('only reminders still ahead are scheduled', () async {
      // 5 days away: the 30 and 7 day reminders have passed.
      final p = await svc.savePolicy(
        _policy(renewsOn: const CalDate(2026, 12, 27)),
      );
      final ids = InsuranceService.reminderIds(p.id);
      expect(reminders.scheduled.keys, [ids[2]]);
    });

    test('an edit reschedules to the new date', () async {
      final p = await svc.savePolicy(
        _policy(renewsOn: const CalDate(2027, 3, 1)),
      );
      final ids = InsuranceService.reminderIds(p.id);
      await svc.savePolicy(p.copyWith(renewsOn: const CalDate(2027, 4, 1)));
      expect(reminders.scheduled.keys.toSet(), ids.toSet());
      expect(reminders.scheduled[ids[0]]!.$3, DateTime(2027, 3, 2, 9));
      expect(reminders.scheduled[ids[2]]!.$3, DateTime(2027, 3, 31, 9));
    });

    test('delete cancels the reminders and removes the files', () async {
      final p = await svc.savePolicy(
        _policy(renewsOn: const CalDate(2027, 3, 1)),
        newFileSources: ['/tmp/pick/card.jpg'],
      );
      expect(p.filePaths, ['private/card.jpg']);
      await svc.deletePolicy(p.id);
      expect(reminders.scheduled, isEmpty);
      expect(storage.deleted, ['private/card.jpg']);
      expect(await store.policies(), isEmpty);
    });

    test('removed files are deleted on save', () async {
      final p = await svc.savePolicy(
        _policy(renewsOn: const CalDate(2027, 3, 1)),
        newFileSources: ['/tmp/a.jpg', '/tmp/b.jpg'],
      );
      final saved = await svc.savePolicy(
        p.copyWith(filePaths: ['private/b.jpg']),
        removedFiles: ['private/a.jpg'],
      );
      expect(saved.filePaths, ['private/b.jpg']);
      expect(storage.deleted, ['private/a.jpg']);
    });

    test('rescheduleAll registers every policy again', () async {
      await svc.savePolicy(_policy(renewsOn: const CalDate(2027, 3, 1)));
      await svc.savePolicy(_policy(renewsOn: const CalDate(2027, 5, 1)));
      reminders.scheduled.clear();
      await svc.rescheduleAll();
      expect(reminders.scheduled, hasLength(6));
    });

    test('the policy number never goes into a reminder', () async {
      await svc.savePolicy(
        _policy(renewsOn: const CalDate(2027, 3, 1), number: 'TEST-998877'),
      );
      for (final (title, body, _) in reminders.scheduled.values) {
        expect(title, isNot(contains('998877')));
        expect(body, isNot(contains('998877')));
      }
    });
  });

  group('premium dates', () {
    test('monthly', () {
      final p = _policy(
        startOn: const CalDate(2026, 1, 15),
        premiumMinor: 50000,
        frequency: PremiumFrequency.monthly,
      );
      expect(nextPremiumDate(p, _today), const CalDate(2027, 1, 15));
      expect(
        nextPremiumDate(p, const CalDate(2026, 6, 15)),
        const CalDate(2026, 6, 15),
      );
    });

    test('monthly from the 31st lands on the last day of short months', () {
      final p = _policy(
        startOn: const CalDate(2026, 1, 31),
        premiumMinor: 50000,
        frequency: PremiumFrequency.monthly,
      );
      expect(
        nextPremiumDate(p, const CalDate(2026, 2, 10)),
        const CalDate(2026, 2, 28),
      );
      expect(
        nextPremiumDate(p, const CalDate(2026, 3, 1)),
        const CalDate(2026, 3, 31),
      );
    });

    test('quarterly', () {
      final p = _policy(
        startOn: const CalDate(2026, 3, 10),
        premiumMinor: 50000,
        frequency: PremiumFrequency.quarterly,
      );
      expect(nextPremiumDate(p, _today), const CalDate(2027, 3, 10));
      expect(
        nextPremiumDate(p, const CalDate(2026, 6, 11)),
        const CalDate(2026, 9, 10),
      );
    });

    test('yearly', () {
      final p = _policy(
        startOn: const CalDate(2025, 12, 25),
        premiumMinor: 50000,
      );
      expect(nextPremiumDate(p, _today), const CalDate(2026, 12, 25));
    });

    test('a future start is the first premium', () {
      final p = _policy(
        startOn: const CalDate(2027, 2, 1),
        premiumMinor: 50000,
        frequency: PremiumFrequency.monthly,
      );
      expect(nextPremiumDate(p, _today), const CalDate(2027, 2, 1));
    });

    test('none for employer cover, one payment, no start or matured', () {
      final base = _policy(
        startOn: const CalDate(2026, 1, 1),
        premiumMinor: 50000,
        frequency: PremiumFrequency.monthly,
      );
      expect(
        nextPremiumDate(base.copyWith(employerProvided: true), _today),
        isNull,
      );
      expect(
        nextPremiumDate(
          base.copyWith(premiumFrequency: PremiumFrequency.single),
          _today,
        ),
        isNull,
      );
      expect(nextPremiumDate(_policy(premiumMinor: 50000), _today), isNull);
      expect(
        nextPremiumDate(
          base.copyWith(maturesOn: const CalDate(2026, 12, 31)),
          _today,
        ),
        isNull,
      );
    });
  });

  group('upcoming', () {
    test('lists renewals and premiums soonest first', () async {
      await svc.savePolicy(
        _policy(insurer: 'Sample Motor', renewsOn: const CalDate(2027, 1, 10)),
      );
      await svc.savePolicy(
        _policy(
          insurer: 'Sample Life',
          kind: PolicyKind.lifeTerm,
          renewsOn: const CalDate(2027, 9, 1),
          startOn: const CalDate(2026, 9, 1),
          premiumMinor: 30000,
          frequency: PremiumFrequency.monthly,
        ),
      );
      final list = await svc.upcoming(withinDays: 31);
      expect(list.map((u) => u.kind), [
        PolicyUpcomingKind.premium,
        PolicyUpcomingKind.renewal,
      ]);
      expect(list[0].date, const CalDate(2027, 1, 1));
      expect(list[0].amountMinor, 30000);
      expect(list[0].title, 'Sample Life life (term)');
      expect(list[1].date, const CalDate(2027, 1, 10));
      expect(list[1].title, 'Sample Motor health');
    });

    test('far renewals are left out until they are close', () async {
      await svc.savePolicy(_policy(renewsOn: const CalDate(2027, 6, 1)));
      expect(await svc.upcoming(withinDays: 31), isEmpty);
      expect(await svc.upcoming(withinDays: 365), hasLength(1));
    });
  });

  group('summary', () {
    test(
      'adds yearly premiums in AED and converts INR with the price book',
      () {
        final list = [
          _policy(premiumMinor: 100000, renewsOn: const CalDate(2027, 2, 1)),
          _policy(
            premiumMinor: 1000000,
            currency: 'INR',
            renewsOn: const CalDate(2027, 1, 5),
          ),
          _policy(
            premiumMinor: 50000,
            frequency: PremiumFrequency.monthly,
            employer: true,
            renewsOn: const CalDate(2027, 4, 1),
          ),
        ];
        final book = PriceBook([
          PriceQuote(symbol: 'FX_INR_AED', price: 0.044, fetchedAt: _now),
        ]);
        final s = svc.summarise(list, book);
        expect(s.count, 3);
        expect(s.nextDate, const CalDate(2027, 1, 5));
        expect(s.yearlyPremiumAedMinor, 100000 + 44000);
        expect(s.mixedCurrencies, isTrue);
        expect(s.unconverted, 0);
        final noRate = svc.summarise(list, null);
        expect(noRate.yearlyPremiumAedMinor, 100000);
        expect(noRate.unconverted, 1);
      },
    );
  });

  group('vault', () {
    test('adds a policy once, without its number', () async {
      final vaultStore = MemoryVaultStore();
      final vault = VaultService(
        store: vaultStore,
        storage: MemoryAttachmentStorage(),
        relay: const UnavailableInactivityRelay(),
        sources: () async => const VaultSourceData(),
      );
      final p = await svc.savePolicy(
        _policy(renewsOn: const CalDate(2027, 3, 1), number: 'TEST-123456'),
      );
      final (entry, created) = await addPolicyToVault(vault, p, now: _now);
      expect(created, isTrue);
      expect(entry.type, VaultType.insurance);
      expect(entry.sourceRef, 'policy:${p.id}');
      expect(entry.whereToFind, isNot(contains('123456')));
      final (again, createdAgain) = await addPolicyToVault(vault, p, now: _now);
      expect(createdAgain, isFalse);
      expect(again.id, entry.id);
      expect(await vault.entries(), hasLength(1));
    });
  });
}
