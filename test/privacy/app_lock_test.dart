import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/privacy/app_lock.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/privacy/lock_gate.dart';

import 'fake_auth.dart';

Future<AppLockController> _make(
  FakeAuth auth, {
  KvStore? kv,
  DateTime Function()? clock,
}) async {
  final c = AppLockController(kv ?? MemoryKvStore(), auth, clock: clock);
  await c.load();
  return c;
}

void main() {
  group('AppLockController', () {
    test('is off by default and never locks', () async {
      final c = await _make(FakeAuth());
      expect(c.enabled, isFalse);
      expect(c.locked, isFalse);
      c.onLeft();
      c.onReturned();
      expect(c.locked, isFalse);
    });

    test('turning on asks the phone first', () async {
      final auth = FakeAuth(accept: false);
      final c = await _make(auth);
      expect(await c.enable(), LockEnableResult.cancelled);
      expect(c.enabled, isFalse);
      auth.accept = true;
      expect(await c.enable(), LockEnableResult.enabled);
      expect(c.enabled, isTrue);
      expect(c.locked, isFalse, reason: 'just proved it, so stay open');
    });

    test('a phone with no passcode cannot turn it on', () async {
      final c = await _make(FakeAuth(supported: false));
      expect(await c.enable(), LockEnableResult.notSupported);
      expect(c.enabled, isFalse);
    });

    test('a fresh start is locked, and unlock opens it', () async {
      final kv = MemoryKvStore();
      await (await _make(FakeAuth(), kv: kv)).enable();
      final c = await _make(FakeAuth(), kv: kv);
      expect(c.enabled, isTrue);
      expect(c.locked, isTrue);
      expect(await c.unlock(), isTrue);
      expect(c.locked, isFalse);
    });

    test('a failed unlock stays locked', () async {
      final kv = MemoryKvStore();
      await (await _make(FakeAuth(), kv: kv)).enable();
      final c = await _make(FakeAuth(accept: false), kv: kv);
      expect(await c.unlock(), isFalse);
      expect(c.locked, isTrue);
    });

    test('a platform failure is exposed, not swallowed', () async {
      final kv = MemoryKvStore();
      await (await _make(FakeAuth(), kv: kv)).enable();
      final auth = FakeAuth(accept: false)..failWith = 'LAError -4 app cancel';
      final c = await _make(auth, kv: kv);
      expect(await c.unlock(), isFalse);
      expect(c.lastError, 'LAError -4 app cancel');
    });

    test('locks only after the chosen delay', () async {
      var now = DateTime(2026, 1, 1, 9);
      final c = await _make(FakeAuth(), clock: () => now);
      await c.enable();
      await c.setDelay(LockDelay.oneMinute);

      c.onLeft();
      now = now.add(const Duration(seconds: 30));
      c.onReturned();
      expect(c.locked, isFalse);

      c.onLeft();
      now = now.add(const Duration(minutes: 2));
      c.onReturned();
      expect(c.locked, isTrue);
    });

    test('immediately locks on any return', () async {
      final c = await _make(FakeAuth());
      await c.enable();
      c.onLeft();
      c.onReturned();
      expect(c.locked, isTrue);
    });

    test(
      'turning off asks the phone, and keeps the lock on if refused',
      () async {
        final auth = FakeAuth();
        final c = await _make(auth);
        await c.enable();
        auth.accept = false;
        expect(await c.disable(), isFalse);
        expect(c.enabled, isTrue);
        auth.accept = true;
        expect(await c.disable(), isTrue);
        expect(c.enabled, isFalse);
      },
    );

    test(
      'the choice survives a restart; a lost passcode does not lock you out',
      () async {
        final kv = MemoryKvStore();
        await (await _make(FakeAuth(), kv: kv)).enable();
        final gone = await _make(FakeAuth(supported: false), kv: kv);
        expect(gone.enabled, isFalse);
        expect(gone.locked, isFalse);
      },
    );
  });

  group('LockGate', () {
    Future<AppLockController> pump(WidgetTester tester, FakeAuth auth) async {
      PulseTheme.useGoogleFonts = false;
      final kv = MemoryKvStore();
      await (await _make(FakeAuth(), kv: kv)).enable();
      final lock = await _make(auth, kv: kv);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appLockProvider.overrideWithValue(lock)],
          child: MaterialApp(
            theme: PulseTheme.light,
            builder: (context, child) => LockGate(child: child!),
            home: const Scaffold(body: Text('secret balance')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return lock;
    }

    testWidgets('hides the app while locked, asks once, then shows it', (
      tester,
    ) async {
      final auth = FakeAuth(accept: false);
      final lock = await pump(tester, auth);
      expect(auth.prompts, 1, reason: 'asks on open');
      expect(find.byKey(const Key('lock-screen')), findsOneWidget);
      expect(find.text('Pulse is locked'), findsOneWidget);
      expect(find.text('secret balance'), findsNothing);

      auth.accept = true;
      await tester.tap(find.text('Unlock'));
      await tester.pump();
      await tester.pump();
      expect(lock.locked, isFalse);
      expect(find.byKey(const Key('lock-screen')), findsNothing);
      expect(find.text('secret balance'), findsOneWidget);
    });

    testWidgets('covers the screen in the app switcher, then clears', (
      tester,
    ) async {
      final lock = await pump(tester, FakeAuth());
      expect(lock.locked, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byKey(const Key('lock-screen')), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byKey(const Key('lock-screen')), findsNothing);
    });

    testWidgets('coming back from the background locks and asks again', (
      tester,
    ) async {
      final auth = FakeAuth();
      final lock = await pump(tester, auth);
      expect(auth.prompts, 1);
      final b = tester.binding;
      b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      b.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      b.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(auth.prompts, 2);
      expect(lock.locked, isFalse);
    });
  });
}
