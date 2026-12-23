// FilmController on its own, with fake time from the test binding.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/features/film/film_chapter.dart';
import 'package:pulse/features/film/film_controller.dart';

import 'demo_film.dart';

final _live = <FilmController>[];

/// A controller on the test's clock, disposed when the test body ends
/// (tickers are checked before tear-downs run).
FilmController _make(
  WidgetTester tester, {
  bool loop = false,
  bool autoplay = true,
  bool reduceMotion = false,
  bool accessibleNavigation = false,
  VoidCallback? onComplete,
  VoidCallback? onSkip,
  ValueChanged<int>? onChapterChanged,
}) {
  final c = FilmController(
    chapters: demoFilm(),
    vsync: tester,
    loop: loop,
    autoplay: autoplay,
    reduceMotion: reduceMotion,
    accessibleNavigation: accessibleNavigation,
    onComplete: onComplete,
    onSkip: onSkip,
    onChapterChanged: onChapterChanged,
  );
  _live.add(c);
  return c;
}

/// Runs the clock: one frame to start a fresh ticker, then [d] and a frame
/// more, so a chapter that ends exactly at [d] has ended.
Future<void> _run(WidgetTester tester, Duration d) async {
  await tester.pump();
  await tester.pump(d);
  await tester.pump(const Duration(milliseconds: 16));
}

