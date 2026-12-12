import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/models.dart';

final _now = DateTime.utc(2026, 3, 12, 8); // 12 March, Dubai

Future<LocalPulseRepository> _repo() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = PulseDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final catalog = CatalogService(
    db: db,
    bundled: () async =>
        File('test/fixtures/catalog/cards_small.json').readAsStringSync(),
  );
  await catalog.loadBundled();
  final pipeline = IngestPipeline(db, clock: () => _now);
  addTearDown(pipeline.dispose);
  return LocalPulseRepository(
    db: db,
    catalog: catalog,
    pipeline: pipeline,
    clock: () => _now,
  );
}

void main() {
  group('ManualSalary', () {
    test('a monthly salary with no employer is stored exactly as before', () {
      const s = ManualSalary(amountMinor: 1500000, day: 25);
      expect(s.toJson(), {'amountMinor': 1500000, 'day': 25});
      expect(s.frequency, PayFrequency.monthly);
      expect(s.monthlyMinor, 1500000);
    });

    test('frequency and employer round-trip', () {
      const s = ManualSalary(
        amountMinor: 100000,
        day: 4,
        frequency: PayFrequency.weekly,
        employer: 'Example Co',
      );
      final back = ManualSalary.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map,
      )!;
      expect(back.frequency, PayFrequency.weekly);
      expect(back.employer, 'Example Co');
      expect(back.amountMinor, 100000);
      expect(back.day, 4);
    });

    test('the older setting reads as monthly; bad values read as none', () {
      final old = ManualSalary.fromJson({'amountMinor': 900000, 'day': 28})!;
      expect(old.frequency, PayFrequency.monthly);
      expect(old.employer, isNull);
      expect(ManualSalary.fromJson({'amountMinor': 0, 'day': 28}), isNull);
      expect(ManualSalary.fromJson({'amountMinor': 100, 'day': 32}), isNull);
      expect(
        ManualSalary.fromJson({
          'amountMinor': 100,
          'day': 3,
          'frequency': 'hourly',
        })!.frequency,
        PayFrequency.monthly,
      );
    });

    test('the monthly figure follows the frequency', () {
      ManualSalary at(PayFrequency f) =>
          ManualSalary(amountMinor: 120000, day: 1, frequency: f);
      expect(at(PayFrequency.weekly).monthlyMinor, 520000);
      expect(at(PayFrequency.fortnightly).monthlyMinor, 260000);
      expect(at(PayFrequency.monthly).monthlyMinor, 120000);
      expect(at(PayFrequency.quarterly).monthlyMinor, 40000);
    });
  });

  group('salary.manual on the device', () {
    test('frequency and employer are kept', () async {
      final r = await _repo();
      await r.setManualSalary(
        const ManualSalary(
          amountMinor: 400000,
          day: 25,
          frequency: PayFrequency.fortnightly,
          employer: 'Example Co',
        ),
      );
      final s = (await r.manualSalary())!;
      expect(s.frequency, PayFrequency.fortnightly);
      expect(s.employer, 'Example Co');
    });

    test('a salary saved by an older version still reads', () async {
      final r = await _repo();
      await r.db.putSetting(
        'salary.manual',
        jsonEncode({'amountMinor': 1500000, 'day': 25}),
      );
      final s = (await r.manualSalary())!;
      expect(s.amountMinor, 1500000);
      expect(s.day, 25);
      expect(s.frequency, PayFrequency.monthly);
    });

    test(
      'weekly pay is projected as its monthly figure, named after the employer',
      () async {
        final r = await _repo();
        await r.setManualSalary(
          const ManualSalary(
            amountMinor: 120000,
            day: 5,
            frequency: PayFrequency.weekly,
            employer: 'Example Co',
          ),
        );
        final plan = (await r.transactions()).single;
        expect(plan.isIncome, isTrue);
        expect(plan.amount, 5200);
        expect(plan.merchant, 'Example Co');
      },
    );

    test('a detected salary credit keeps frequency and employer', () async {
      final r = await _repo();
      await r.setManualSalary(
        const ManualSalary(
          amountMinor: 600000,
          day: 5,
          frequency: PayFrequency.fortnightly,
          employer: 'Example Co',
        ),
      );
      await r.addManualTransaction(
        merchant: 'Example Co',
        amount: 6500,
        category: SpendCategory.salary,
      );
      await r.transactions();
      final s = (await r.manualSalary())!;
      expect(s.amountMinor, 650000);
      expect(s.frequency, PayFrequency.fortnightly);
      expect(s.employer, 'Example Co');
    });

    test('the budget month still starts on the payday typed', () async {
      final r = await _repo();
      await r.setManualSalary(
        const ManualSalary(
          amountMinor: 120000,
          day: 25,
          frequency: PayFrequency.weekly,
        ),
      );
      expect((await r.payCycle()).payday, 25);
    });
  });
}
