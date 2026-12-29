import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:pulse/backup/backup_providers.dart';
import 'package:pulse/backup/backup_state.dart';
import 'package:pulse/backup/demo_backup.dart';
import 'package:pulse/backup/recovery_secret_store.dart';
import 'package:pulse/capture/capture_confirmation.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/analytics/privacy_controller.dart';
import 'package:pulse/core/privacy/app_lock.dart';
import 'package:pulse/core/privacy/screen_privacy.dart';
import 'package:pulse/core/privacy/secure_screen.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/widget_snapshot.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/backup/backup_screen.dart';
import 'package:pulse/features/privacy/lock_gate.dart';
import 'package:pulse/features/privacy/privacy_screen.dart';

import 'fake_auth.dart';

Future<AppLockController> _lock({
  KvStore? kv,
  bool enabled = false,
  FakeAuth? auth,
}) async {
  final store = kv ?? MemoryKvStore();
  if (enabled) await store.write(AppLockController.enabledKey, 'true');
  final c = AppLockController(store, auth ?? FakeAuth());
  await c.load();
  return c;
}

Future<ScreenPrivacyController> _privacy(
  AppLockController lock, {
  KvStore? kv,
  PrivacyPlatform? platform,
}) async {
  final c = ScreenPrivacyController(
    kv ?? MemoryKvStore(),
    lock,
    platform ?? const NoopPrivacyPlatform(),
  );
  await c.load();
  return c;
}

const _notice = CaptureNotice(
  txId: 'tx-1',
  amountMinor: 2850,
  currency: 'AED',
  merchant: 'BEAN & LEAF',
  last4: '4821',
);

