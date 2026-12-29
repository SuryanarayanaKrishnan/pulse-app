import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pulse/app.dart';
import 'package:pulse/core/router/modal_tracker.dart';
import 'package:pulse/features/assistant/assistant_sheet.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/coach/coach.dart';
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';

/// Drives the REAL app on an iPhone simulator for the release QA suite.
///
/// The app never goes idle (animations, timers), so nothing here uses
/// pumpAndSettle: every wait pumps frames in real time until what a person
/// would look for is on screen.
///
/// Proof: the test asks the Mac for a screenshot or a video clip by dropping
/// a marker file in the app's tmp folder; tool/qa_watch.sh (running on the
/// Mac beside the test) sees it, records with `simctl io` and removes the
/// marker. Without the watcher the markers are ignored after a short wait.
class Qa {
  Qa(this.t);
  final WidgetTester t;

  /// Framework errors (overflow, build, layout) seen while a journey ran.
  final errors = <String>[];
  FlutterExceptionHandler? _prevOnError;

  /// Lines the summary prints for this journey.
  final notes = <String>[];

  late final Directory _markers;
  var _shotN = 0;
  String _journey = 'run';

  Future<void> init() async {
    final tmp = await getTemporaryDirectory();
    _markers = Directory('${tmp.path}/qa')..createSync(recursive: true);
    _prevOnError = FlutterError.onError;
    FlutterError.onError = (d) {
      final s = d.summary.toString();
      // Image decoding hiccups and lost network fetches are not screen bugs.
      if (s.contains('HTTP request failed') || s.contains('NetworkImage')) {
        return;
      }
      errors.add('$s ${_where(d)}'.trim());
      _prevOnError?.call(d);
    };
  }

  void dispose() => FlutterError.onError = _prevOnError;

  static String _where(FlutterErrorDetails d) =>
      RegExp(r'(lib/[^\s:]+\.dart:\d+)').firstMatch(d.toString())?.group(1) ??
      '';

  // ---- time ---------------------------------------------------------------

  /// Pumps frames for [d] of real time.
  Future<void> wait([Duration d = const Duration(milliseconds: 600)]) async {
    final end = DateTime.now().add(d);
    do {
      await t.pump(const Duration(milliseconds: 50));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    } while (DateTime.now().isBefore(end));
  }

