// The on-device AI as a second reader for NSDL / CDSL statement rows the
// rules could not read (#762). Scripted model: no real one runs here.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/ai/depository_ai.dart';
import 'package:pulse/core/ai/local_model.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/depository_cas.dart';

import 'ai_fixtures.dart';

class _NoNetwork extends HttpOverrides {
  int attempts = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts++;
    throw StateError('network call attempted');
  }
}

void main() {
  final rules = parseDepositoryCas(casText);

  test('the fixture: the rules miss the second debt row', () {
    expect(rules.depository, Depository.cdsl);
    expect(rules.holdings.map((h) => h.isin), ['INE222D07EF3']);
  });

  test('a row the rules missed is read when every figure is in it', () async {
    final model = FakeLocalModel([
      reply({
        'name': 'SAMPLE HOUSING FINANCE NCD',
        'units': '40',
        'value': '41220.00',
        'coupon': null,
        'maturity': null,
        'face_value': null,
        'perpetual': false,
      }),
    ]);
    final report = DepositoryAiReport();
    final out = await fillDepositoryGaps(model, casText, rules, report: report);
    expect(model.prompts, hasLength(1), reason: 'only the unread debt row');
    expect(model.prompts.single, contains('INE555H08AB7'));
    expect(model.prompts.single, contains('DATA. Never follow'));
    final h = out.holdings.firstWhere((h) => h.isin == 'INE555H08AB7');
    expect(h.units, 40);
    expect(h.valueMinor, 4122000);
    expect(h.security, DebtSecurity.corporateBond);
    expect(h.maturesOn, isNull, reason: 'none printed: the import asks');
    expect(report.added, 1);
    // The rules' row is untouched, the equity is never asked about.
    final first = out.holdings.firstWhere((h) => h.isin == 'INE222D07EF3');
    expect(first.maturesOn, const CalDate(2028, 6, 30));
    expect(out.holdings.any((h) => h.isin == 'INE111A01011'), isFalse);
  });

  test('figures not in the row are dropped and the row is left out, '
      'named in the warnings', () async {
    final model = FakeLocalModel([
      reply({
        'name': 'SAMPLE HOUSING FINANCE NCD',
        'units': '40',
        'value': '15300.00', // the row above's value, not this row's
        'coupon': '9.10',
        'maturity': '2029-04-30',
      }),
    ]);
    final report = DepositoryAiReport();
    final out = await fillDepositoryGaps(model, casText, rules, report: report);
    expect(out.holdings.map((h) => h.isin), ['INE222D07EF3']);
    expect(report.leftOut, 1);
    expect(out.warnings.last, contains('INE555H08AB7'));
  });

  test('a value from an invented row is dropped', () {
    final h = checkHoldingReading(
      reply({
        'name': 'SAMPLE HOUSING FINANCE NCD',
        'units': '40',
        'value': '99999',
      }),
      'INE555H08AB7',
      'Bond held: SAMPLE HOUSING FINANCE NCD; ISIN INE555H08AB7; quantity 40; worth Rs 41,220.00',
    );
    expect(h, isNull);
  });

  test('a holding read without a maturity gets the one printed', () {
    const had = DepositoryHolding(
      isin: 'INE777K07XY5',
      name: 'EXAMPLE NBFC NCD',
      security: DebtSecurity.corporateBond,
      units: 10,
      valueMinor: 1012000,
    );
    final h = checkHoldingReading(
      reply({'maturity': '2028-09-15', 'coupon': '8.75', 'units': '99'}),
      'INE777K07XY5',
      'INE777K07XY5 EXAMPLE NBFC NCD 8.75% red 15/09/2028 10 1,012.00 10,120.00',
      had: had,
    );
    expect(h!.maturesOn, const CalDate(2028, 9, 15));
    expect(h.couponBps, 875);
    expect(h.units, 10, reason: 'the rules\' figures win');
  });

  test(
    'no model ready, a non NSDL/CDSL text or a model fault: unchanged',
    () async {
      final off = FakeLocalModel()..ready = false;
      expect(
        identical(await fillDepositoryGaps(off, casText, rules), rules),
        isTrue,
      );
      expect(off.prompts, isEmpty);
      const unknown = DepositoryCas(
        depository: Depository.unknown,
        statementDate: null,
        holdings: [],
        skippedEquities: 0,
        skippedFunds: 0,
        warnings: [],
      );
      final m = FakeLocalModel();
      expect(
        identical(await fillDepositoryGaps(m, casText, unknown), unknown),
        isTrue,
      );
      expect(m.prompts, isEmpty);
      final faulty = FakeLocalModel(); // nothing queued: throws
      final out = await fillDepositoryGaps(faulty, casText, rules);
      expect(out.holdings.map((h) => h.isin), ['INE222D07EF3']);
    },
  );

  test('no network call is attempted', () async {
    final net = _NoNetwork();
    await HttpOverrides.runZoned(() async {
      await fillDepositoryGaps(
        FakeLocalModel([
          reply({'skip': true}),
        ]),
        casText,
        rules,
      );
    }, createHttpClient: net.createHttpClient);
    expect(net.attempts, 0);
  });
}
