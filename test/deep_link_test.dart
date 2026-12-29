import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/apple_shortcut.dart';
import 'package:pulse/capture/ingest_link.dart';
import 'package:pulse/capture/ingest_queue.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/capture/shortcut_links.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/router/router.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/api/ingest_api.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';

/// A signed-in app whose ingest uploads land in [sent].
class _Rig {
  _Rig({KvStore? kv}) : kv = kv ?? MemoryKvStore();
  final KvStore kv;
  final sent = <PendingIngest>[];
  final opened = <Uri>[];
  late GoRouter router;
  late SessionController session;
  String? clipboard;

  Future<void> pump(
    WidgetTester tester, {
    TargetPlatform platform = TargetPlatform.iOS,
    double textScale = 1,
  }) async {
    PulseTheme.useGoogleFonts = false;
    session = SessionController(
      onboarded: true,
      signedIn: true,
      connected: true,
    );
    router = buildRouter(
      session: session,
      analytics: NoopAnalytics(),
      linkPlatform: platform,
    );
    addTearDown(router.dispose);
    addTearDown(session.dispose);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(
            MockPulseRepository(latency: Duration.zero),
          ),
          kvStoreProvider.overrideWithValue(kv),
          ingestSenderProvider.overrideWithValue((item) async {
            sent.add(item);
            return SendOutcome.sent;
          }),
          urlOpenerProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: MaterialApp.router(
          theme: PulseTheme.dark,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
  }

  Future<void> open(WidgetTester tester, String link) async {
    router.go(link);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    // Let the page transition finish, as it would before a person taps.
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pump();
    await tester.tap(find.byKey(Key(key)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<String> key() => IngestTokenStore(kv).token();

  Future<void> close(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
  }
}

const _payment =
    'pulse://ingest?amount=45.50&merchant=Starbucks&card=Visa%204821';
final _bankText =
    'pulse://ingest?sender=MASHREQ&text='
    '${Uri.encodeQueryComponent('Purchase of AED 12.00 at TEST using card ending 0000')}';

void main() {
  group("link with this phone's key saves without asking", () {
    testWidgets('a payment link', (tester) async {
      final rig = _Rig();
      await rig.pump(tester);
      final key = await rig.key();
      await rig.open(tester, '$_payment${ingestKeySuffix(key)}');

      expect(rig.router.state.uri.path, Routes.appleIngest);
      expect(find.byKey(const Key('apple_ingest_confirm')), findsNothing);
      expect(find.text('Payment captured'), findsOneWidget);
      expect(rig.sent, hasLength(1));
      expect(rig.sent.single.channel, IngestChannel.appleShortcut);
      expect((rig.sent.single.payload['fields']! as Map)['amount_minor'], 4550);
      // The key is never stored with the payment.
      expect(jsonEncode(rig.sent.single.payload), isNot(contains(key)));

      // Back Home after the confirmation, as before.
      await tester.pump(const Duration(seconds: 2));
      expect(rig.router.state.uri.path, Routes.home);
      await rig.close(tester);
    });

    testWidgets('a bank text link', (tester) async {
      final rig = _Rig();
      await rig.pump(tester);
      final key = await rig.key();
      await rig.open(tester, '$_bankText${ingestKeySuffix(key)}');
      expect(find.text('Bank text added'), findsOneWidget);
      expect(rig.sent, hasLength(1));
      expect(rig.sent.single.channel, IngestChannel.sms);
      expect(rig.sent.single.payload['sender'], 'MASHREQ');
      expect(jsonEncode(rig.sent.single.payload), isNot(contains(key)));
      await tester.pump(const Duration(seconds: 2));
      expect(rig.router.state.uri.path, Routes.home);
      await rig.close(tester);
    });
  });

  group('link without the key asks first', () {
    testWidgets('shows amount, shop and card and saves nothing until Add', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.pump(tester);
      await rig.open(tester, _payment);

      expect(find.text('Add this payment?'), findsOneWidget);
      expect(find.text('AED 45.50'), findsOneWidget);
      expect(find.text('Starbucks'), findsOneWidget);
      expect(find.text('Visa 4821'), findsOneWidget);
      expect(rig.sent, isEmpty);
      // It waits for the person: no time-out saves it.
      await tester.pump(const Duration(seconds: 10));
      expect(rig.sent, isEmpty);
      expect(rig.router.state.uri.path, Routes.appleIngest);

      await rig.tap(tester, 'apple_ingest_add');
      expect(find.text('Payment captured'), findsOneWidget);
      expect(rig.sent, hasLength(1));
      expect((rig.sent.single.payload['fields']! as Map)['amount_minor'], 4550);
      // No second Add while it shows "captured".
      expect(find.byKey(const Key('apple_ingest_add')), findsNothing);

      // The screen stays to offer the key; Done goes Home.
      expect(find.byKey(const Key('apple_ingest_key_offer')), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(rig.router.state.uri.path, Routes.appleIngest);
      await rig.tap(tester, 'apple_ingest_done');
      await tester.pump(const Duration(milliseconds: 500));
      expect(rig.router.state.uri.path, Routes.home);
      expect(rig.sent, hasLength(1));
      await rig.close(tester);
    });

    testWidgets("Don't add saves nothing and goes Home", (tester) async {
      final rig = _Rig();
      await rig.pump(tester);
      await rig.open(tester, _payment);
      await rig.tap(tester, 'apple_ingest_skip');
      await tester.pump(const Duration(milliseconds: 500));
      expect(rig.router.state.uri.path, Routes.home);
      expect(rig.sent, isEmpty);
      await rig.close(tester);
    });

    testWidgets("a key that is not this phone's asks too", (tester) async {
      final rig = _Rig();
      await rig.pump(tester);
      final key = await rig.key();
      await rig.open(tester, '$_payment&t=${key}x');
      expect(find.text('Add this payment?'), findsOneWidget);
      expect(rig.sent, isEmpty);
      await rig.open(tester, '$_payment&t=');
      expect(find.text('Add this payment?'), findsOneWidget);
      expect(rig.sent, isEmpty);
      await rig.close(tester);
    });

    testWidgets('with no key made yet, any key asks and none is made', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.pump(tester);
      await rig.open(tester, '$_payment&t=pls_guess');
      expect(find.text('Add this payment?'), findsOneWidget);
      expect(await rig.kv.read('ingest_token'), isNull);
      await rig.close(tester);
    });

    testWidgets('a bank text shows what Pulse reads from it', (tester) async {
      final rig = _Rig();
      await rig.pump(tester);
      await rig.open(tester, _bankText);
      expect(find.text('Add this bank text?'), findsOneWidget);
      expect(find.text('Text from MASHREQ'), findsOneWidget);
      expect(find.text('AED 12.00'), findsOneWidget);
      expect(find.text('•••• 0000'), findsOneWidget);
      expect(rig.sent, isEmpty);
      await rig.tap(tester, 'apple_ingest_add');
      expect(find.text('Bank text added'), findsOneWidget);
      expect(rig.sent, hasLength(1));
      expect(rig.sent.single.channel, IngestChannel.sms);
      await rig.close(tester);
    });

    testWidgets('a one-time code is refused without asking', (tester) async {
      final rig = _Rig();
      await rig.pump(tester);
      await rig.open(
        tester,
        'pulse://ingest?text='
        '${Uri.encodeQueryComponent('Your OTP is 123456. Do not share it.')}',
      );
      expect(find.text('Add this bank text?'), findsNothing);
      expect(find.text('Could not use that text'), findsOneWidget);
      expect(rig.sent, isEmpty);
      await rig.close(tester);
    });

    for (final dark in [false, true]) {
      testWidgets('fits at twice the text size (${dark ? 'dark' : 'light'})', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1080, 1920);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final rig = _Rig();
        await rig.pump(tester, textScale: 2);
        await rig.open(tester, _bankText);
        expect(find.text('Add this bank text?'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byKey(const Key('apple_ingest_skip')));
        await tester.pump();
        final add = tester.getSize(find.byKey(const Key('apple_ingest_add')));
        expect(add.height, greaterThanOrEqualTo(48));
        await rig.tap(tester, 'apple_ingest_add');
        expect(find.byKey(const Key('apple_ingest_key_offer')), findsOneWidget);
        final copy = tester.getSize(
          find.byKey(const Key('apple_ingest_copy_key')),
        );
        expect(copy.height, greaterThanOrEqualTo(48));
        expect(tester.takeException(), isNull);
        await rig.close(tester);
      });
    }

    testWidgets('screen readers hear the question and both buttons', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final rig = _Rig();
      await rig.pump(tester);
      await rig.open(tester, _payment);
      expect(find.bySemanticsLabel('Add this payment?'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Add payment')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp("^Don't add")), findsOneWidget);
      await rig.close(tester);
      semantics.dispose();
    });
  });

  testWidgets('after Add, the copied key makes the Shortcut save silently', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.pump(tester);
    await rig.open(tester, _payment);
    await rig.tap(tester, 'apple_ingest_add');
    await rig.tap(tester, 'apple_ingest_copy_key');
    expect(find.text('Key copied'), findsOneWidget);
    final suffix = rig.clipboard!;
    expect(suffix, ingestKeySuffix(await rig.key()));
    expect(suffix, startsWith('&t=pls_'));
    // Then straight to Shortcuts to paste it.
    await rig.tap(tester, 'apple_ingest_open_shortcuts');
    expect(rig.opened, [ShortcutDeepLinks.open]);

    // The person pastes it at the end of the Shortcut's link.
    await rig.open(tester, '$_payment$suffix');
    expect(find.byKey(const Key('apple_ingest_confirm')), findsNothing);
    expect(find.text('Payment captured'), findsOneWidget);
    // The same link opened again within minutes is the same payment, with
    // or without the key.
    expect(rig.sent, hasLength(2));
    expect(rig.sent[1].id, rig.sent[0].id);
    await rig.close(tester);
  });

  group('upgrade from build 4c9b43d', () {
    testWidgets('an old Shortcut with no key works with one tap, and a link '
        'opened just before the update is still one payment', (tester) async {
      // What 4c9b43d leaves behind: no link key (nothing made one), and the
      // no-ts link guard's record of the link it saved two minutes ago.
      final kv = MemoryKvStore();
      final before = DateTime.now().subtract(const Duration(minutes: 2));
      await kv.write(
        'ingest.noTsLinks',
        jsonEncode({
          'amount=45.50&card=Visa 4821&merchant=Starbucks':
              before.millisecondsSinceEpoch,
        }),
      );
      final rig = _Rig(kv: kv);
      await rig.pump(tester);
      await rig.open(tester, _payment);
      expect(find.text('Add this payment?'), findsOneWidget);
      expect(rig.sent, isEmpty);
      await rig.tap(tester, 'apple_ingest_add');
      expect(rig.sent, hasLength(1));
      final first = ShortcutTransaction.tryParse(
        Uri.parse(_payment),
        now: DateTime.fromMillisecondsSinceEpoch(before.millisecondsSinceEpoch),
      )!;
      expect(rig.sent.single.id, first.externalId);
      expect(await kv.read('ingest_token'), isNull, reason: 'Add makes no key');
      await rig.close(tester);
    });
  });

  testWidgets('invalid link shows an error instead of asking or queueing', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.pump(tester);
    await rig.open(tester, 'pulse://ingest?merchant=Nothing');
    expect(find.text('Could not read that payment'), findsOneWidget);
    expect(find.text('Add this payment?'), findsNothing);
    expect(rig.sent, isEmpty);
    await rig.close(tester);
  });

  group('Android opens only the link hosts on its list', () {
    testWidgets('an ingest link goes Home and saves nothing', (tester) async {
      final rig = _Rig();
      await rig.pump(tester, platform: TargetPlatform.android);
      final key = await rig.key();
      await rig.open(tester, '$_payment${ingestKeySuffix(key)}');
      expect(rig.router.state.uri.path, Routes.home);
      expect(find.text('Add this payment?'), findsNothing);
      expect(rig.sent, isEmpty);
      await rig.open(tester, 'pulse://setup-test?source=wallet&result=ok');
      expect(rig.router.state.uri.path, Routes.home);
      await rig.close(tester);
    });

    test('the list is exactly the hosts in the Android manifest', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      final hosts = {
        for (final m in RegExp(
          r'android:scheme="pulse"\s+android:host="([^"]+)"',
        ).allMatches(manifest))
          m.group(1)!,
      };
      expect(hosts, isNotEmpty);
      expect(hosts, androidLinkHosts);
    });

    test('host check is per platform', () {
      final ingest = Uri.parse(_payment);
      expect(linkHostAllowed(ingest, TargetPlatform.iOS), isTrue);
      expect(linkHostAllowed(ingest, TargetPlatform.android), isFalse);
      expect(
        linkHostAllowed(Uri.parse('pulse://voice'), TargetPlatform.android),
        isFalse,
      );
      expect(
        linkHostAllowed(
          Uri.parse('pulse://login-callback?code=x'),
          TargetPlatform.android,
        ),
        isTrue,
      );
      expect(
        linkHostAllowed(Uri.parse('pulse://Review'), TargetPlatform.android),
        isTrue,
      );
    });

    testWidgets('listed hosts still open', (tester) async {
      final rig = _Rig();
      await rig.pump(tester, platform: TargetPlatform.android);
      await rig.open(tester, 'pulse://which-card?merchant=Carrefour');
      expect(rig.router.state.uri.path, Routes.whichCard);
      await rig.open(tester, 'pulse://review');
      expect(rig.router.state.uri.path, Routes.review);
      await rig.close(tester);
    });
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('a link in another scheme goes Home (${platform.name})', (
      tester,
    ) async {
      final rig = _Rig();
      await rig.pump(tester, platform: platform);
      await rig.open(
        tester,
        'https://example.com${Routes.appleIngest}?amount=45.50&merchant=Shop',
      );
      expect(rig.router.state.uri.path, Routes.home);
      expect(find.text('Add this payment?'), findsNothing);
      await rig.open(tester, 'other://ingest?amount=45.50&merchant=Shop');
      expect(rig.router.state.uri.path, Routes.home);
      expect(rig.sent, isEmpty);
      await rig.close(tester);
    });
  }

  testWidgets('a second link while the question is up starts afresh', (
    tester,
  ) async {
    final rig = _Rig();
    await rig.pump(tester);
    await rig.open(tester, _payment);
    expect(find.text('Starbucks'), findsOneWidget);
    await rig.open(
      tester,
      'pulse://ingest?amount=12&merchant=Carrefour&card=Visa%201111',
    );
    expect(find.text('Add this payment?'), findsOneWidget);
    expect(find.text('Carrefour'), findsOneWidget);
    expect(find.text('Starbucks'), findsNothing);
    await rig.tap(tester, 'apple_ingest_add');
    expect(rig.sent, hasLength(1));
    expect((rig.sent.single.payload['fields']! as Map)['amount_minor'], 1200);
    await rig.close(tester);
  });

  group('link key', () {
    test('compares equal keys as equal and any other as different', () {
      expect(constantTimeEquals('pls_abc', 'pls_abc'), isTrue);
      expect(constantTimeEquals('pls_abc', 'pls_abd'), isFalse);
      expect(constantTimeEquals('pls_ab', 'pls_abc'), isFalse);
      expect(constantTimeEquals('', 'pls_abc'), isFalse);
      expect(constantTimeEquals('pls_abc ', 'pls_abc'), isFalse);
    });

    test('check: missing, other or matches, and never makes a key', () async {
      final kv = MemoryKvStore();
      final store = IngestTokenStore(kv);
      expect(await store.check(null), IngestLinkKey.missing);
      expect(await store.check('  '), IngestLinkKey.missing);
      expect(await store.check('pls_guess'), IngestLinkKey.other);
      expect(await kv.read('ingest_token'), isNull);

      final key = await store.token();
      expect(await store.check(key), IngestLinkKey.matches);
      expect(await store.check(' $key '), IngestLinkKey.matches);
      expect(await store.check('${key}x'), IngestLinkKey.other);
      expect(await store.check(key.toUpperCase()), IngestLinkKey.other);

      // A replaced key turns the old one away.
      final fresh = await store.rotate();
      expect(fresh, isNot(key));
      expect(await store.check(key), IngestLinkKey.other);
      expect(await store.check(fresh), IngestLinkKey.matches);
    });

    test('the key is never one of a payment\'s fields', () {
      expect(withoutIngestKey({'amount': '1', 'merchant': 'A', 't': 'pls_x'}), {
        'amount': '1',
        'merchant': 'A',
      });
      expect(ingestKeySuffix('a b&c'), '&t=a+b%26c');
      final u = Uri.parse('$_payment${ingestKeySuffix('a b&c')}');
      expect(u.queryParameters[ingestKeyParam], 'a b&c');
    });
  });

  testWidgets(
    'Apple Pay setup shows the guided steps and waits for a payment',
    (tester) async {
      PulseTheme.useGoogleFonts = false;
      tester.view.physicalSize = const Size(1170, 3200);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final session = SessionController(
        onboarded: true,
        signedIn: true,
        connected: true,
      );
      final router = buildRouter(
        session: session,
        analytics: NoopAnalytics(),
        initialLocation: Routes.applePaySetup,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [kvStoreProvider.overrideWithValue(MemoryKvStore())],
          child: MaterialApp.router(
            theme: PulseTheme.dark,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('0 of 3 working'), findsOneWidget);
      expect(find.text('Apple Pay and Wallet cards'), findsOneWidget);
      expect(find.text('Guide me step by step'), findsOneWidget);
      expect(find.text('Ask after shopping apps'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      session.dispose();
    },
  );
}
