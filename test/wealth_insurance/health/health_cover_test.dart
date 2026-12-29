import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/data/health_cover.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/insurance_store.dart';

const _full = HealthCover(
  tier: 'Gold',
  network: 'GN+',
  annualLimitMinor: 15000000,
  copayPercent: 20,
  deductibleMinor: 5000,
  roomRent: 'Single private room',
  waitingPeriods: 'Maternity 12 months',
  noClaimBonusPercent: 12.5,
  coverFor: HealthCoverFor.floater,
  layer: HealthLayer.superTopUp,
  basePolicyId: 'base-1',
);

void _expectSame(HealthCover a, HealthCover b) {
  expect(a.tier, b.tier);
  expect(a.network, b.network);
  expect(a.annualLimitMinor, b.annualLimitMinor);
  expect(a.copayPercent, b.copayPercent);
  expect(a.deductibleMinor, b.deductibleMinor);
  expect(a.roomRent, b.roomRent);
  expect(a.waitingPeriods, b.waitingPeriods);
  expect(a.noClaimBonusPercent, b.noClaimBonusPercent);
  expect(a.coverFor, b.coverFor);
  expect(a.layer, b.layer);
  expect(a.basePolicyId, b.basePolicyId);
}

void main() {
  test('every field survives a JSON round trip', () {
    final details = _full.writeTo(const {'motorValue': 1});
    final back = HealthCover.fromDetails(
      (jsonDecode(jsonEncode(details)) as Map).cast<String, Object?>(),
    );
    _expectSame(back, _full);
    expect(details['motorValue'], 1, reason: 'other keys are kept');
    expect((details['health'] as Map)['v'], HealthCover.version);
  });

  test('empty cover writes nothing and removes an old map', () {
    final cleared = const HealthCover().writeTo(_full.writeTo(const {}));
    expect(cleared.containsKey('health'), isFalse);
    expect(HealthCover.fromDetails(const {}).isEmpty, isTrue);
  });

  test('a bad or newer map is read for what it knows', () {
    expect(HealthCover.fromDetails(const {'health': 'oops'}).isEmpty, isTrue);
    final newer = HealthCover.fromDetails(const {
      'health': {
        'v': 9,
        'tier': 'Silver',
        'copayPercent': 10,
        'somethingNew': true,
        'layer': 'unknown',
      },
    });
    expect(newer.tier, 'Silver');
    expect(newer.copayPercent, 10.0);
    expect(newer.layer, HealthLayer.base);
  });

  test('a base policy keeps no base link; a top-up can lose it', () {
    const base = HealthCover(basePolicyId: 'x');
    expect(base.toMap().containsKey('basePolicyId'), isFalse);
    final unlinked = _full.unlinked();
    expect(unlinked.basePolicyId, isNull);
    expect(unlinked.layer, HealthLayer.superTopUp);
    expect(unlinked.annualLimitMinor, _full.annualLimitMinor);
  });

  test(
    'cover details round-trip through the encrypted database store',
    () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = PulseDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = LocalInsuranceStore(db);
      final saved = await store.savePolicy(
        InsurancePolicy(
          id: '',
          kind: PolicyKind.health,
          insurer: 'Sample Health',
          renewsOn: const CalDate(2027, 3, 1),
          details: _full.writeTo(const {}),
        ),
      );
      final read = (await store.policies()).single;
      expect(read.id, saved.id);
      _expectSame(HealthCover.of(read), _full);
    },
  );

  test('topUpsOf finds only health policies linked to the base', () {
    final base = InsurancePolicy(
      id: 'b',
      kind: PolicyKind.health,
      insurer: 'Base',
    );
    final top = InsurancePolicy(
      id: 't',
      kind: PolicyKind.health,
      insurer: 'Top',
      details: const HealthCover(
        layer: HealthLayer.topUp,
        basePolicyId: 'b',
      ).writeTo(const {}),
    );
    final other = InsurancePolicy(
      id: 'o',
      kind: PolicyKind.health,
      insurer: 'Other',
    );
    expect(topUpsOf('b', [base, top, other]).map((p) => p.id), ['t']);
    expect(topUpsOf('o', [base, top, other]), isEmpty);
    expect(percentText(20), '20%');
    expect(percentText(12.5), '12.5%');
  });
}
