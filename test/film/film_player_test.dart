// The film player (#672) driven with fake time: it plays like a video,
// stops when asked, and leaves the reader in charge when the system asks for
// reduced motion or a screen reader is on.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/tokens.dart';
import 'package:pulse/features/film/film_controller.dart';
import 'package:pulse/features/film/film_kit.dart';
import 'package:pulse/features/film/film_player.dart';

import 'demo_film.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1179, 2556);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Callbacks a test can read back.
class _Calls {
  int completed = 0;
  int skipped = 0;
  final changes = <int>[];
}

Future<_Calls> _pumpFilm(
  WidgetTester tester, {
  bool reduceMotion = false,
  bool screenReader = false,
  bool loop = false,
  TextDirection direction = TextDirection.ltr,
}) async {
  _phone(tester);
  demoSceneLog.clear();
  final calls = _Calls();
  await tester.pumpWidget(
    filmHost(
      FilmPlayer(
        chapters: demoFilm(),
        loop: loop,
        onComplete: () => calls.completed++,
        onSkip: () => calls.skipped++,
        onChapterChanged: calls.changes.add,
      ),
      reduceMotion: reduceMotion,
      screenReader: screenReader,
      direction: direction,
    ),
  );
  await tester.pump();
  return calls;
}

Finder _title(int i) => find.text(demoTitles[i]);

/// The chapter whose title is fully on screen (the outgoing one fades).
void _expectChapter(int i) {
  expect(_title(i), findsOneWidget, reason: 'chapter $i title');
  for (var j = 0; j < demoTitles.length; j++) {
    if (j != i) expect(_title(j), findsNothing, reason: 'chapter $j gone');
  }
}

/// Lets a chapter change finish its cross-fade: one frame for the fade's
/// ticker to start, then its length.
Future<void> _swap(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(const Duration(milliseconds: 300));
}

Offset _bodyPoint(WidgetTester tester, {required bool right}) {
  final r = tester.getRect(find.byKey(const Key('film_title')));
  final screen = tester.getSize(find.byType(FilmPlayer));
  return Offset(right ? screen.width * .8 : screen.width * .2, r.top - 40);
}

