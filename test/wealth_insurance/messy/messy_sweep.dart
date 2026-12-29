/// The messy-data sweep through the real app: every new Wealth and
/// insurance page, list, detail page and sheet, over [seedMessy] data, in
/// one phone setting.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/widgets/pulse_sheet.dart';
import 'package:pulse/data/local/cas_import_service.dart';
import 'package:pulse/data/local/statement_service.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/insurance/claim_sheet.dart';
import 'package:pulse/features/insurance/claims_screen.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/insurance/policy_detail_screen.dart';
import 'package:pulse/features/insurance/policy_sheet.dart';
import 'package:pulse/features/wealth/bond_providers.dart';
import 'package:pulse/features/wealth/bond_screens.dart';
import 'package:pulse/features/wealth/cas_import_screen.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/deposit_screens.dart';
import 'package:pulse/features/wealth/gratuity_screens.dart';
import 'package:pulse/features/wealth/retirement_screens.dart';
import 'package:pulse/features/wealth/vehicle_providers.dart';
import 'package:pulse/features/wealth/vehicle_screens.dart';

import '../../qa/harness.dart';
import '../gmail_plans/plan_support.dart';
import '../journeys/journey_kit.dart';
import 'messy_kit.dart';
import 'messy_seed.dart';

/// Stands in for the PDF reader: the "PDF" is the statement's text.
class TextPdf implements PdfTextExtractor {
  TextPdf(this.text);
  final String text;
  @override
  Future<PdfReadResult> extract(
    Uint8List bytes,
    List<String> passwords,
  ) async => PdfReadResult(PdfReadStatus.read, text);
}

/// A synthetic CDSL statement with huge holdings, long security names and
/// forty bond rows, for the import review.
String messyDematText() {
  final b = StringBuffer()
    ..writeln(
      'SYNTHETIC TEST DATA: every name, number and value below is made up.',
    )
    ..writeln('CDSL')
    ..writeln('Central Depository Services (India) Limited')
    ..writeln('Consolidated Account Statement')
    ..writeln('Statement for the period from 01-11-2026 to 30-11-2026')
    ..writeln('EXAMPLE INVESTOR')
    ..writeln('PAN : XXXXX0000X')
    ..writeln('YOUR CONSOLIDATED PORTFOLIO VALUE ` 99,99,99,999.00')
    ..writeln('DP Name : EXAMPLE BROKING LIMITED')
    ..writeln('DP Id : 12000000 Client Id : 00000001')
    ..writeln('BO ID : 1200000000000001')
    ..writeln('HOLDING STATEMENT AS ON 30-11-2026')
    ..writeln(
      'ISIN Security Current Bal Frozen Bal Pledge Bal Pledge Setup Bal Free Bal Lock-in Bal Earmarked Bal Market Price / Face Value Value (`)',
    );
  for (var i = 0; i < 40; i++) {
    final isin = 'INE${(100 + i).toString().padLeft(3, '0')}D07EF${i % 10}';
    b
      ..writeln(
        '$isin EXAMPLE VERY LONG FINANCE AND INFRASTRUCTURE DEVELOPMENT CORPORATION LIMITED SEC RED NCD 10.50% 30JUN2028 FV RS',
      )
      ..writeln(
        '1000 99,999.000 0.000 0.000 0.000 99,999.000 0.000 0.000 1,020.00 10,19,98,980.00',
      );
  }
  b.writeln('Portfolio Value ` 99,99,99,999.00');
  return b.toString();
}

BuildContext _ctx(WidgetTester t) => t.element(find.byType(Scaffold).last);

Future<void> _closeSheet(Journey j) async {
  final s = find.byType(BottomSheet);
  if (s.evaluate().isEmpty) return;
  Navigator.of(j.tester.element(s.last)).pop();
  await j.settle(3);
}

Future<void> _pop(Journey j) async {
  Navigator.of(_ctx(j.tester)).pop();
  await j.settle(3);
}

/// Opens every "More details" and the like in the open sheet.
Future<void> _openMore(Journey j) async {
  for (final f in [
    find.text('More details'),
    find.byKey(const Key('bond-more')),
    find.byKey(const Key('policy-more')),
    find.byKey(const Key('claim-more')),
  ]) {
    final inSheet = find.descendant(
      of: find.byType(BottomSheet).last,
      matching: f,
    );
    if (inSheet.evaluate().isEmpty) continue;
    await j.tester.ensureVisible(inSheet.first);
    await j.tester.tap(inSheet.first, warnIfMissed: false);
    await j.settle(2);
  }
}

