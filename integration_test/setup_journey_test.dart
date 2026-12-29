import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/data/local/catalog_service.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/tour/tour_progress.dart';
import 'package:pulse/features/voice/voice_recognizer.dart';

/// The first-run setup walked on an iPhone simulator, slowly enough to watch,
/// while .github/workflows/setup-journey-video.yml records the screen. Real
/// screens over a fresh on-device database with the bundled card catalog.
/// The simulator has no microphone, so the voice step uses a stand-in that
/// "hears" one sentence; everything after the microphone is the real app.
/// The Wallet and bank-text automations live in Apple's Shortcuts app, which
/// a test cannot drive: the guide is opened and shown, then skipped.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('first-run setup, start to Home', (tester) async {
    final db = PulseDatabase(NativeDatabase.memory());
    await CatalogService(
      db: db,
      bundled: () => rootBundle.loadString('assets/catalog/cards.json'),
    ).loadBundled();
    final mic = FakeVoiceRecognizer();
    final session = SessionController(
      onboarded: true,
      requireSignIn: false,
      store: MemoryKvStore(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tourKvProvider.overrideWithValue(
            MemoryKvStore()..data['tour.seen'] = '1',
          ),
          analyticsProvider.overrideWithValue(NoopAnalytics()),
          sessionProvider.overrideWith((ref) => session),
          databaseHolderProvider.overrideWith(() => DatabaseHolder(db, db)),
          voiceRecognizerProvider.overrideWithValue(mic),
        ],
        child: const PulseApp(initialLocation: '/connect'),
      ),
    );

    // The real app never goes idle, so pump real time.
    Future<void> wait([double seconds = 1.5]) async {
      final end = DateTime.now().add(
        Duration(milliseconds: (seconds * 1000).round()),
      );
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(Finder f, [double after = 1.8]) async {
      await tester.ensureVisible(f);
      await wait(0.4);
      await tester.tap(f);
      await wait(after);
    }

    Finder key(String k) => find.byKey(Key(k));

    await wait(3);
    // The country first (#725): it sets the currency.
    await tap(key('setup-country-AE'), 0.8);
    await tap(key('setup-country-next'), 2);
    expect(find.text('Set up Pulse'), findsOneWidget);

    // 1. Past months first (#426): statement, Gmail, or start fresh.
    await tap(key('setup-next'), 2.5);
    await tap(key('setup-start-fresh'), 2);

    // 2. Cards.
    await tap(key('setup-next'), 2.5);
    final tiles = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('setup-card-') &&
          w.key != const Key('setup-card-search'),
    );
    await tap(tiles.first, 0.8);
    await tap(tiles.at(1), 0.8);
    await tap(key('setup-cards-next'), 2.5);
    // The day each bill is due, which can wait.
    await tap(key('due_days_skip'), 2);
    // The plain bill-reminder question; the phone's prompt only after Yes.
    await tap(key('reminders-no'), 2);

    // 3. Salary, money in the bank now, and the day it last came in.
    await tap(key('setup-next'), 2);
    await tester.enterText(key('setup-money-salary'), '15000');
    await wait(0.8);
    await tester.enterText(key('setup-money-balance'), '6000');
    await wait(0.8);
    // The calendar sits below the fold: scroll down to it like a person.
    FocusManager.instance.primaryFocus?.unfocus();
    await wait(0.6);
    await tester.scrollUntilVisible(
      key('setup-money-calendar'),
      250,
      scrollable: find
          .ancestor(
            of: key('setup-money-salary'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await wait(0.8);
    await tap(find.byTooltip('Previous month'), 1.2);
    // The month that slid away stays built beside it: tap the 25 on screen.
    await tap(
      find
          .descendant(
            of: key('setup-money-calendar'),
            matching: find.text('25'),
          )
          .hitTestable()
          .first,
      2,
    );
    await tap(key('setup-money-save'), 3);

    // 4. Build my budget opens by itself, with the salary filled in.
    await tap(key('setup_apply'), 3);

    // 5. Apple Pay taps: the step-by-step guide, shown then skipped here.
    await tap(key('setup-next'), 2.5);
    await tap(key('guide_close'));
    await tap(key('setup-skip'));

    // 6. Bank texts: the same, for the Message automation.
    await tap(key('setup-next'), 2.5);
    await tap(key('guide_close'));
    await tap(key('setup-skip'));

    // 7. Voice last; cards exist, so one tap picks the card.
    await tap(key('setup-next'));
    await tap(key('setup-voice-try'), 1.5);
    mic.say('50 at carrefour');
    await wait(2.5);
    // Cards were added earlier, so voice asks which one paid; tap the
    // best card, shown first.
    expect(find.byKey(const Key('voice_ask_card')), findsOneWidget);
    final chip = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('voice_card_') &&
          w.key != const Key('voice_card_cash') &&
          w.key != const Key('voice_card_chip'),
    );
    await tap(chip.first, 4.5);
    expect(find.text('Voice logging works'), findsOneWidget);
    await tap(key('setup-voice-done'));

    await tap(key('setup-finish'), 4);
    expect(session.connected, isTrue);
    expect(find.text('Safe pace per day'), findsOneWidget);
    // First Home visit: Home's short walkthrough runs once (Add and Ask hide
    // under its dim layer). Step through it as a person would.
    var steps = 0;
    for (var quiet = 0; quiet < 4 && steps < 10;) {
      await wait(0.6);
      if (find.byKey(const Key('coach_next')).evaluate().isEmpty) {
        quiet++;
        continue;
      }
      quiet = 0;
      steps++;
      await tap(find.byKey(const Key('coach_next')), 1.2);
    }
    debugPrint('JOURNEY home_walkthrough_steps=$steps');
    // A new person can log cash straight away: Add, Ask and the mic show.
    // On screen and tappable, not just built (they slide away when hidden).
    expect(find.byKey(const Key('quick_add')).hitTestable(), findsOneWidget);
    await tap(find.byKey(const Key('quick_add')), 1);
    expect(find.byKey(const Key('quick_voice')).hitTestable(), findsOneWidget);
    await wait(3);
  });
}
