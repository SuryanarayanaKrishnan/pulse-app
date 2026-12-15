import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';
import 'package:pulse/features/assistant/quick_button.dart';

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
  }) => MaterialApp(
    theme: dark ? PulseTheme.dark : PulseTheme.light,
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomRight,
        child: QuickActionButtons(onAction: onAction, collapse: collapse),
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
    expect(find.text('Tap Say it to log.'), findsOneWidget);
    // Compact: the card floats over the page, so it stays a strip
    // (116 in Ahem test metrics; the old two-sentence copy was ~170).
    expect(
      t.getSize(find.byKey(const Key('quick_coach'))).height,
      lessThanOrEqualTo(120),
      reason: 'coach size ${t.getSize(find.byKey(const Key('quick_coach')))}',
    );
    expect(find.text('Chevron: Scan, Type it, Ask Pulse.'), findsOneWidget);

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
}