Future<void> _page(Sweep s, String where, Widget page) async {
  final j = s.j;
  Navigator.of(_ctx(j.tester))
      .push(MaterialPageRoute<void>(builder: (_) => page));
  await j.settle(4);
  if (find.byType(page.runtimeType).evaluate().isEmpty) {
    s.failures.add('${s.config} $where: the page did not open');
    return;
  }
  await s.sweep(where);
  await _pop(j);
}

Future<void> _sheet(
  Sweep s,
  String where,
  Future<void> Function(BuildContext) open,
) async {
  final j = s.j;
  // Not awaited: the sheet stays open while it is checked.
  // ignore: unawaited_futures
  open(_ctx(j.tester));
  await j.settle(4);
  if (find.byType(BottomSheet).evaluate().isEmpty) {
    s.failures.add('${s.config} $where: the sheet did not open');
    return;
  }
  await s.sweep(where);
  await _openMore(j);
  await s.sweep('$where, more details');
  await _closeSheet(j);
}

/// The overrides a sweep runs with: Plus (mail suggestions show) and a CAS
/// reader that reads [messyDematText].
List<Override> messyOverrides() => [
  plusPlan(),
  casImportServiceProvider.overrideWith(
    (ref) => CasImportService(
      extractor: TextPdf(messyDematText()),
      amfi: ref.watch(amfiServiceProvider),
      wealth: ref.watch(wealthServiceProvider),
    ),
  ),
  casPdfPickerProvider.overrideWithValue(
    () async => (bytes: Uint8List(8), name: 'cdsl.pdf'),
  ),
];

