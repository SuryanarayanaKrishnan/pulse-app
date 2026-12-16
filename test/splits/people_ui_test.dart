import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/app.dart';
import 'package:pulse/bugreport/shake_host.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/local/local_repository.dart';
import 'package:pulse/data/local/splits_store.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';

/// Every way to add a split, on the real on-device ledger: someone paid for
/// me with no group, by shares, into a group, and a person's own page.
class _Rec implements Analytics {
  final events = <AnalyticsEvent>[];
  @override
  void track(AnalyticsEvent e) => events.add(e);
  @override
  Future<void> init() async {}
  @override
  void screen(String name) {}
  @override
  void identify(String userId) {}
  @override
  void reset() {}
}

Future<LocalPulseRepository> _repo(WidgetTester t) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = PulseDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final catalog = CatalogService(
    db: db,
    bundled: () async => File('assets/catalog/cards.json').readAsStringSync(),
  );
  await t.runAsync(catalog.loadBundled);
  final pipeline = IngestPipeline(db);
  addTearDown(pipeline.dispose);
  return LocalPulseRepository(db: db, catalog: catalog, pipeline: pipeline);
}

Future<void> _pump(WidgetTester t, LocalPulseRepository repo, _Rec rec) async {
  PulseTheme.useGoogleFonts = false;
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shakeSourceProvider.overrideWithValue(() => const Stream.empty()),
        repositoryProvider.overrideWithValue(repo),
        analyticsProvider.overrideWithValue(rec),
        sessionProvider.overrideWith(
          (ref) => SessionController(
            onboarded: true,
            signedIn: true,
            connected: true,
          ),
        ),
      ],
      child: const PulseApp(initialLocation: '/splits'),
    ),
  );
  await _settle(t);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  for (var i = 0; i < 3; i++) {
    ScaffoldMessenger.of(t.element(f)).removeCurrentSnackBar();
  }
  await t.pump(const Duration(milliseconds: 400));
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await _settle(t);
}

Finder _k(String k) => find.byKey(ValueKey(k));

void main() {
  testWidgets('someone paid for me, with no group: they are the payer and '
      'it sits with the person', (t) async {
    final repo = await _repo(t);
    await t.runAsync(() => repo.addSplitFriend('Bo'));
    await _pump(t, repo, _Rec());
    expect(_k('person-Bo'), findsOneWidget);
    expect(find.text('Nothing split yet'), findsOneWidget);

    await _tap(t, _k('splits-someone-paid'));
    await t.enterText(_k('split-title'), 'Taxi');
    await t.enterText(_k('split-amount'), '60');
    await _tap(t, _k('split-between-Bo'));
    await _tap(t, _k('split-save'));

    final groups = (await t.runAsync(repo.splitGroups))!;
    final g = groups.single;
    expect(g.isDirect, isTrue, reason: 'no made-up group');
    final bo = g.members.firstWhere((m) => m.id != 'me');
    final e = g.expenses.single;
    expect((e.title, e.amount, e.paidBy), ('Taxi', 60.0, bo.id));
    expect(find.text('You owe AED 30.00'), findsOneWidget);
    // Not listed as a group.
    await _tap(t, _k('splits-view-groups'));
    expect(_k('group-row-Bo'), findsNothing);
  });

  testWidgets('split by shares: 2 shares pays twice what 1 does', (t) async {
    final repo = await _repo(t);
    await t.runAsync(() async {
      await repo.addSplitFriend('Bo');
      await repo.addSplitFriend('Sara');
    });
    await _pump(t, repo, _Rec());
    await _tap(t, _k('splits-add-expense'));
    await t.enterText(_k('split-title'), 'Villa');
    await t.enterText(_k('split-amount'), '300');
    await _tap(t, _k('split-between-Bo'));
    await _tap(t, _k('split-between-Sara'));
    await _tap(t, _k('split-mode-shares'));
    await t.enterText(_k('split-share-Bo'), '2');
    await t.pump();
    expect(t.widget<Text>(_k('split-share-aed-Bo')).data, 'AED 150.00');
    await _tap(t, _k('split-save'));

    final g = (await t.runAsync(repo.splitGroups))!.single;
    expect(g.isDirect, isTrue);
    expect(g.title, 'Bo & Sara');
    final e = g.expenses.single;
    final byName = {
      for (final en in e.shares!.entries) g.member(en.key)!.name: en.value,
    };
    expect(byName, {'You': 75.0, 'Bo': 150.0, 'Sara': 75.0});
  });

  testWidgets('pick a group and its people come with it', (t) async {
    final repo = await _repo(t);
    await t.runAsync(
      () => repo.createSplitGroup(
        name: 'Padel',
        members: const [
          NewGroupMember(name: 'Ali'),
          NewGroupMember(name: 'Omar'),
        ],
      ),
    );
    await _pump(t, repo, _Rec());
    await _tap(t, _k('splits-add-expense'));
    await t.enterText(_k('split-title'), 'Court');
    await t.enterText(_k('split-amount'), '120');
    await _tap(t, _k('split-group-Padel'));
    expect(find.text('AED 40.00 each'), findsOneWidget);
    await _tap(t, _k('split-save'));
    final g = (await t.runAsync(repo.splitGroups))!.single;
    expect(g.name, 'Padel');
    expect(g.expenses.single.participants.length, 3);
  });

  testWidgets('a person\'s page: one balance from every group, settle once', (
    t,
  ) async {
    final repo = await _repo(t);
    await t.runAsync(() async {
      final trip = await repo.createSplitGroup(
        name: 'Trip',
        members: const [NewGroupMember(name: 'Ali')],
      );
      final ali = trip.members.firstWhere((m) => m.id != 'me');
      await repo.addSplitExpense(
        trip.id,
        SplitExpense(
          id: '',
          title: 'Hotel',
          paidBy: 'me',
          amount: 90,
          participants: ['me', ali.id],
          date: DateTime(2026, 12, 10),
        ),
      );
      final direct = await repo.directSplitWith([ali.personId!]);
      final ali2 = direct.members.firstWhere((m) => m.id != 'me');
      await repo.addSplitExpense(
        direct.id,
        SplitExpense(
          id: '',
          title: 'Coffee',
          paidBy: 'me',
          amount: 20,
          participants: ['me', ali2.id],
          date: DateTime(2026, 12, 11),
        ),
      );
    });
    await _pump(t, repo, _Rec());
    expect(find.text('Owes you AED 55.00 · across 2'), findsOneWidget);
    await _tap(t, find.text('Ali').first);
    expect(find.text('Ali owes you'), findsOneWidget);
    expect(_k('person-in-Trip'), findsOneWidget);
    expect(_k('person-in-direct'), findsOneWidget);
    expect(_k('person-expense-'), findsNothing);
    expect(find.text('Hotel'), findsOneWidget);
    expect(find.text('Coffee'), findsOneWidget);

    await _tap(t, _k('person-settle'));
    expect(find.text('All settled with Ali'), findsOneWidget);
  });
}