void main() {
  testWidgets('plays each chapter for its length, then completes once', (
    tester,
  ) async {
    final calls = await _pumpFilm(tester);
    _expectChapter(0);
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pump(const Duration(milliseconds: 3800));
    _expectChapter(0);
    await tester.pump(const Duration(milliseconds: 300));
    await _swap(tester);
    _expectChapter(1);
    expect(calls.changes, [1]);

    await tester.pump(demoChapterLength);
    await _swap(tester);
    _expectChapter(2);
    expect(calls.changes, [1, 2]);
    expect(calls.completed, 0);

    await tester.pump(demoChapterLength);
    await _swap(tester);
    expect(calls.completed, 1);
    // It rests on the last chapter, nothing ticking, offering a replay.
    _expectChapter(2);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.bySemanticsLabel('Play again'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    expect(calls.completed, 1);
    // Tapping on past the end does not complete it again.
    await tester.tapAt(_bodyPoint(tester, right: true));
    await tester.pump();
    expect(calls.completed, 1);

    // Play again starts over.
    await tester.tap(find.byKey(const Key('film_play_pause')));
    await tester.pump();
    await _swap(tester);
    _expectChapter(0);
    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets('loops when asked, completing at each end', (tester) async {
    final calls = await _pumpFilm(tester, loop: true);
    for (var i = 0; i < 3; i++) {
      await tester.pump(demoChapterLength);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await _swap(tester);
    expect(calls.completed, 1);
    _expectChapter(0);
    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets('Pause stops the film and Play carries on from there', (
    tester,
  ) async {
    await _pumpFilm(tester);
    await tester.pump(const Duration(seconds: 1));
    final pause = find.byKey(const Key('film_play_pause'));
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
    await tester.tap(pause);
    await tester.pump();
    final at = demoSceneLog['demo_0']!.progress;
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    _expectChapter(0);
    expect(tester.hasRunningAnimations, isFalse);

    await tester.tap(pause);
    await tester.pump();
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
    // About three seconds were left.
    await tester.pump(const Duration(milliseconds: 2700));
    _expectChapter(0);
    await tester.pump(const Duration(milliseconds: 400));
    await _swap(tester);
    _expectChapter(1);
    expect(at, greaterThan(0.2));
  });

  testWidgets('press and hold pauses until the finger comes up', (
    tester,
  ) async {
    final calls = await _pumpFilm(tester);
    await tester.pump(const Duration(seconds: 1));
    final g = await tester.startGesture(_bodyPoint(tester, right: true));
    // The long press is recognised after half a second.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 20));
    _expectChapter(0);
    expect(tester.hasRunningAnimations, isFalse);
    // Still shows Pause: the film carries on when let go.
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
    await g.up();
    await tester.pump();
    // Letting go is not a tap: no chapter change.
    expect(calls.changes, isEmpty);
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(seconds: 3));
    await _swap(tester);
    _expectChapter(1);
  });

  testWidgets('a hold does not undo a Pause the user chose', (tester) async {
    await _pumpFilm(tester);
    await tester.tap(find.byKey(const Key('film_play_pause')));
    await tester.pump();
    final g = await tester.startGesture(_bodyPoint(tester, right: true));
    await tester.pump(const Duration(milliseconds: 600));
    await g.up();
    await tester.pump(const Duration(seconds: 10));
    _expectChapter(0);
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
  });

  testWidgets('Skip is always there and leaves at once', (tester) async {
    final calls = await _pumpFilm(tester);
    for (var i = 0; i < 2; i++) {
      expect(find.byKey(const Key('film_skip')), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      await tester.pump(demoChapterLength);
      await _swap(tester);
    }
    _expectChapter(2);
    await tester.tap(find.byKey(const Key('film_skip')));
    await tester.pump();
    expect(calls.skipped, 1);
    expect(calls.completed, 0);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pump(const Duration(seconds: 20));
    expect(calls.completed, 0);
  });

  testWidgets('Skip sits top right', (tester) async {
    await _pumpFilm(tester);
    final skip = tester.getRect(find.byKey(const Key('film_skip')));
    final screen = tester.getSize(find.byType(FilmPlayer));
    expect(skip.right, greaterThan(screen.width - 24));
    expect(skip.top, lessThan(80));
  });

  testWidgets('tap the right half to go on, the left half to go back', (
    tester,
  ) async {
    final calls = await _pumpFilm(tester);
    await tester.tapAt(_bodyPoint(tester, right: true));
    await tester.pump();
    await _swap(tester);
    _expectChapter(1);
    await tester.tapAt(_bodyPoint(tester, right: true));
    await tester.pump();
    await _swap(tester);
    _expectChapter(2);
    await tester.tapAt(_bodyPoint(tester, right: false));
    await tester.pump();
    await _swap(tester);
    _expectChapter(1);
    await tester.tapAt(_bodyPoint(tester, right: false));
    await tester.pump();
    await _swap(tester);
    _expectChapter(0);
    // Back on the first chapter plays it from the start.
    await tester.pump(const Duration(seconds: 2));
    await tester.tapAt(_bodyPoint(tester, right: false));
    await tester.pump();
    _expectChapter(0);
    expect(demoSceneLog['demo_0']!.progress, lessThan(.05));
    expect(calls.changes, [1, 2, 1, 0]);
    // Tapping right on the last chapter ends the film.
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(_bodyPoint(tester, right: true));
      await tester.pump();
      await _swap(tester);
    }
    expect(calls.completed, 1);
  });

  testWidgets('right to left: the left half goes on', (tester) async {
    await _pumpFilm(tester, direction: TextDirection.rtl);
    await tester.tapAt(_bodyPoint(tester, right: false));
    await tester.pump();
    await _swap(tester);
    _expectChapter(1);
    await tester.tapAt(_bodyPoint(tester, right: true));
    await tester.pump();
    await _swap(tester);
    _expectChapter(0);
  });

  testWidgets('swipe left for the next chapter, right for the one before', (
    tester,
  ) async {
    await _pumpFilm(tester);
    await tester.flingFrom(
      _bodyPoint(tester, right: true),
      const Offset(-250, 0),
      1200,
    );
    await tester.pump();
    await _swap(tester);
    _expectChapter(1);
    await tester.flingFrom(
      _bodyPoint(tester, right: false),
      const Offset(250, 0),
      1200,
    );
    await tester.pump();
    await _swap(tester);
    _expectChapter(0);
    // A short, slow drag is not a swipe.
    final g = await tester.startGesture(_bodyPoint(tester, right: true));
    for (var i = 0; i < 4; i++) {
      await g.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await g.up();
    await tester.pump();
    _expectChapter(0);
    // The film plays on after the drag.
    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets('pauses in the background and carries on in front', (
    tester,
  ) async {
    await _pumpFilm(tester);
    await tester.pump(const Duration(seconds: 1));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump(const Duration(seconds: 30));
      _expectChapter(0);
      expect(tester.hasRunningAnimations, isFalse, reason: '$state');
    }
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(milliseconds: 3100));
    await _swap(tester);
    _expectChapter(1);

    // A film the user paused stays paused when the app comes back.
    await tester.tap(find.byKey(const Key('film_play_pause')));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 10));
    _expectChapter(1);
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
  });

  group('reduced motion', () {
    testWidgets('finished stills, nothing ticking, a Next button', (
      tester,
    ) async {
      final calls = await _pumpFilm(tester, reduceMotion: true);
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(demoSceneLog['demo_0'], (progress: 1.0, settled: true));
      // Nothing moves, so no Pause; Skip stays.
      expect(find.byKey(const Key('film_play_pause')), findsNothing);
      expect(find.byKey(const Key('film_skip')), findsOneWidget);
      // No auto-advance however long it sits.
      await tester.pump(const Duration(minutes: 1));
      _expectChapter(0);
      expect(tester.binding.hasScheduledFrame, isFalse);

      expect(find.text('Next'), findsOneWidget);
      expect(find.byKey(const Key('film_back')), findsNothing);
      await tester.tap(find.text('Next'));
      await tester.pump();
      _expectChapter(1);
      expect(tester.hasRunningAnimations, isFalse);
      expect(demoSceneLog['demo_1'], (progress: 1.0, settled: true));
      expect(find.byKey(const Key('film_back')), findsOneWidget);
      await tester.tap(find.byKey(const Key('film_back')));
      await tester.pump();
      _expectChapter(0);
      await tester.tap(find.text('Next'));
      await tester.pump();
      await tester.tap(find.text('Next'));
      await tester.pump();
      _expectChapter(2);
      expect(find.text('Done'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pump();
      expect(calls.completed, 1);
      expect(calls.changes, [1, 0, 1, 2]);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('turning reduced motion on mid-film settles at once', (
      tester,
    ) async {
      await _pumpFilm(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpWidget(
        filmHost(
          FilmPlayer(chapters: demoFilm(), onSkip: () {}),
          reduceMotion: true,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(demoSceneLog['demo_0']!.settled, isTrue);
      expect(find.text('Next'), findsOneWidget);
    });
  });

  group('screen reader on', () {
    testWidgets('never moves on by itself; Next instead', (tester) async {
      final calls = await _pumpFilm(tester, screenReader: true);
      // The picture still plays once, so Pause is offered while it moves.
      expect(tester.hasRunningAnimations, isTrue);
      expect(find.bySemanticsLabel('Pause'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      _expectChapter(0);
      expect(tester.hasRunningAnimations, isFalse);
      expect(calls.changes, isEmpty);
      // At rest on its finished picture; Play plays it again.
      expect(demoSceneLog['demo_0']!.settled, isFalse);
      expect(find.bySemanticsLabel('Play'), findsOneWidget);
      await tester.tap(find.byKey(const Key('film_play_pause')));
      await tester.pump();
      expect(tester.hasRunningAnimations, isTrue);
      await tester.tap(find.text('Next'));
      await tester.pump();
      await _swap(tester);
      _expectChapter(1);
    });

    testWidgets('the title is a header, read before the caption', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpFilm(tester, screenReader: true);
      expect(
        tester.getSemantics(find.byKey(const Key('film_title'))),
        matchesSemantics(
          label: demoTitles[0],
          isHeader: true,
          isLiveRegion: true,
        ),
      );
      expect(
        find.bySemanticsLabel(demoDescriptions[0]),
        findsOneWidget,
        reason: 'the picture is described, not hidden',
      );
      // The picture's own words are not read one by one.
      expect(find.bySemanticsLabel('Demo 0'), findsNothing);
      expect(find.bySemanticsLabel('Chapter 1 of 3'), findsOneWidget);
      handle.dispose();
    });
  });

  testWidgets('a chapter fading out holds where it was', (tester) async {
    double sceneValue(String label) => tester
        .widget<FilmPlaceholderScene>(
          find.byWidgetPredicate(
            (w) => w is FilmPlaceholderScene && w.label == label,
          ),
        )
        .progress
        .value;

    await _pumpFilm(tester);
    await tester.pump(demoChapterLength);
    await tester.pump(const Duration(milliseconds: 60));
    // Both chapters are on screen mid-swap; the leaving one is not reset to
    // its empty first frame, the arriving one starts at the beginning.
    expect(_title(0), findsOneWidget);
    expect(_title(1), findsOneWidget);
    expect(sceneValue('Demo 0'), 1.0);
    expect(sceneValue('Demo 1'), lessThan(.05));
    await _swap(tester);

    // Cut short by a tap, it holds the frame it was on.
    await tester.pump(const Duration(seconds: 2));
    final at = sceneValue('Demo 1');
    expect(at, inInclusiveRange(.5, .65));
    await tester.tapAt(_bodyPoint(tester, right: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(sceneValue('Demo 1'), at);
    await _swap(tester);
  });

  testWidgets('the progress bar: seen chapters filled, coral head', (
    tester,
  ) async {
    await _pumpFilm(tester);
    await tester.pump(demoChapterLength);
    // The next chapter's clock starts on the frame after the change.
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(seconds: 2));
    final paint = find.descendant(
      of: find.byKey(const Key('film_progress')),
      matching: find.byType(CustomPaint),
    );
    final accent = PulseColors.light.accent;
    // Three tracks, the first fully filled, the second half way, then the
    // coral dot at the head of the second.
    expect(
      tester.renderObject(paint),
      paints
        ..rrect()
        ..rrect(color: accent)
        ..rrect()
        ..rrect(color: accent)
        ..rrect()
        ..circle(color: kBrandCoral),
    );
    expect(tester.getSize(find.byKey(const Key('film_progress'))).height, 12);
  });

  testWidgets('drives a controller made outside, and follows its settings', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(filmHost(const SizedBox()));
    var done = 0;
    var skipped = 0;
    final ctl = FilmController(
      chapters: demoFilm(),
      vsync: tester,
      onComplete: () => done++,
      onSkip: () => skipped++,
    );
    await tester.pumpWidget(
      filmHost(FilmPlayer(controller: ctl), reduceMotion: true),
    );
    await tester.pump();
    // The player passes the system setting on to the controller.
    expect(ctl.settled, isTrue);
    ctl.goTo(2);
    await tester.pump();
    _expectChapter(2);
    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(done, 1);
    await tester.tap(find.byKey(const Key('film_skip')));
    await tester.pump();
    expect(skipped, 1);
    await tester.pumpWidget(filmHost(const SizedBox()));
    ctl.dispose();
  });

  testWidgets('a host rebuilding with the same film keeps its place', (
    tester,
  ) async {
    final calls = await _pumpFilm(tester);
    await tester.tapAt(_bodyPoint(tester, right: true));
    await tester.pump();
    await _swap(tester);
    _expectChapter(1);
    // A fresh list with the same chapters, as a host's build makes.
    await tester.pumpWidget(
      filmHost(
        FilmPlayer(
          chapters: demoFilm(),
          onSkip: () => calls.skipped++,
          onComplete: () => calls.completed++,
        ),
      ),
    );
    await tester.pump();
    _expectChapter(1);
    expect(tester.hasRunningAnimations, isTrue);
  });
}