/// A test that starts on a fresh frame, so a ticker started before the
/// first pump does not read the previous test's frame time.
void _test(String name, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(name, (tester) async {
      await tester.pump();
      try {
        await body(tester);
      } finally {
        for (final c in _live) {
          c.dispose();
        }
        _live.clear();
      }
    });

void main() {
  _test('moves through the chapters on the clock', (tester) async {
    final changes = <int>[];
    var done = 0;
    final c = _make(
      tester,
      onChapterChanged: changes.add,
      onComplete: () => done++,
    );
    expect(c.isPlaying, isTrue);
    expect(c.canPause, isTrue);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(c.progress.value, closeTo(.5, .01));
    expect(c.fillOf(0), closeTo(.5, .01));
    expect(c.fillOf(1), 0);
    await tester.pump(const Duration(seconds: 2, milliseconds: 16));
    expect(c.index, 1);
    expect(c.fillOf(0), 1);
    expect(c.sceneValueOf(0), 1);
    await _run(tester, demoChapterLength);
    await _run(tester, demoChapterLength);
    expect(changes, [1, 2]);
    expect(done, 1);
    expect(c.isFinished, isTrue);
    expect(c.isPlaying, isFalse);
    expect(c.canPause, isFalse);
    expect([for (var i = 0; i < 3; i++) c.fillOf(i)], [1, 1, 1]);
    // Next after the end does nothing, so completion fires once.
    c.next();
    expect(done, 1);
    // Back from the end returns to the chapter before, playing.
    c.previous();
    expect(c.index, 1);
    expect(c.isFinished, isFalse);
    expect(c.isPlaying, isTrue);
  });

  _test('loop starts over and reports each end', (tester) async {
    var done = 0;
    final c = _make(tester, loop: true, onComplete: () => done++);
    for (var i = 0; i < 3; i++) {
      await _run(tester, demoChapterLength);
    }
    expect(done, 1);
    expect(c.index, 0);
    expect(c.isFinished, isFalse);
    expect(c.isPlaying, isTrue);
  });

  _test('Next on the last chapter ends the film, not the loop', (tester) async {
    var done = 0;
    final c = _make(tester, loop: true, onComplete: () => done++);
    c
      ..next()
      ..next()
      ..next();
    expect(done, 1);
    expect(c.isFinished, isTrue);
    // It rests on the finished picture.
    expect(c.progress.value, 1);
  });

  _test('each reason to stop is held on its own', (tester) async {
    final c = _make(tester);
    await _run(tester, const Duration(seconds: 1));
    c.pause();
    c.hold();
    c.handleLifecycle(AppLifecycleState.paused);
    expect(c.isPlaying, isFalse);
    c.release();
    c.handleLifecycle(AppLifecycleState.resumed);
    // The user's Pause still holds.
    expect(c.isPlaying, isFalse);
    expect(c.isPausedByUser, isTrue);
    expect(c.canPause, isFalse);
    c.hold();
    c.play();
    // Playing, but the finger is still down.
    expect(c.isPlaying, isFalse);
    expect(c.canPause, isTrue);
    c.release();
    expect(c.isPlaying, isTrue);
    final at = c.progress.value;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(c.progress.value, closeTo(at + .25, .01));
  });

  _test('moving to another chapter lifts a Pause', (tester) async {
    final c = _make(tester, autoplay: false);
    expect(c.isPausedByUser, isTrue);
    expect(c.isPlaying, isFalse);
    c.goTo(9);
    expect(c.index, 2);
    expect(c.isPlaying, isTrue);
    c.pause();
    c.previous();
    expect(c.index, 1);
    expect(c.isPlaying, isTrue);
  });

  _test('a film made in the background waits for the app', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    final c = _make(tester);
    expect(c.isInBackground, isTrue);
    expect(c.isPlaying, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(c.isPlaying, isTrue);
  });

  _test('a disposed controller stops listening to the app', (tester) async {
    final c = FilmController(chapters: demoFilm(), vsync: tester);
    c.dispose();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // Calls after dispose are ignored, not errors.
    c
      ..next()
      ..play()
      ..skip();
  });

  _test('reduced motion: settled at 1, never ticking', (tester) async {
    var done = 0;
    final c = _make(tester, reduceMotion: true, onComplete: () => done++);
    expect(c.settled, isTrue);
    expect(c.autoAdvance, isFalse);
    expect(c.progress.value, 1);
    expect(c.isPlaying, isFalse);
    expect(c.canPause, isFalse);
    c.play();
    expect(c.isPlaying, isFalse);
    await _run(tester, const Duration(minutes: 1));
    expect(c.index, 0);
    c.next();
    expect(c.progress.value, 1);
    expect(c.isPlaying, isFalse);
    c
      ..next()
      ..next();
    expect(done, 1);

    // Motion turned back on: the chapter on screen plays from its start.
    final d = _make(tester, reduceMotion: true);
    d.next();
    d.updateAccessibility(reduceMotion: false, accessibleNavigation: false);
    expect(d.progress.value, 0);
    expect(d.isPlaying, isTrue);
    expect(d.index, 1);
  });

  _test('screen reader: plays each picture once, then waits', (tester) async {
    final c = _make(tester, accessibleNavigation: true);
    expect(c.autoAdvance, isFalse);
    expect(c.isPlaying, isTrue);
    await _run(tester, const Duration(seconds: 10));
    expect(c.index, 0);
    expect(c.progress.value, 1);
    expect(c.isPlaying, isFalse);
    expect(c.canPause, isFalse);
    // Play at rest plays the chapter again.
    c.play();
    expect(c.progress.value, 0);
    expect(c.isPlaying, isTrue);
    await _run(tester, const Duration(seconds: 10));
    // The reader is turned off while it rests: the film moves on now.
    c.updateAccessibility(reduceMotion: false, accessibleNavigation: false);
    expect(c.index, 1);
    expect(c.isPlaying, isTrue);
  });

  _test('skip stops, reports, and ignores further moves', (tester) async {
    var skipped = 0;
    var done = 0;
    final c = _make(tester, onSkip: () => skipped++, onComplete: () => done++);
    c.skip();
    c.skip();
    expect(skipped, 1);
    expect(c.isSkipped, isTrue);
    expect(c.isPlaying, isFalse);
    c
      ..next()
      ..goTo(2);
    expect(c.index, 0);
    await _run(tester, const Duration(seconds: 20));
    expect(done, 0);
    c.restart();
    expect(c.isSkipped, isFalse);
    expect(c.isPlaying, isTrue);
  });

  _test('a callback may close the film', (tester) async {
    late FilmController c;
    c = FilmController(
      chapters: demoFilm(),
      vsync: tester,
      loop: true,
      onComplete: () => c.dispose(),
    );
    for (var i = 0; i < 3; i++) {
      await _run(tester, demoChapterLength);
    }
    // No use after dispose, no error.
    expect(tester.takeException(), isNull);
  });

  _test('a change made while widgets build is heard after the frame', (
    tester,
  ) async {
    final c = _make(tester);
    var heard = 0;
    c.addListener(() => heard++);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) => Builder(
            builder: (context) {
              // As the player does from didChangeDependencies.
              c.updateAccessibility(
                reduceMotion: true,
                accessibleNavigation: false,
              );
              return Text('${c.index}');
            },
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(c.settled, isTrue);
    expect(heard, 1);
  });

  _test('new wording keeps the place; a new film starts over', (tester) async {
    final changes = <int>[];
    final c = _make(tester, onChapterChanged: changes.add);
    c.next();
    final reworded = [
      for (final ch in demoFilm())
        FilmChapter(
          id: ch.id,
          title: '${ch.title}!',
          caption: ch.caption,
          scene: ch.scene,
          description: ch.description,
          duration: ch.duration,
        ),
    ];
    c.updateChapters(reworded);
    expect(c.index, 1);
    expect(c.chapter.title, '${demoTitles[1]}!');
    expect(c.isPlaying, isTrue);
    c.updateChapters(demoFilm(count: 2));
    expect(c.index, 0);
    expect(c.length, 2);
    expect(c.isPlaying, isTrue);
    expect(changes, [1, 0]);
  });
}
