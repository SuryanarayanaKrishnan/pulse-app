// Household needs an account, so it asks for one before a code exists, and
// every failure says so (#726).
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/household/household_keys.dart';
import 'package:pulse/core/household/household_models.dart';
import 'package:pulse/core/household/household_scope.dart';
import 'package:pulse/core/household/household_store.dart';
import 'package:pulse/core/network/cloud_access.dart';
import 'package:pulse/core/sync/sync_state.dart';
import 'package:pulse/core/sync/sync_transport.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/demo_household.dart';
import 'package:pulse/data/household_service.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/household/household_screen.dart';
import 'package:pulse/household/household_providers.dart';

class _State extends MemorySyncStateStore implements ClearableStateStore {
  @override
  Future<void> clear() async => json = null;
}

/// A server that can be made to fail or to wait.
class _Server extends MemorySyncTransport {
  Object? fail;
  Completer<void>? hold;
  int lists = 0;
  @override
  Future<List<String>> list(String prefix) async {
    lists++;
    if (hold != null) await hold!.future;
    if (fail != null) throw fail!;
    return super.list(prefix);
  }
}

/// A phone whose storage refuses to be written.
class _BrokenStore extends MemoryHouseholdStore {
  @override
  Future<void> saveConfig(HouseholdConfig c) async =>
      throw StateError('disk full');
}

HRow _cardTx(String id, String merchant, int amount) => HRow(
  table: HTable.transactions,
  id: id,
  values: {
    'category_id': 'groceries',
    'amount_minor': amount,
    'currency': 'AED',
    'direction': 'debit',
    'merchant': merchant,
    'posted_at': AppClock.now().toUtc().toIso8601String(),
    'excluded': false,
    'card_catalog_id': 'card_x',
  },
);

class _Rig {
  _Rig(
    this.access, {
    this.joined = false,
    this.server,
    MemoryHouseholdStore? store,
  }) : store = store ?? MemoryHouseholdStore();
  final CloudAccess access;
  final bool joined;
  final _Server? server;
  final keys = MemoryHouseholdKeyStore();
  MemoryHouseholdStore store;
  final session = SessionController(
    onboarded: true,
    signedIn: true,
    connected: true,
  );

