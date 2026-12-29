import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/capture_platform.dart';
import 'package:pulse/capture/capture_source.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/currency/home_currency.dart';
import 'package:pulse/core/engine/country_support.dart';
import 'package:pulse/core/engine/institutions.dart';
import 'package:pulse/core/engine/types.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/core/widgets/currency_prefix.dart';
import 'package:pulse/data/home_currency_providers.dart';
import 'package:pulse/data/local/ingest_pipeline.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/setup_prefill.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/capture/capture_guide_screen.dart'
    show guideDoneKey;
import 'package:pulse/features/onboarding/setup_steps.dart';
import 'package:pulse/features/settings/home_currency_picker.dart';

import '../../flows/flow_harness.dart' show dubai;
import '../../qa/harness.dart';

class _Android extends UnsupportedCapturePlatform {
  const _Android(this.now);
  final CaptureStatus now;
  @override
  bool get supported => true;
  @override
  Future<CaptureStatus> status() async => now;
}

const _smsOn = CaptureStatus(supported: true, smsReceive: true, smsRead: true);

/// Country first at setup, and "Bank texts" done only by a text (#725).
/// Synthetic only.
void main() {
  const key = HomeCurrencyController.storageKey;

  Future<QaApp> launch(
    WidgetTester tester, {
    MemoryKvStore? kv,
    String location = '/connect',
    HomeCurrency suggestion = HomeCurrency.aed,
    bool askCountry = true,
    bool iphone = false,
    CaptureStatus status = const CaptureStatus(supported: true),
    double scale = 1,
    bool dark = false,
    Size size = const Size(1170, 3600),
  }) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 7, 19);
    addTearDown(() => AppClock.source = prev);
    return launchApp(
      tester,
      data: QaData.empty,
      location: location,
      textScale: scale,
      dark: dark,
      size: size,
      askCountry: askCountry,
      session: location == '/connect'
          ? SessionController(
              onboarded: true,
              requireSignIn: false,
              store: MemoryKvStore(),
            )
          : null,
      overrides: [
        kvStoreProvider.overrideWithValue(kv ?? MemoryKvStore()),
        homeCurrencySuggestionProvider.overrideWithValue(suggestion),
        detectedSalaryProvider.overrideWith((ref) async => null),
        iosCaptureProvider.overrideWithValue(iphone),
        capturePlatformProvider.overrideWithValue(_Android(status)),
      ],
    );
  }

  Future<void> tapKey(QaApp app, String k, {int settle = 8}) async {
    final f = find.byKey(Key(k));
    await app.tester.ensureVisible(f);
    await app.settle(2);
    await app.tester.tap(f);
    await app.settle(settle);
  }

  String line(WidgetTester t, String k) =>
      t.widget<Text>(find.byKey(Key('setup-reads-$k'))).data!;

  Future<void> text(QaApp app, String sender, String body) async {
    await app.real(
      () => app.container
          .read(ingestPipelineProvider)!
          .ingest(
            IngestInput(
              channel: TxnSource.sms,
              sender: sender,
              rawText: body,
              receivedAt: dubai(2026, 12, 7, 18),
            ),
          ),
    );
    app.container
      ..invalidate(transactionsProvider)
      ..invalidate(setupProgressProvider);
    await app.settle(8);
  }

  group('country first', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('India: rupees, what is read there, at $scale', (
        tester,
      ) async {
        final kv = MemoryKvStore();
        final app = await launch(
          tester,
          kv: kv,
          scale: scale,
          dark: scale == 2,
          size: const Size(375 * 3, 667 * 3),
        );
        await qaGuard(app, () async {
          expect(find.text('Where is your main bank?'), findsOneWidget);
          expect(find.byKey(const Key('setup-next')), findsNothing);
          await tester.ensureVisible(find.byKey(const Key('setup-country-IN')));
          await tapKey(app, 'setup-country-IN');
          await tester.dragUntilVisible(
            find.byKey(const Key('setup-reads-typed')),
            find.byKey(const Key('setup-country-list')),
            const Offset(0, -120),
          );
          expect(line(tester, 'texts'), startsWith("No Indian bank's texts"));
          expect(line(tester, 'cards'), startsWith('No Indian card yet'));
          expect(line(tester, 'typed'), 'Payments you type or say, in ₹.');
          await tapKey(app, 'setup-country-next', settle: 10);
          expect(kv.data[key], 'INR');
          expect(app.container.read(homeCurrencyProvider), HomeCurrency.inr);
          expect(find.byKey(const Key('setup-next')), findsOneWidget);
          expect(app.errors.drain(), isEmpty);
        });
        await shutDown(tester);
      });
    }

    testWidgets('India never lands on a dirham budget, salary step skipped', (
      tester,
    ) async {
      final app = await launch(tester);
      await qaGuard(app, () async {
        await tapKey(app, 'setup-country-IN');
        await tapKey(app, 'setup-country-next', settle: 10);
        // The list says what cannot work there yet, before the step is tried.
        expect(
          find.textContaining('does not read any Indian bank'),
          findsOneWidget,
        );
        expect(find.textContaining('No Indian card is on'), findsOneWidget);
        expect(find.textContaining('add your bank emails'), findsNothing);
        await tapKey(app, 'setup-step-budget', settle: 10);
        final shown = [
          for (final p in tester.widgetList<CurrencyPrefix>(
            find.byType(CurrencyPrefix),
          ))
            p.currency,
        ];
        expect(shown, isNotEmpty);
        expect(shown, everyElement('₹'));
        expect(app.visibleText.where((t) => t.contains('AED')), isEmpty);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('a phone on India time starts on India', (tester) async {
      final kv = MemoryKvStore();
      final app = await launch(tester, kv: kv, suggestion: HomeCurrency.inr);
      await qaGuard(app, () async {
        await tapKey(app, 'setup-country-next', settle: 10);
        expect(kv.data[key], 'INR');
      });
      await shutDown(tester);
    });

    testWidgets('the UAE: dirhams, and real counts from the lists', (
      tester,
    ) async {
      final kv = MemoryKvStore();
      final app = await launch(tester, kv: kv);
      await qaGuard(app, () async {
        final cards = await app.real(
          () => app.container.read(catalogCurrenciesProvider.future),
        );
        expect(line(tester, 'texts'), startsWith('Texts from Emirates NBD'));
        expect(line(tester, 'cards'), startsWith('${cards!.length} UAE cards'));
        await tapKey(app, 'setup-country-next', settle: 10);
        expect(kv.data[key], 'AED');
        expect(find.byKey(const Key('setup-next')), findsOneWidget);
        expect(find.textContaining('Indian'), findsNothing);
      });
      await shutDown(tester);
    });

    testWidgets('someone who picked already is not asked', (tester) async {
      final kv = MemoryKvStore();
      await kv.write(key, 'AED');
      final app = await launch(tester, kv: kv);
      await qaGuard(app, () async {
        expect(find.byKey(const Key('setup-country-title')), findsNothing);
        expect(find.byKey(const Key('setup-next')), findsOneWidget);
      });
      await shutDown(tester);
    });

    testWidgets('someone set up before the question existed is not asked', (
      tester,
    ) async {
      final app = await launch(tester, location: '/setup');
      await qaGuard(app, () async {
        expect(find.byKey(const Key('setup-country-title')), findsNothing);
        expect(find.byKey(const Key('setup-title')), findsOneWidget);
      });
      await shutDown(tester);
    });
  });

  group('what is read is counted from the lists', () {
    test('an Indian bank added to the list changes the words', () {
      final with1 = InstitutionRegistry(const [
        Institution(key: 'a', name: 'UAE One', smsSenders: ['ONE']),
        Institution(
          key: 'b',
          name: 'India Two',
          smsSenders: ['TWOBNK'],
          country: indiaCode,
        ),
        Institution(key: 'c', name: 'India No Texts', country: indiaCode),
      ]);
      final india = countrySupport(
        indiaCode,
        registry: with1,
        cardCurrencies: ['AED', 'INR', 'inr'],
      );
      expect(india.textBanks, ['India Two']);
      expect(india.cards, 2);
      expect(unsupportedNote(SetupStep.bankTexts, india), isNull);
      expect(unsupportedNote(SetupStep.cards, india), isNull);
      expect(countrySupport(uaeCode, registry: with1).textBanks, ['UAE One']);
    });

    test('no bank on the list is Indian without saying so', () {
      final indian = RegExp(
        r'HDFC|ICICI|State Bank|\bSBI\b|Axis|Kotak|Baroda|IndusInd|India',
        caseSensitive: false,
      );
      for (final i in institutions.all) {
        if (indian.hasMatch(i.name)) {
          expect(i.country, indiaCode, reason: i.name);
        }
      }
    });

    test('with no card list, nothing is said about cards', () {
      final s = countrySupport(indiaCode);
      expect(s.cards, isNull);
      expect(unsupportedNote(SetupStep.cards, s), isNull);
    });
  });

  group('bank texts', () {
    const bought =
        'Purchase of AED 40.00 with Credit Card ending 1234 at TEST SHOP, '
        'DUBAI. Avl Cr. Limit is AED 5,000.00';
    const odd =
        'Dear customer, your a/c XX9912 txn INR 1,240.00 ref 88123 noted by '
        'branch desk';

    Finder stepText(String t) => find.descendant(
      of: find.byKey(const Key('setup-step-bankTexts')),
      matching: find.textContaining(t),
    );

    testWidgets('Android: allowed but nothing read is not Done', (
      tester,
    ) async {
      final app = await launch(tester, askCountry: false, status: _smsOn);
      await qaGuard(app, () async {
        expect(stepText('Done'), findsNothing);
        expect(stepText('No bank text read yet'), findsOneWidget);
        await text(app, 'EmiratesNBD', bought);
        expect(stepText('Done'), findsOneWidget);
        expect(app.errors.drain(), isEmpty);
      });
      await shutDown(tester);
    });

    testWidgets('a bank text it could not read names its sender', (
      tester,
    ) async {
      final app = await launch(tester, askCountry: false, status: _smsOn);
      await qaGuard(app, () async {
        await text(app, 'AX-TESTBK', odd);
        expect(stepText('Done'), findsNothing);
        expect(
          stepText('A text from AX-TESTBK came in, but Pulse could not read'),
          findsOneWidget,
        );
      });
      await shutDown(tester);
    });

    testWidgets('iPhone: a finished guide waits for a real text', (
      tester,
    ) async {
      final kv = MemoryKvStore();
      await kv.write(
        guideDoneKey(CaptureSource.bankSms),
        '2026-12-07T15:00:00Z',
      );
      await kv.write(
        CaptureSource.bankSms.setupTestKey,
        '2026-12-07T15:00:00Z',
      );
      final app = await launch(tester, kv: kv, askCountry: false, iphone: true);
      await qaGuard(app, () async {
        expect(stepText('Done'), findsNothing);
        expect(stepText('No bank text read yet'), findsOneWidget);
        await text(app, 'EmiratesNBD', bought);
        expect(stepText('Done'), findsOneWidget);
      });
      await shutDown(tester);
    });

    testWidgets('no access is still a step to do', (tester) async {
      final app = await launch(tester, askCountry: false);
      await qaGuard(app, () async {
        expect(stepText('Done'), findsNothing);
        expect(stepText('No bank text'), findsNothing);
        expect(stepText('Bank alerts log themselves'), findsOneWidget);
      });
      await shutDown(tester);
    });

    testWidgets('Home does not bring the setup card back for a wait', (
      tester,
    ) async {
      final kv = MemoryKvStore();
      await kv.write(setupSkippedKey, 'history,cards,salary,budget,voice');
      final app = await launch(
        tester,
        kv: kv,
        location: '/home',
        askCountry: false,
        status: _smsOn,
      );
      await qaGuard(app, () async {
        final p = await app.real(
          () => app.container.read(setupProgressProvider.future),
        );
        expect(p.stateOf(SetupStep.bankTexts), SetupState.waiting);
        expect(p.complete, isTrue);
        expect(find.byKey(const Key('home-setup-card')), findsNothing);
      });
      await shutDown(tester);
    });

    test('a wait is not done, and its line is true for what is on', () {
      expect(
        bankTextsWaitingLine(iphone: false, textsOn: false, unread: false),
        'Wallet alerts are on. Bank texts are still off.',
      );
      expect(
        bankTextsWaitingLine(iphone: false, textsOn: true, unread: true),
        'A bank text came in, but Pulse could not read it.',
      );
      const p = SetupProgress([
        SetupItem(SetupStep.bankTexts, SetupState.waiting),
      ]);
      expect(p.doneCount, 0);
      expect(p.complete, isTrue);
    });
  });
}