/// Every new page and sheet over messy data in [cfg]. [details] limits how
/// many items of each kind get their page and sheet opened.
Future<Set<String>> runMessySweep(
  WidgetTester tester,
  MessyConfig cfg, {
  int details = 99,
}) async {
  final j = await Journey.open(
    tester,
    dark: cfg.dark,
    textScale: cfg.scale,
    overrides: messyOverrides(),
  );
  tester.view.physicalSize = Size(cfg.width * 3, cfg.height * 3);
  tester.view.devicePixelRatio = 3;
  await j.settle(2);
  final s = Sweep(j, cfg);
  await qaGuard(j.app, () async {
    await s.setHome();
    final ids = await seedMessy(j, mail: true);
    s.check('after seeding');

    // The tab, with everything open.
    await j.app.go('/wealth');
    await s.sweep('/wealth');
    final more = find.text('More you can track');
    if (more.evaluate().isNotEmpty) {
      await j.tap(more);
      await s.sweep('/wealth, More you can track open');
    }
    await j.scrollToTop();
    final alloc = find.text('Allocation');
    if (alloc.evaluate().isNotEmpty) {
      await j.tap(alloc);
      await s.sweep('/wealth allocation');
      await _closeSheet(j);
    }
    await j.addFromWealthMenu();
    await s.sweep('Add to Wealth menu');
    await _closeSheet(j);

    for (final id in [
      'vehicle',
      'fixedDeposit',
      'bonds',
      'retirement',
      'insuranceValue',
    ]) {
      await j.app.go('/wealth-section/$id');
      await s.sweep('/wealth-section/$id');
    }
    await j.app.go('/insurance');
    await s.sweep('/insurance');

    // Detail pages.
    for (final id in ids.vehicles.take(details)) {
      await _page(s, 'vehicle page $id', VehicleDetailScreen(id: id));
    }
    for (final id in ids.deposits.take(details)) {
      await _page(s, 'deposit page $id', DepositDetailScreen(depositId: id));
    }
    for (final id in ids.bonds.take(details)) {
      await _page(s, 'bond page $id', BondDetailScreen(holdingId: id));
    }
    for (final id in ids.retirement.take(details)) {
      await _page(
        s,
        'retirement page $id',
        RetirementDetailScreen(holdingId: id),
      );
    }
    for (final id in ids.policies.take(details)) {
      await _page(s, 'policy page $id', PolicyDetailScreen(policyId: id));
    }
    await _page(
      s,
      'claims page',
      ClaimsScreen(policyId: ids.healthWithClaims!),
    );

    // Sheets: empty, then each awkward item to edit.
    final c = j.app.container;
    final vehicles = await j.app.real(() => c.read(vehiclesProvider.future));
    final deposits = await j.app.real(() => c.read(depositsProvider.future));
    final bonds = await j.app.real(() => c.read(bondsProvider.future));
    final retire = await j.holdings('retirement');
    final policies = await j.app.real(() => c.read(policiesProvider.future));
    final claims = await j.app.real(
      () => c
          .read(insuranceServiceProvider)
          .claims(policyId: ids.healthWithClaims),
    );

    await _sheet(s, 'add car sheet', (x) => openAddVehicle(x));
    for (final v in vehicles.take(details)) {
      await _sheet(
        s,
        'edit car sheet ${v.holding.name.substring(0, 8)}',
        (x) => openAddVehicle(x, initial: v.holding),
      );
      await _sheet(
        s,
        'set car value sheet ${v.holding.name.substring(0, 8)}',
        (x) => showPulseSheet<void>(
          x,
          builder: (_) => SetVehicleValueSheet(view: v),
        ),
      );
    }
    await _sheet(
      s,
      'add deposit sheet',
      (x) => showPulseSheet<void>(
        x,
        full: true,
        builder: (_) => const AddDepositSheet(),
      ),
    );
    for (final d in deposits.take(details)) {
      await _sheet(
        s,
        'edit deposit sheet ${d.holding.name.substring(0, 8)}',
        (x) => showPulseSheet<void>(
          x,
          full: true,
          builder: (_) => AddDepositSheet(initial: d),
        ),
      );
    }
    await _sheet(
      s,
      'add bond sheet',
      (x) => showPulseSheet<void>(
        x,
        full: true,
        builder: (_) => const AddBondSheet(),
      ),
    );
    for (final b in bonds.take(details)) {
      await _sheet(
        s,
        'edit bond sheet ${b.holding.name.substring(0, 8)}',
        (x) => showPulseSheet<void>(
          x,
          full: true,
          builder: (_) => AddBondSheet(initial: b),
        ),
      );
    }
    await _sheet(s, 'add retirement sheet', (x) => openAddRetirement(x));
    for (final h in retire.where((h) => h.id != ids.gratuity).take(details)) {
      await _sheet(
        s,
        'edit retirement sheet ${h.name.substring(0, 8)}',
        (x) => openAddRetirement(x, initial: h),
      );
    }
    final gratuity = retire.where((h) => h.id == ids.gratuity).firstOrNull;
    await _sheet(s, 'add gratuity sheet', (x) => showGratuitySheet(x));
    await _sheet(
      s,
      'edit gratuity sheet',
      (x) => showGratuitySheet(x, existing: gratuity),
    );
    await _sheet(
      s,
      'add policy sheet',
      (x) => showPulseSheet<String>(
        x,
        full: true,
        builder: (_) => const PolicySheet(),
      ),
    );
    for (final p in policies.take(details)) {
      await _sheet(
        s,
        'edit policy sheet ${p.insurer.substring(0, 8)}',
        (x) => showPulseSheet<String>(
          x,
          full: true,
          builder: (_) => PolicySheet(initial: p),
        ),
      );
    }
    final health = policies.firstWhere((p) => p.id == ids.healthWithClaims);
    await _sheet(s, 'add claim sheet', (x) => openClaimSheet(x, health));
    for (final cl in claims.take(details.clamp(0, 3))) {
      await _sheet(
        s,
        'edit claim sheet ${cl.status.wire}',
        (x) => openClaimSheet(x, health, claim: cl),
      );
    }

    // The statement import: the guide, then the review of a messy demat
    // statement with forty huge bond rows.
    // ignore: unawaited_futures
    showPulseSheet<void>(
      _ctx(tester),
      full: true,
      builder: (_) => const CasImportSheet(),
    );
    await j.settle(4);
    await s.sweep('CAS import guide');
    final have = find.byKey(const Key('cas-have-pdf'));
    if (have.evaluate().isNotEmpty) {
      await j.tap(have);
      await j.app.real(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await j.settle(6);
      if (find.byKey(const Key('cas-demat-confirm')).evaluate().isEmpty) {
        s.failures.add('$cfg CAS import: messy demat review did not show');
      }
      await s.sweep('CAS demat review');
    }
    await _closeSheet(j);
  });
  _write(cfg, s.failures);
  await shutDown(tester);
  return s.failures;
}

/// Keeps each setting's failures in build/messy for the report.
void _write(Object name, Set<String> failures) {
  final dir = Directory('build/messy')..createSync(recursive: true);
  File(
    '${dir.path}/${name.toString().replaceAll(RegExp(r'[^A-Za-z0-9.]+'), '_')}.txt',
  ).writeAsStringSync(failures.join('\n'));
}

/// Writes [failures] under [name] in build/messy.
void writeFailures(String name, Set<String> failures) => _write(name, failures);