  Future<List<Override>> overrides() async {
    if (joined) {
      store = await demoJoinedHousehold(
        () async => [
          _cardTx('t1', 'Carrefour', 25000),
          _cardTx('t2', 'Lulu', 10000),
        ],
      );
      await store.setOwnership('transactions', 't2', owner: demoPartner);
      keys.key = Uint8List.fromList(List.filled(32, 7));
    }
    final svc = HouseholdService(
      store: store,
      keys: keys,
      analytics: NoopAnalytics(),
      transportFor: server == null ? null : (_, _) => server!,
      stateStoreFor: server == null ? null : (_) => _State(),
    );
    return [
      householdStoreProvider.overrideWithValue(store),
      householdKeyStoreProvider.overrideWithValue(keys),
      householdServiceProvider.overrideWithValue(svc),
      cloudAccessProvider.overrideWithValue(access),
      repositoryProvider.overrideWithValue(
        MockPulseRepository(latency: Duration.zero),
      ),
      kvStoreProvider.overrideWithValue(MemoryKvStore()),
      sessionProvider.overrideWith((ref) => session),
    ];
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Rig rig, {
  String at = '/household',
  double scale = 1,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(750, 1334);
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: await rig.overrides(),
      child: PulseApp(initialLocation: at),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    150,
    scrollable: find
        .descendant(
          of: find.byType(HouseholdScreen),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await Scrollable.ensureVisible(tester.element(f), alignment: 0.4);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(f);
  await _settle(tester);
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('signed out: start and join ask for sign-in, x$scale', (
      tester,
    ) async {
      final rig = _Rig(CloudAccess.signedOut);
      await _pump(tester, rig, scale: scale);
      for (final (button, field) in [
        ('household_start', 'household_create'),
        ('household_join', 'join_go'),
      ]) {
        await _tap(tester, find.byKey(Key(button)));
        expect(find.byKey(const Key('needs_sign_in')), findsOneWidget);
        expect(find.byKey(Key(field)), findsNothing);
        await tester.tapAt(const Offset(180, 20)); // close it
        await _settle(tester);
      }
      expect(await rig.keys.load(), isNull, reason: 'no code was made');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('signing in from there comes back to Household', (tester) async {
    final rig = _Rig(CloudAccess.signedOut);
    await _pump(tester, rig);
    await _tap(tester, find.byKey(const Key('household_start')));
    await tester.tap(find.text('Sign in'));
    await _settle(tester);
    expect(rig.session.signInRequested, isTrue);
    expect(find.byType(HouseholdScreen), findsNothing);
    rig.session.signIn();
    await _settle(tester);
    expect(find.byType(HouseholdScreen), findsOneWidget);
  });

  testWidgets('already in one, signed out: a Sign in button and no code', (
    tester,
  ) async {
    final rig = _Rig(CloudAccess.signedOut, joined: true, server: _Server());
    await _pump(tester, rig);
    await _tap(tester, find.byKey(const Key('household_invite')));
    expect(find.byKey(const Key('needs_sign_in')), findsOneWidget);
    expect(find.byKey(const Key('invite_code')), findsNothing);
    await tester.tapAt(const Offset(180, 20));
    await _settle(tester);

    final id = (await rig.store.config())!.id;
    await _tap(tester, find.byKey(const Key('household_rotate')));
    expect(find.byKey(const Key('needs_sign_in')), findsOneWidget);
    expect((await rig.store.config())!.id, id);
    await tester.tapAt(const Offset(180, 20));
    await _settle(tester);

    await _tap(tester, find.byKey(const Key('household_sign_in')));
    expect(find.text('Update now'), findsNothing);
    expect(rig.session.signInRequested, isTrue);
  });

  testWidgets('Update now: progress, then the time, then a plain error', (
    tester,
  ) async {
    final server = _Server();
    final rig = _Rig(CloudAccess.ready, joined: true, server: server);
    await _pump(tester, rig);
    server.hold = Completer<void>();
    await _tap(tester, find.byKey(const Key('household_update')));
    expect(find.text('Syncing…'), findsOneWidget);
    expect(find.byKey(const Key('household_update')), findsNothing);
    server.hold!.complete();
    server.hold = null;
    await _settle(tester);
    expect(find.text('Updated just now'), findsOneWidget);

    server.fail = DioException(
      requestOptions: RequestOptions(),
      type: DioExceptionType.connectionError,
    );
    await _tap(tester, find.byKey(const Key('household_update')));
    expect(find.text('Not updated'), findsOneWidget);
    expect(find.textContaining("You're offline"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone that cannot share says so instead of nothing', (
    tester,
  ) async {
    await _pump(tester, _Rig(CloudAccess.unavailable, joined: true));
    await _tap(tester, find.byKey(const Key('household_update')));
    expect(find.textContaining("isn't available"), findsOneWidget);
  });

  testWidgets('just signed in: Household updates by itself', (tester) async {
    final server = _Server();
    await _pump(tester, _Rig(CloudAccess.ready, joined: true, server: server));
    expect(server.lists, greaterThan(0));
  });

  testWidgets('starting one that cannot be saved says so', (tester) async {
    await _pump(tester, _Rig(CloudAccess.ready, store: _BrokenStore()));
    await _tap(tester, find.byKey(const Key('household_start')));
    await tester.enterText(find.byKey(const Key('household_myname')), 'Maya');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('household_create')));
    await tester.tap(find.byKey(const Key('household_create')));
    await _settle(tester);
    expect(find.textContaining("Couldn't start"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving offline says others may still see what was shared', (
    tester,
  ) async {
    final server = _Server()..fail = Exception('down');
    final rig = _Rig(CloudAccess.ready, joined: true, server: server);
    await _pump(tester, rig);
    await _tap(tester, find.byKey(const Key('household_leave')));
    await tester.tap(find.byKey(const Key('leave_confirm')));
    await _settle(tester);
    expect(await rig.store.config(), isNull);
    expect(find.textContaining('may still see'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('Joint: each card has mine, theirs and shared, x$scale', (
      tester,
    ) async {
      final rig = _Rig(CloudAccess.ready, joined: true);
      await _pump(tester, rig, at: '/budget', scale: scale);
      await tester.tap(find.text('Joint'));
      await _settle(tester);
      final card = find.byKey(const Key('joint_card_card_x_here'));
      await tester.scrollUntilVisible(
        card,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(tester.element(card), alignment: 0.4);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.descendant(
          of: card,
          matching: find.text("Mine AED 250 · Omar's AED 100 · Shared AED 0"),
        ),
        findsOneWidget,
      );
      await tester.tap(card);
      await _settle(tester);
      expect(find.text('Carrefour'), findsOneWidget);
      await tester.tap(find.text('Carrefour'));
      await _settle(tester);
      expect(find.text('Who is this for?'), findsOneWidget);
      final shared = find.byKey(const Key('owner_shared'));
      await tester.ensureVisible(shared);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(shared);
      await _settle(tester);
      expect((await rig.store.ownership('transactions', 't1')).owner, 'shared');
      expect(tester.takeException(), isNull);
    });
  }
}