  /// Waits until [f] finds something (hit-testable when [tappable]).
  Future<bool> waitFor(
    Finder f, {
    Duration max = const Duration(seconds: 15),
    bool tappable = false,
  }) async {
    final end = DateTime.now().add(max);
    final g = tappable ? f.hitTestable() : f;
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 50));
      if (g.evaluate().isNotEmpty) return true;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return g.evaluate().isNotEmpty;
  }

  /// Waits until [f] finds nothing.
  Future<bool> waitGone(
    Finder f, {
    Duration max = const Duration(seconds: 15),
  }) async {
    final end = DateTime.now().add(max);
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 50));
      if (f.evaluate().isEmpty) return true;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return f.evaluate().isEmpty;
  }

  /// Polls [test] (real async work allowed) until it is true.
  Future<bool> until(
    FutureOr<bool> Function() test, {
    Duration max = const Duration(seconds: 15),
  }) async {
    final end = DateTime.now().add(max);
    while (DateTime.now().isBefore(end)) {
      if (await test()) return true;
      await wait(const Duration(milliseconds: 300));
    }
    return await test();
  }

  // ---- looking ------------------------------------------------------------

  /// Text on screen now, for failure messages.
  List<String> get visibleText => <String>{
    for (final w in t.widgetList<Text>(find.byType(Text)))
      if (w.data != null && w.data!.trim().isNotEmpty) w.data!,
    for (final w in t.widgetList<RichText>(find.byType(RichText)))
      if (w.text.toPlainText().trim().isNotEmpty) w.text.toPlainText(),
  }.toList();

  /// Why Add and Ask might be missing: everything that hides them.
  String get buttons {
    final quick = find.byType(QuickActionButtons);
    final ignored = quick.evaluate().isEmpty
        ? '-'
        : '${t.widgetList<IgnorePointer>(find.ancestor(of: quick, matching: find.byType(IgnorePointer))).map((w) => w.ignoring).toList()}';
    String session;
    try {
      final s = c.read(sessionProvider);
      session =
          'demo=${s.demo} mustSignIn=${s.mustSignIn} '
          'onboarded=${s.onboarded} connected=${s.connected}';
    } on Object catch (e) {
      session = 'session? $e';
    }
    final route = GoRouter.of(t.element(find.byType(Navigator).first))
        .routeInformationProvider
        .value
        .uri;
    return '[buttons: inTree=${quick.evaluate().isNotEmpty} '
        'ignoring=$ignored modals=${ModalTracker.last?.open.value} '
        'coach=${coachOpen.value} insets=${t.view.viewInsets.bottom} '
        'route=$route $session]';
  }

  String get screen {
    final s = visibleText.join(' | ');
    return s.length > 700 ? '${s.substring(0, 700)}…' : s;
  }

  /// Fails with what was on screen when [f] never showed up.
  Future<void> see(
    Finder f,
    String what, {
    Duration max = const Duration(seconds: 15),
    bool tappable = false,
  }) async {
    if (!await waitFor(f, max: max, tappable: tappable)) {
      final why =
          what.contains('Add') ||
              what.contains('Ask') ||
              what.contains('quick_add')
          ? ' $buttons'
          : '';
      throw TestFailure('$what was not on screen.$why Saw: $screen');
    }
  }

  // ---- doing --------------------------------------------------------------

  /// Taps what [f] finds (the first, scrolled into view), as a finger would.
  Future<void> tap(
    Finder f,
    String what, {
    Duration max = const Duration(seconds: 15),
    Duration after = const Duration(milliseconds: 700),
  }) async {
    await answerPrompts();
    // A tab's tip can scroll the page down to show what it points at, so a
    // button at the top of the screen (Cards' "+") is scrolled out of the
    // tree. A person swipes back up to it.
    if (f.evaluate().isEmpty) await scrollBackTo(f);
    await see(f, what, max: max);
    final target = f.first;
    try {
      await t.ensureVisible(target);
      await wait(const Duration(milliseconds: 300));
    } on Object {
      // Not inside a scrollable: tap where it is.
    }
    // A person waits a moment for a passing note or animation to clear.
    if (target.hitTestable().evaluate().isEmpty &&
        !await waitFor(
          target,
          max: const Duration(seconds: 3),
          tappable: true,
        ) &&
        // A question that popped up meanwhile: answer it and look again.
        !(await answerPrompts() &&
            await waitFor(
              target,
              max: const Duration(seconds: 3),
              tappable: true,
            ))) {
      throw TestFailure(
        '$what is on screen but cannot be tapped (covered or off screen). '
        '$buttons Saw: $screen',
      );
    }
    await t.tap(target.hitTestable().first, warnIfMissed: false);
    await wait(after);
  }

  Future<void> tapKey(String key, {String? what, Duration? max}) async {
    // Type it, Say it and Ask Pulse wait behind the floating "+".
    if (_behindPlus.contains(key) && find.byKey(Key(key)).evaluate().isEmpty) {
      await tap(find.byKey(const Key('quick_add')), 'the "+" (bottom right)');
    }
    await tap(
      find.byKey(Key(key)),
      what ?? '"$key"',
      max: max ?? const Duration(seconds: 15),
    );
  }

  static const _behindPlus = {
    'quick_add_manual',
    'quick_voice',
    'assistant_button',
  };

  Future<void> tapText(String text, {Duration? max}) =>
      tap(find.text(text), '"$text"', max: max ?? const Duration(seconds: 15));

  /// Types into a field, as the keyboard would.
  Future<void> type(Finder field, String text, String what) async {
    await see(field, what);
    try {
      await t.ensureVisible(field.first);
    } on Object {
      // already visible
    }
    await t.enterText(field.first, text);
    await wait(const Duration(milliseconds: 500));
  }

  /// A text field by its grey hint.
  Finder fieldWithHint(String hint) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.hintText == hint,
  );

  /// Closes the keyboard, as tapping away from a field does.
  Future<void> hideKeyboard() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    await wait(const Duration(milliseconds: 600));
  }

  /// Scrolls the screen's main list until [f] is built and visible.
  Future<bool> scrollTo(Finder f) async {
    for (var i = 0; i < 12; i++) {
      if (f.hitTestable().evaluate().isNotEmpty) return true;
      // The screen's main list scrolls up and down; a row of filter chips
      // above it scrolls sideways and must not be the one dragged.
      final s = find.byWidgetPredicate(
        (w) =>
            w is Scrollable &&
            axisDirectionToAxis(w.axisDirection) == Axis.vertical,
      );
      if (s.evaluate().isEmpty) return false;
      await t.drag(s.first, const Offset(0, -300), warnIfMissed: false);
      await wait(const Duration(milliseconds: 400));
    }
    return f.hitTestable().evaluate().isNotEmpty;
  }

  /// Scrolls the screen's main list back up until [f] is built, as a swipe
  /// down does. Leaves the page where it is when [f] is already there.
  Future<bool> scrollBackTo(Finder f) async {
    for (var i = 0; i < 8; i++) {
      if (f.evaluate().isNotEmpty) return true;
      final s = find.byWidgetPredicate(
        (w) =>
            w is Scrollable &&
            axisDirectionToAxis(w.axisDirection) == Axis.vertical,
      );
      if (s.evaluate().isEmpty) return false;
      await t.drag(s.first, const Offset(0, 300), warnIfMissed: false);
      await wait(const Duration(milliseconds: 400));
    }
    return f.evaluate().isNotEmpty;
  }

  /// Closes open sheets (as a swipe down does), keeping the screen below.
  Future<void> closeSheets() async {
    for (var i = 0; i < 4; i++) {
      if (find.byType(BottomSheet).evaluate().isEmpty) return;
      final nav = t.state<NavigatorState>(
        find
            .ancestor(
              of: find.byType(BottomSheet).last,
              matching: find.byType(Navigator),
            )
            .first,
      );
      nav.pop();
      await wait(const Duration(milliseconds: 600));
    }
  }

  // ---- the app ------------------------------------------------------------

  ProviderContainer get c =>
      ProviderScope.containerOf(t.element(find.byType(PulseApp)));

  /// Opens a screen the way a link or a tap does.
  Future<void> go(String location) async {
    final ctx = t.element(find.byType(Navigator).first);
    GoRouter.of(ctx).go(location);
    await wait(const Duration(milliseconds: 1500));
  }

  /// Answers the one-time questions the app asks on top of a screen the way
  /// a cautious person would ("Help improve Pulse?" -> No thanks). Returns
  /// true when it answered one.
  Future<bool> answerPrompts() async {
    // A question Pulse asks on its own, and the answer a tester gives.
    final reminders = find.textContaining('Remind you before card bills');
    if (reminders.hitTestable().evaluate().isNotEmpty) {
      final b = find.text('Not now').hitTestable();
      if (b.evaluate().isNotEmpty) {
        note('answered prompt: card due reminders, Not now');
        await t.tap(b.last, warnIfMissed: false);
        await wait(const Duration(milliseconds: 800));
        return true;
      }
    }
    // Asked right after cards are added; the reminder question follows it.
    final dueDays = find.byKey(const Key('due_days_skip')).hitTestable();
    if (dueDays.evaluate().isNotEmpty) {
      note('answered prompt: card due days, Skip for now');
      await t.tap(dueDays.first, warnIfMissed: false);
      await wait(const Duration(milliseconds: 1400));
      return true;
    }
    // A statement read during setup can name a card that is not in Pulse
    // yet; Home then asks once. A tester leaves it for later.
    final foundLater = find.byKey(const Key('found_card_later')).hitTestable();
    if (foundLater.evaluate().isNotEmpty) {
      note('answered prompt: found card, Not now');
      await t.tap(foundLater.first, warnIfMissed: false);
      await wait(const Duration(milliseconds: 800));
      return true;
    }
    for (final label in const ['No thanks']) {
      final b = find.text(label).hitTestable();
      if (b.evaluate().isNotEmpty) {
        note('answered prompt: $label');
        await t.tap(b.first, warnIfMissed: false);
        await wait(const Duration(milliseconds: 800));
        return true;
      }
    }
    return false;
  }

  /// Closes sheets and dialogs and goes Home, between journeys.
  Future<void> reset() async {
    await answerPrompts();
    await hideKeyboard();
    // Sheets and dialogs live on the root navigator, above the tabs.
    for (var i = 0; i < 6; i++) {
      final nav = find.byType(Navigator);
      if (nav.evaluate().isEmpty) break;
      final root = Navigator.of(t.element(nav.first), rootNavigator: true);
      if (!root.canPop()) break;
      root.pop();
      await wait(const Duration(milliseconds: 500));
    }
    // Setup left half-done (a journey failed in it): leave it for later, as
    // a person can, so the other journeys still start from Home.
    final later = find.byKey(const Key('setup-later')).hitTestable();
    if (later.evaluate().isNotEmpty) {
      note('left setup with Later');
      await t.tap(later.first, warnIfMissed: false);
      await wait(const Duration(seconds: 2));
    }
    await go('/home');
  }

  Future<List<Transaction>> ledger() async {
    c.invalidate(transactionsProvider);
    return c.read(repositoryProvider).transactions();
  }

  // ---- proof --------------------------------------------------------------

  Future<void> _mark(String name) async {
    final f = File('${_markers.path}/$name');
    await f.writeAsString(name);
    // The watcher removes the marker once the Mac has acted on it.
    final end = DateTime.now().add(const Duration(seconds: 8));
    while (f.existsSync() && DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 50));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (f.existsSync()) f.deleteSync();
  }

  /// A screenshot of the simulator, named after the journey and step.
  Future<void> shot(String step) async {
    await wait(const Duration(milliseconds: 400));
    _shotN++;
    final n = _shotN.toString().padLeft(2, '0');
    await _mark('shot__${_journey}__${n}_$step');
  }

  Future<void> clipStart(String journey) async {
    _journey = journey;
    _shotN = 0;
    await _mark('clipstart__$journey');
    await wait(const Duration(milliseconds: 1200));
  }

  Future<void> clipStop() async {
    await wait(const Duration(milliseconds: 800));
    await _mark('clipstop__$_journey');
  }

  void note(String line) {
    notes.add(line);
    // ignore: avoid_print
    print('QA_NOTE $_journey $line');
  }

  /// Framework errors since the last call, and clears them.
  List<String> drainErrors() {
    final r = errors.toSet().toList();
    errors.clear();
    return r;
  }
}

/// True when a RenderBox is fully inside the screen.
bool onScreen(WidgetTester t, Finder f) {
  final e = f.evaluate();
  if (e.isEmpty) return false;
  final box = e.first.renderObject;
  if (box is! RenderBox || !box.hasSize) return false;
  final r = box.localToGlobal(Offset.zero) & box.size;
  final view = t.view;
  final screen = Offset.zero & (view.physicalSize / view.devicePixelRatio);
  return screen.contains(r.topLeft) &&
      screen.contains(r.bottomRight - const Offset(1, 1));
}