void main() {
  group('ScreenPrivacyController', () {
    test('a fresh install covers the switcher and shows amounts', () async {
      final p = await _privacy(await _lock());
      expect(p.coverInSwitcher, isTrue);
      expect(p.hideOnLockScreen, isFalse);
      expect(p.hideFollowsLock, isTrue);
    });

    test('hiding amounts follows the app lock until chosen', () async {
      final auth = FakeAuth();
      final lock = await _lock(auth: auth);
      final p = await _privacy(lock);
      var notified = 0;
      p.addListener(() => notified++);
      await lock.enable();
      expect(p.hideOnLockScreen, isTrue);
      expect(notified, greaterThan(0));
      await p.setHideOnLockScreen(false);
      expect(p.hideOnLockScreen, isFalse);
      expect(p.hideFollowsLock, isFalse);
    });

    test('the lock always covers the switcher, whatever was chosen', () async {
      final lock = await _lock();
      final p = await _privacy(lock);
      await p.setCoverInSwitcher(false);
      expect(p.coverInSwitcher, isFalse);
      await lock.enable();
      expect(p.coverInSwitcher, isTrue);
      expect(p.coverForcedByLock, isTrue);
    });

    test('choices survive a restart', () async {
      final kv = MemoryKvStore();
      final lock = await _lock(kv: kv);
      final p = await _privacy(lock, kv: kv);
      await p.setCoverInSwitcher(false);
      await p.setHideOnLockScreen(true);
      final again = await _privacy(await _lock(kv: kv), kv: kv);
      expect(again.coverInSwitcher, isFalse);
      expect(again.hideOnLockScreen, isTrue);
    });

    test('hands the native side each change once', () async {
      final platform = RecordingPrivacyPlatform();
      final lock = await _lock();
      final p = await _privacy(lock, platform: platform);
      expect(platform.configured, [(cover: true, hide: false)]);
      await p.push();
      expect(platform.configured, hasLength(1), reason: 'no repeats');
      await p.setHideOnLockScreen(true);
      await p.setCoverInSwitcher(false);
      expect(platform.configured.last, (cover: false, hide: true));
      await lock.enable();
      await pumpEventQueue();
      expect(platform.configured.last, (cover: true, hide: true));
    });
  });

  group('upgrade from a build without these settings', () {
    test('App Lock on: amounts are hidden on the lock screen', () async {
      final kv = MemoryKvStore();
      await kv.write(AppLockController.enabledKey, 'true');
      await kv.write(AppLockController.delayKey, 'oneMinute');
      final lock = await _lock(kv: kv);
      final p = await _privacy(lock, kv: kv);
      expect(p.hideOnLockScreen, isTrue);
      expect(p.coverInSwitcher, isTrue);
      expect(await readHideOnLockScreen(kv), isTrue);
      // The lock's own choices are untouched.
      expect(lock.enabled, isTrue);
      expect(lock.delay, LockDelay.oneMinute);
      expect(await kv.read(hideOnLockScreenKey), isNull);
    });

    test('App Lock off: notices keep their amounts', () async {
      final kv = MemoryKvStore();
      expect(await readHideOnLockScreen(kv), isFalse);
      await kv.write(hideOnLockScreenKey, 'true');
      expect(await readHideOnLockScreen(kv), isTrue);
      await kv.write(AppLockController.enabledKey, 'true');
      await kv.write(hideOnLockScreenKey, 'false');
      expect(
        await readHideOnLockScreen(kv),
        isFalse,
        reason: 'an explicit choice beats the lock',
      );
    });
  });

  group('notice text', () {
    test('setting off: the notice keeps amount, shop and card', () {
      for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
        final t = _notice.postedText(
          hideOnLockScreen: false,
          platform: platform,
        );
        expect(t.title, 'Logged AED 28.50');
        expect(t.body, 'BEAN & LEAF · card 4821');
      }
    });

    test('setting on, iPhone: plain words, nothing about the payment', () {
      final t = _notice.postedText(
        hideOnLockScreen: true,
        platform: TargetPlatform.iOS,
      );
      expect(t, lockedPaymentNotice);
      expect('${t.title} ${t.body}', isNot(contains('28')));
      expect('${t.title} ${t.body}', isNot(contains('BEAN')));
      expect('${t.title} ${t.body}', isNot(contains('4821')));
    });

    test('setting on, Android: full text, the private channel hides it', () {
      final t = _notice.postedText(
        hideOnLockScreen: true,
        platform: TargetPlatform.android,
      );
      expect(t.title, 'Logged AED 28.50');
    });

    test('reminders on iPhone keep a plain title and drop the body', () {
      const fee = NoticeText(
        'Card fee in 3 days',
        'AED 1,200.00 more spend by 5 Jan waives the AED 300 fee.',
      );
      expect(
        reminderNoticeText(fee, hide: true, platform: TargetPlatform.iOS),
        const NoticeText('Card fee in 3 days', lockedReminderBody),
      );
      const sip = NoticeText('SIP of INR 5,000 tomorrow', 'Into a fund.');
      expect(
        reminderNoticeText(sip, hide: true, platform: TargetPlatform.iOS).title,
        lockedReminderTitle,
      );
      expect(
        reminderNoticeText(fee, hide: false, platform: TargetPlatform.iOS),
        fee,
      );
      expect(
        reminderNoticeText(fee, hide: true, platform: TargetPlatform.android),
        fee,
      );
    });

    test('names an amount', () {
      expect(namesAmount('Logged AED 28.50'), isTrue);
      expect(namesAmount('Dhs 40 at a shop'), isTrue);
      expect(namesAmount('₹999 renewal'), isTrue);
      expect(namesAmount('paid 1,234.50'), isTrue);
      expect(namesAmount('Card fee in 3 days'), isFalse);
      expect(namesAmount('Expires tomorrow: Lounge access'), isFalse);
    });
  });

  group('iOS widget', () {
    test('asks for redaction when amounts are hidden', () {
      final on = buildWidgetSnapshot(
        safe: null,
        cards: const [],
        best: const [],
        now: DateTime(2026, 12, 24, 9),
        hideOnLockScreen: true,
      );
      final off = buildWidgetSnapshot(
        safe: null,
        cards: const [],
        best: const [],
        now: DateTime(2026, 12, 24, 9),
        hideOnLockScreen: false,
      );
      expect(jsonDecode(jsonEncode(on.toJson()))['sensitive'], isTrue);
      expect(jsonDecode(jsonEncode(off.toJson()))['sensitive'], isFalse);
      expect(on.toJson()['v'], 1, reason: 'older widgets still read it');
    });
  });

  group('method channel', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('pulse/privacy');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('sends the choices and the secure flag', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return null;
      });
      final p = MethodChannelPrivacyPlatform();
      await p.configure(coverInSwitcher: true, hideOnLockScreen: false);
      await p.setSecure(true);
      expect(calls.map((c) => c.method), ['configure', 'setSecure']);
      expect(calls.first.arguments, {
        'coverInSwitcher': true,
        'hideOnLockScreen': false,
      });
      expect(calls.last.arguments, {'on': true});
    });

    test('a platform without the channel is fine', () async {
      await MethodChannelPrivacyPlatform().setSecure(true);
    });
  });

  group('app switcher cover', () {
    Future<ScreenPrivacyController> pump(
      WidgetTester tester, {
      bool cover = true,
    }) async {
      PulseTheme.useGoogleFonts = false;
      final lock = await _lock();
      final p = await _privacy(lock);
      if (!cover) await p.setCoverInSwitcher(false);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLockProvider.overrideWithValue(lock),
            screenPrivacyProvider.overrideWithValue(p),
          ],
          child: MaterialApp(
            theme: PulseTheme.light,
            builder: (context, child) => LockGate(child: child!),
            home: const Scaffold(body: Text('secret balance')),
          ),
        ),
      );
      await tester.pump();
      return p;
    }

    testWidgets('covers the app when inactive with App Lock off', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byKey(const Key('privacy-cover')), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byKey(const Key('privacy-cover')), findsOneWidget);
      expect(find.byKey(const Key('lock-screen')), findsNothing);
      expect(find.text('Pulse is locked'), findsNothing);
      // The cover sits over everything underneath.
      expect(find.text('secret balance').hitTestable(), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byKey(const Key('privacy-cover')), findsNothing);
      expect(find.text('secret balance'), findsOneWidget);
    });

    testWidgets('stays off when turned off', (tester) async {
      await pump(tester, cover: false);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byKey(const Key('privacy-cover')), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    });
  });

  group('SecureScreen', () {
    testWidgets('sets the flag while open, counted across nested screens', (
      tester,
    ) async {
      final platform = RecordingPrivacyPlatform();
      final show = ValueNotifier<int>(2);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [privacyPlatformProvider.overrideWithValue(platform)],
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: ValueListenableBuilder<int>(
              valueListenable: show,
              builder: (_, n, _) => Column(
                children: [
                  if (n >= 1) const SecureScreen(child: Text('phrase')),
                  if (n >= 2) const SecureScreen(child: Text('sheet')),
                ],
              ),
            ),
          ),
        ),
      );
      expect(platform.secure, [true]);
      expect(SecureScreen.openCount, 2);
      show.value = 1;
      await tester.pump();
      expect(platform.secure, [true], reason: 'one secure screen still open');
      show.value = 0;
      await tester.pump();
      expect(platform.secure, [true, false]);
      expect(SecureScreen.openCount, 0);
    });
  });

  group('Settings > Privacy rows', () {
    Future<ScreenPrivacyController> pump(
      WidgetTester tester, {
      required ThemeMode mode,
      double scale = 1,
    }) async {
      PulseTheme.useGoogleFonts = false;
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final lock = await _lock();
      final p = await _privacy(lock);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            privacyControllerProvider.overrideWithValue(
              PrivacyController(MemoryKvStore()),
            ),
            appLockProvider.overrideWithValue(lock),
            screenPrivacyProvider.overrideWithValue(p),
          ],
          child: MaterialApp(
            theme: PulseTheme.light,
            darkTheme: PulseTheme.dark,
            themeMode: mode,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const PrivacyScreen(),
          ),
        ),
      );
      await tester.pump();
      return p;
    }

    Future<void> scrollTo(WidgetTester tester, Key key) async {
      await tester.scrollUntilVisible(
        find.byKey(key),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(key));
      await tester.pumpAndSettle();
    }

    testWidgets('both switches work, in light mode', (tester) async {
      final p = await pump(tester, mode: ThemeMode.light);
      await scrollTo(tester, const Key('hide-lock-screen-switch'));
      expect(
        tester
            .widget<Switch>(find.byKey(const Key('switcher-cover-switch')))
            .value,
        isTrue,
      );
      expect(
        tester
            .widget<Switch>(find.byKey(const Key('hide-lock-screen-switch')))
            .value,
        isFalse,
      );
      await tester.tap(find.byKey(const Key('hide-lock-screen-switch')));
      await tester.pump();
      expect(p.hideOnLockScreen, isTrue);
      await scrollTo(tester, const Key('switcher-cover-switch'));
      await tester.tap(find.byKey(const Key('switcher-cover-switch')));
      await tester.pump();
      expect(p.coverInSwitcher, isFalse);
      // The whole row is the tap target too.
      await tester.tap(find.text('Cover Pulse in the app switcher'));
      await tester.pump();
      expect(p.coverInSwitcher, isTrue);
    });

    testWidgets('fit at text size 2.0 in dark mode', (tester) async {
      await pump(tester, mode: ThemeMode.dark, scale: 2.0);
      for (final key in [
        const Key('switcher-cover-row'),
        const Key('hide-lock-screen-row'),
      ]) {
        await scrollTo(tester, key);
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(48),
        );
      }
      expect(find.text('Hide amounts on the lock screen'), findsOneWidget);
      final semantics = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    });
  });
  group('recovery phrase needs the owner', () {
    const phrase =
        'abandon ability able about above absent absorb abstract absurd '
        'abuse access accident';

    Future<({FakeAuth auth, RecordingPrivacyPlatform platform})> pump(
      WidgetTester tester, {
      bool supported = true,
      bool accept = true,
    }) async {
      PulseTheme.useGoogleFonts = false;
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final auth = FakeAuth(supported: supported, accept: accept);
      final platform = RecordingPrivacyPlatform();
      final lock = await _lock(auth: auth);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            analyticsProvider.overrideWithValue(NoopAnalytics()),
            sessionProvider.overrideWith((ref) => SessionController()),
            backupControllerProvider.overrideWithValue(
              DemoBackupController(
                initial: const BackupState(enabled: true, secretKind: 'phrase'),
              ),
            ),
            recoverySecretStoreProvider.overrideWithValue(
              MemoryRecoverySecretStore(phrase),
            ),
            appLockProvider.overrideWithValue(lock),
            privacyPlatformProvider.overrideWithValue(platform),
          ],
          child: MaterialApp.router(
            theme: PulseTheme.light,
            routerConfig: GoRouter(
              routes: [
                GoRoute(path: '/', builder: (_, _) => const BackupScreen()),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      return (auth: auth, platform: platform);
    }

    Future<void> tapShow(WidgetTester tester) async {
      final row = find.byKey(const Key('show-recovery-phrase'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('a confirmed owner sees it, on a secure screen', (
      tester,
    ) async {
      final t = await pump(tester);
      await tapShow(tester);
      expect(t.auth.prompts, 1);
      expect(find.byKey(const Key('recovery-phrase-dialog')), findsOneWidget);
      expect(find.textContaining('abandon ability'), findsOneWidget);
      expect(t.platform.secure, [true]);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.textContaining('abandon ability'), findsNothing);
      expect(t.platform.secure, [true, false]);
    });

    testWidgets('a failed check shows nothing and says why', (tester) async {
      final t = await pump(tester, accept: false);
      await tapShow(tester);
      expect(t.auth.prompts, 1);
      expect(find.byKey(const Key('recovery-phrase-dialog')), findsNothing);
      expect(find.textContaining('abandon'), findsNothing);
      expect(find.byKey(const Key('owner-check-failed')), findsOneWidget);
      expect(find.textContaining('did not confirm it is you'), findsOneWidget);
      expect(t.platform.secure, isEmpty);
    });

    testWidgets('a phone with no passcode is told how to go on', (
      tester,
    ) async {
      final t = await pump(tester, supported: false);
      await tapShow(tester);
      expect(t.auth.prompts, 0);
      expect(find.textContaining('abandon'), findsNothing);
      expect(find.textContaining('Set a passcode or Face ID'), findsOneWidget);
    });

    testWidgets('changing the key asks first too', (tester) async {
      final t = await pump(tester, accept: false);
      final row = find.text('Change passphrase');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(t.auth.prompts, 1);
      expect(find.byKey(const Key('owner-check-failed')), findsOneWidget);
    });
  });
}
