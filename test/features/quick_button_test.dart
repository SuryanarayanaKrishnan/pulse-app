import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/app.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';
import 'package:pulse/features/assistant/quick_button.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach_progress.dart';
import 'package:pulse/features/tour/tour_progress.dart';

/// Split-pill floating button (#302): 1-tap favourite, 2-tap others,
/// coach once, long-press customise, suggestion threshold, semantics.
void main() {
  setUp(() {
    PulseTheme.useGoogleFonts = false;
    quickButtonPersist = false;
    quickButtonState.value = const QuickButtonState(
      loaded: true,
      coachSeen: true,
    );
    quickMenuOpen.value = false;
  });
  tearDown(() {
    quickButtonPersist = true;
    quickButtonState.value = const QuickButtonState();
    quickMenuOpen.value = false;
  });

  Widget host({
    ValueChanged<QuickShortcut>? onAction,
    Listenable? collapse,
    bool dark = false,
    bool demo = false,
  }) => MaterialApp(
    theme: dark ? PulseTheme.dark : PulseTheme.light,
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomRight,
        child: QuickActionButtons(
          onAction: onAction,
          collapse: collapse,
          demo: demo,
        ),
      ),
    ),
  );

  group('suggestion threshold (pure)', () {
    QuickButtonState withCounts(Map<QuickShortcut, int> counts) =>
        QuickButtonState(loaded: true, coachSeen: true, counts: counts);

    test('under 5 uses: never suggests', () {
      expect(
        quickButtonSuggestion(withCounts({QuickShortcut.type: 4})),
        isNull,
      );
    });

    test('5 uses at 60%: no clear favourite, no suggestion', () {
      expect(
        quickButtonSuggestion(
          withCounts({QuickShortcut.type: 3, QuickShortcut.say: 2}),
        ),
        isNull,
      );
    });

    test('5+ uses at >=70% on another action: suggests it', () {
      expect(
        quickButtonSuggestion(
          withCounts({QuickShortcut.type: 7, QuickShortcut.say: 3}),
        ),
        QuickShortcut.type,
      );
      expect(
        quickButtonSuggestion(withCounts({QuickShortcut.ask: 5})),
        QuickShortcut.ask,
      );
    });

    test('favourite already the shortcut: nothing to suggest', () {
      expect(quickButtonSuggestion(withCounts({QuickShortcut.say: 9})), isNull);
    });

    test('explicit choice always wins; dismissed stays dismissed', () {
      final counts = {QuickShortcut.type: 9};
      expect(
        quickButtonSuggestion(withCounts(counts).copyWith(explicit: true)),
        isNull,
      );
      expect(
        quickButtonSuggestion(
          withCounts(counts).copyWith(suggestionDismissed: QuickShortcut.type),
        ),
        isNull,
      );
    });
  });

  testWidgets('default main segment is Say it and acts in 1 tap', (t) async {
    final actions = <QuickShortcut>[];
    await t.pumpWidget(host(onAction: actions.add));
    expect(find.text('Say it'), findsOneWidget);
    expect(find.byKey(const Key('quick_voice')), findsNothing);

    await t.tap(find.byKey(const Key('quick_shortcut')));
    await t.pump();
    expect(actions, [QuickShortcut.say], reason: '1 tap, no menu first');
    expect(quickButtonState.value.counts[QuickShortcut.say], 1);
  });

  testWidgets('chevron reveals Ask/Type/Say; others cost 2 taps', (t) async {
    await t.pumpWidget(host(onAction: (_) {}));
    await t.tap(find.byKey(const Key('quick_add')));
    await t.pumpAndSettle();
    for (final key in ['assistant_button', 'quick_voice', 'quick_add_manual']) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    // Second chevron tap closes again.
    await t.tap(find.byKey(const Key('quick_add')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('quick_voice')), findsNothing);
  });

  testWidgets('Ask each time: main segment opens the choices', (t) async {
    quickButtonState.value = const QuickButtonState(
      loaded: true,
      coachSeen: true,
      shortcut: QuickShortcut.askEachTime,
      explicit: true,
    );
    final actions = <QuickShortcut>[];
    await t.pumpWidget(host(onAction: actions.add));
    expect(find.text('Add'), findsOneWidget);
    await t.tap(find.byKey(const Key('quick_shortcut')));
    await t.pumpAndSettle();
    expect(actions, isEmpty);
    expect(find.byKey(const Key('assistant_button')), findsOneWidget);
  });

  testWidgets('coach shows once, X dismisses, replay brings it back', (
    t,
  ) async {
    quickButtonState.value = const QuickButtonState(loaded: true);
    await t.pumpWidget(host());
    expect(find.byKey(const Key('quick_coach')), findsOneWidget);
    expect(find.text('Tap Say it to log by voice.'), findsOneWidget);
    // Compact: the card floats over the page, so it stays a strip
    // (116 in Ahem test metrics; the old two-sentence copy was ~170).
    expect(
      t.getSize(find.byKey(const Key('quick_coach'))).height,
      lessThanOrEqualTo(120),
      reason: 'coach size ${t.getSize(find.byKey(const Key('quick_coach')))}',
    );
    expect(
      find.text('The arrow has Ask Pulse, Scan and Type it.'),
      findsOneWidget,
    );

    await t.tap(find.byKey(const Key('quick_coach_dismiss')));
    await t.pump();
    expect(find.byKey(const Key('quick_coach')), findsNothing);
    expect(quickButtonState.value.coachSeen, isTrue);

    // Settings > Quick button replay.
    replayQuickCoach();
    await t.pump();
    expect(find.byKey(const Key('quick_coach')), findsOneWidget);
  });

  testWidgets('using the chevron dismisses the coach for good', (t) async {
    quickButtonState.value = const QuickButtonState(loaded: true);
    await t.pumpWidget(host());
    expect(find.byKey(const Key('quick_coach')), findsOneWidget);
    await t.tap(find.byKey(const Key('quick_add')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('quick_coach')), findsNothing);
    expect(quickButtonState.value.coachSeen, isTrue);
    await t.tap(find.byKey(const Key('quick_add')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('quick_coach')), findsNothing);
  });

  testWidgets('coach never shows before storage loads', (t) async {
    quickButtonState.value = const QuickButtonState();
    await t.pumpWidget(host());
    expect(find.byKey(const Key('quick_coach')), findsNothing);
  });

  testWidgets('long-press either segment customises the shortcut', (t) async {
    await t.pumpWidget(host(onAction: (_) {}));
    await t.longPress(find.byKey(const Key('quick_shortcut')));
    await t.pumpAndSettle();
    expect(find.text('Quick button shortcut'), findsOneWidget);
    expect(
      find.byKey(const Key('quick_shortcut_option_askEachTime')),
      findsOneWidget,
    );

    await t.tap(find.byKey(const Key('quick_shortcut_option_type')));
    await t.pumpAndSettle();
    expect(quickButtonState.value.shortcut, QuickShortcut.type);
    expect(quickButtonState.value.explicit, isTrue);
    expect(find.text('Type it'), findsOneWidget, reason: 'main segment');

    // The chevron long-presses too.
    await t.longPress(find.byKey(const Key('quick_add')));
    await t.pumpAndSettle();
    expect(find.text('Quick button shortcut'), findsOneWidget);
    await t.tap(find.byKey(const Key('quick_shortcut_option_ask')));
    await t.pumpAndSettle();
    expect(find.text('Ask Pulse'), findsOneWidget);
  });

  testWidgets('suggestion prompt: accept makes it explicit', (t) async {
    quickButtonState.value = const QuickButtonState(
      loaded: true,
      coachSeen: true,
      counts: {QuickShortcut.type: 8, QuickShortcut.say: 2},
    );
    await t.pumpWidget(host(onAction: (_) {}));
    expect(find.byKey(const Key('quick_suggestion')), findsOneWidget);
    expect(find.text('Make Type it your 1-tap shortcut?'), findsOneWidget);
    // Not silently applied before the tap.
    expect(quickButtonState.value.shortcut, QuickShortcut.say);

    await t.tap(find.byKey(const Key('quick_suggestion_accept')));
    await t.pump();
    expect(quickButtonState.value.shortcut, QuickShortcut.type);
    expect(quickButtonState.value.explicit, isTrue);
    expect(find.byKey(const Key('quick_suggestion')), findsNothing);
  });

  testWidgets('suggestion prompt: dismiss never re-offers that action', (
    t,
  ) async {
    quickButtonState.value = const QuickButtonState(
      loaded: true,
      coachSeen: true,
      counts: {QuickShortcut.ask: 9, QuickShortcut.say: 1},
    );
    await t.pumpWidget(host(onAction: (_) {}));
    await t.tap(find.byKey(const Key('quick_suggestion_dismiss')));
    await t.pump();
    expect(find.byKey(const Key('quick_suggestion')), findsNothing);
    expect(quickButtonState.value.shortcut, QuickShortcut.say);
    expect(
      quickButtonSuggestion(quickButtonState.value),
      isNull,
      reason: 'dismissed suggestion stays dismissed',
    );
  });

  testWidgets('semantics: two buttons, named, custom action present', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(host(onAction: (_) {}));
    expect(
      find.bySemanticsLabel('Say it, log a payment by voice'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        'More quick actions: Scan, Type it, Say it and Ask Pulse',
      ),
      findsOneWidget,
    );
    final node = t.getSemantics(
      find.bySemanticsLabel('Say it, log a payment by voice'),
    );
    expect(
      node.getSemanticsData().customSemanticsActionIds,
      isNotEmpty,
      reason: 'Change quick-button shortcut custom action',
    );
    handle.dispose();
  });

  testWidgets('targets: pill 56 tall, chevron at least 48 wide', (t) async {
    await t.pumpWidget(host(onAction: (_) {}));
    final main = t.getSize(find.byKey(const Key('quick_shortcut')));
    final chevron = t.getSize(find.byKey(const Key('quick_add')));
    expect(main.height, 56);
    expect(chevron.height, 56);
    expect(chevron.width, greaterThanOrEqualTo(48));
    expect(main.width, greaterThanOrEqualTo(48));
  });

  testWidgets('scroll collapse closes the choices', (t) async {
    final collapse = ValueNotifier<bool>(false);
    await t.pumpWidget(host(onAction: (_) {}, collapse: collapse));
    await t.tap(find.byKey(const Key('quick_add')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('quick_voice')), findsOneWidget);
    collapse.value = true;
    await t.pumpAndSettle();
    expect(
      find.byKey(const Key('quick_voice')),
      findsNothing,
      reason: 'hide-on-scroll closes the menu (veil/slide in AssistantButton)',
    );
  });

  testWidgets('dark mode renders the pill and coach', (t) async {
    quickButtonState.value = const QuickButtonState(loaded: true);
    await t.pumpWidget(host(dark: true));
    expect(find.byKey(const Key('quick_shortcut')), findsOneWidget);
    expect(find.byKey(const Key('quick_coach')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  group('tip wording follows the shortcut (#666)', () {
    const expected = {
      QuickShortcut.say: (
        'Tap Say it to log by voice.',
        'The arrow has Ask Pulse, Scan and Type it.',
      ),
      QuickShortcut.type: (
        'Tap Type it to log by hand.',
        'The arrow has Ask Pulse, Scan and Say it.',
      ),
      QuickShortcut.scan: (
        'Tap Scan to read a receipt.',
        'The arrow has Ask Pulse, Say it and Type it.',
      ),
      QuickShortcut.ask: (
        'Tap Ask Pulse to ask about money.',
        'The arrow has Scan, Say it and Type it.',
      ),
      QuickShortcut.askEachTime: (
        'Tap Add to see every choice.',
        'Ask Pulse, Scan, Say it or Type it.',
      ),
    };

    test('every shortcut has its own words', () {
      expect(expected.keys, unorderedEquals(QuickShortcut.values));
      for (final e in expected.entries) {
        expect(quickTipTitle(e.key), e.value.$1, reason: e.key.name);
        expect(quickTipMore(e.key), e.value.$2, reason: e.key.name);
      }
    });

    for (final e in expected.entries) {
      testWidgets('${e.key.name}: the card says what the pill does', (t) async {
        quickButtonState.value = QuickButtonState(
          loaded: true,
          shortcut: e.key,
          explicit: true,
        );
        await t.pumpWidget(host(onAction: (_) {}));
        expect(find.byKey(const Key('quick_coach')), findsOneWidget);
        expect(find.text(e.value.$1), findsOneWidget);
        expect(find.text(e.value.$2), findsOneWidget);
        // The caption the tip names is the one on the pill.
        expect(
          find.descendant(
            of: find.byKey(const Key('quick_shortcut')),
            matching: find.text(e.key.caption),
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('the arrow line names the real menu, in its order', (t) async {
      await t.pumpWidget(host(onAction: (_) {}));
      // Each menu button, top to bottom: tap it and see which action it
      // counts as, and what it is labelled.
      const keys = [
        'assistant_button',
        'quick_scan',
        'quick_voice',
        'quick_add_manual',
      ];
      final shown = <(double, String, QuickShortcut)>[];
      for (final k in keys) {
        await t.tap(find.byKey(const Key('quick_add')));
        await t.pumpAndSettle();
        final f = find.byKey(Key(k));
        final caption = t
            .widget<Text>(find.descendant(of: f, matching: find.byType(Text)))
            .data!;
        final y = t.getCenter(f).dy;
        final before = Map.of(quickButtonState.value.counts);
        await t.tap(f);
        await t.pump();
        final action = QuickShortcut.values.firstWhere(
          (a) => (quickButtonState.value.counts[a] ?? 0) > (before[a] ?? 0),
        );
        shown.add((y, caption, action));
      }
      shown.sort((a, b) => a.$1.compareTo(b.$1));
      expect([for (final s in shown) s.$3], quickMenuOrder);
      for (final s in shown) {
        expect(s.$2, s.$3.caption, reason: 'menu label matches the tip');
      }
    });
  });

  testWidgets('dark mode: the tip uses the tab tip colours, not white', (
    t,
  ) async {
    quickButtonState.value = const QuickButtonState(loaded: true);
    await t.pumpWidget(host(dark: true));
    final card = find.byKey(const Key('quick_coach'));
    final c = t.element(card).pc;
    expect(c.isDark, isTrue);
    final box = t.widget<DecoratedBox>(
      find.descendant(of: card, matching: find.byType(DecoratedBox)).first,
    );
    expect((box.decoration as BoxDecoration).color, c.surfaceElevated);
    final title = t.widget<Text>(find.text('Tap Say it to log by voice.'));
    expect(title.style!.color, c.textPrimary);
    final icon = t.widget<Icon>(
      find.descendant(
        of: find.byKey(const Key('quick_coach_dismiss')),
        matching: find.byType(Icon),
      ),
    );
    expect(icon.color, c.textPrimary);

    // Light mode keeps the dark card with light words.
    await t.pumpWidget(host());
    await t.pumpAndSettle();
    final l = t.element(card).pc;
    expect(l.isDark, isFalse);
    final lightBox = t.widget<DecoratedBox>(
      find.descendant(of: card, matching: find.byType(DecoratedBox)).first,
    );
    expect((lightBox.decoration as BoxDecoration).color, l.textPrimary);
    expect(
      t.widget<Text>(find.text('Tap Say it to log by voice.')).style!.color,
      l.bg,
    );
  });

  testWidgets('demo: the tip is neither shown nor used up', (t) async {
    quickButtonState.value = const QuickButtonState(loaded: true);
    await t.pumpWidget(host(onAction: (_) {}, demo: true));
    expect(find.byKey(const Key('quick_coach')), findsNothing);
    // Opening the menu and customising in the demo do not use it up.
    await t.tap(find.byKey(const Key('quick_add')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('quick_add')));
    await t.pumpAndSettle();
    await t.longPress(find.byKey(const Key('quick_shortcut')));
    await t.pumpAndSettle();
    expect(find.text('Quick button shortcut'), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(quickButtonState.value.coachSeen, isFalse);

    // On the person's own money it shows.
    await t.pumpWidget(host(onAction: (_) {}));
    expect(find.byKey(const Key('quick_coach')), findsOneWidget);
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('2x text on a ${width.toInt()} phone: a docked one-line tip', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      t.view.physicalSize = Size(width, 700) * 3;
      t.view.devicePixelRatio = 3;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      quickButtonState.value = const QuickButtonState(loaded: true);
      await t.pumpWidget(host(onAction: (_) {}));

      final card = find.byKey(const Key('quick_coach'));
      expect(card, findsOneWidget);
      expect(find.byKey(const Key('quick_coach_docked')), findsOneWidget);
      final rect = t.getRect(card);
      expect(rect.height, QuickCoachCard.dockedHeight);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(width));
      final line = t.widget<Text>(find.byKey(const Key('quick_coach_docked')));
      expect(line.maxLines, 1);
      // The X is a full 48 x 48 target.
      final x = t.getSize(find.byKey(const Key('quick_coach_dismiss')));
      expect(x.width, greaterThanOrEqualTo(48));
      expect(x.height, greaterThanOrEqualTo(48));
      // A screen reader hears both sentences.
      expect(
        find.semantics.byLabel(
          'Tap Say it to log by voice. '
          'The arrow has Ask Pulse, Scan and Type it.',
        ),
        findsOne,
      );
      expect(t.takeException(), isNull);

      await t.tap(find.byKey(const Key('quick_coach_dismiss')));
      await t.pump();
      expect(card, findsNothing);
      expect(quickButtonState.value.coachSeen, isTrue);
      handle.dispose();
    });
  }

  testWidgets('dark mode at 2x text: docked tip in the dark colours', (
    t,
  ) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearAllTestValues);
    quickButtonState.value = const QuickButtonState(loaded: true);
    await t.pumpWidget(host(dark: true));
    final card = find.byKey(const Key('quick_coach'));
    final c = t.element(card).pc;
    final box = t.widget<DecoratedBox>(
      find.descendant(of: card, matching: find.byType(DecoratedBox)).first,
    );
    expect((box.decoration as BoxDecoration).color, c.surfaceElevated);
    expect(
      t.widget<Text>(find.byKey(const Key('quick_coach_docked'))).style!.color,
      c.textPrimary,
    );
  });

  group('in the app', () {
    Future<void> pumpApp(
      WidgetTester t, {
      double textScale = 1,
      bool demo = false,
    }) async {
      t.view.physicalSize = const Size(390, 844) * 3;
      t.view.devicePixelRatio = 3;
      t.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      // Intro tour, walkthroughs and tab tips already seen: the quick-button
      // tip is the only teaching card left.
      final kv = MemoryKvStore()..data['tour.seen'] = '1';
      for (final s in CoachScreen.values) {
        kv.data[CoachProgressController.keyOf(s)] = '1';
      }
      for (final tab in TipTab.values) {
        kv.data[TourProgressController.tipKey(tab)] = '1';
      }
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            tourKvProvider.overrideWithValue(kv),
            repositoryProvider.overrideWithValue(
              MockPulseRepository(latency: Duration.zero),
            ),
            analyticsProvider.overrideWithValue(NoopAnalytics()),
            sessionProvider.overrideWith(
              (ref) => SessionController(
                onboarded: true,
                signedIn: true,
                connected: true,
                demo: demo,
                store: MemoryKvStore(),
              ),
            ),
          ],
          child: const PulseApp(),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('Settings replay brings the tip back at 2x text', (t) async {
      await pumpApp(t, textScale: 2);
      expect(find.byKey(const Key('quick_shortcut')), findsOneWidget);
      expect(find.byKey(const Key('quick_coach')), findsNothing);

      // Settings > Look and notifications > Quick button.
      await t.tap(find.byKey(const Key('open_settings')));
      await settle(t);
      final look = find.text('Look and notifications', skipOffstage: false);
      await t.ensureVisible(look);
      await settle(t);
      await t.tap(look);
      await settle(t);
      final replay = find.byKey(
        const Key('settings_quick_coach_replay'),
        skipOffstage: false,
      );
      expect(replay, findsOneWidget);
      await t.ensureVisible(replay);
      await settle(t);
      await t.tap(replay);
      await settle(t);
      expect(quickButtonState.value.coachSeen, isFalse);

      // Back to Home: the tip is there, docked to one line.
      for (var i = 0; i < 2; i++) {
        await t.binding.handlePopRoute();
        await settle(t);
      }
      expect(find.byKey(const Key('glass_nav_bar')), findsOneWidget);
      expect(find.byKey(const Key('quick_coach')), findsOneWidget);
      expect(find.byKey(const Key('quick_coach_docked')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('demo session: no tip, and it is still due afterwards', (
      t,
    ) async {
      quickButtonState.value = const QuickButtonState(loaded: true);
      await pumpApp(t, demo: true);
      expect(find.byKey(const Key('quick_shortcut')), findsOneWidget);
      expect(find.byKey(const Key('quick_coach')), findsNothing);
      await t.tap(find.byKey(const Key('quick_add')));
      await settle(t);
      await t.tap(find.byKey(const Key('quick_add')));
      await settle(t);
      expect(quickButtonState.value.coachSeen, isFalse);
    });

    testWidgets('own money: the tip shows on Home', (t) async {
      quickButtonState.value = const QuickButtonState(loaded: true);
      await pumpApp(t);
      expect(find.byKey(const Key('quick_coach')), findsOneWidget);
      expect(find.byKey(const Key('quick_coach_docked')), findsNothing);
      expect(find.text('Tap Say it to log by voice.'), findsOneWidget);
    });
  });
}
