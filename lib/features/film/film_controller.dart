import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'film_chapter.dart';

/// Why a film is not moving right now. Each reason is held on its own, so
/// letting go of a press does not undo a Pause the user chose, and coming
/// back to the app resumes only a film the user had not paused.
enum FilmHold {
  /// The user pressed Pause.
  user,

  /// A finger is held down on the picture.
  press,

  /// The app is not in front ([AppLifecycleState] other than resumed).
  background,
}

/// Plays a list of [FilmChapter]s like a video: one 0..1 timeline per
/// chapter, moving on by itself at the end of each.
///
/// Time comes from a ticker made by [vsync], so tests drive it with
/// `tester.pump(duration)` and the film stops with the rest of the page
/// when its route is covered ([TickerMode]).
///
/// It never moves on by itself when the system asks for reduced motion or a
/// screen reader is on (see [updateAccessibility]): the reader decides when
/// to go on, with a Next button. Under reduced motion nothing ticks at all
/// and every chapter shows its finished picture.
///
/// Callbacks: [onChapterChanged] when another chapter comes up, [onComplete]
/// when the last chapter ends (by itself or by Next), [onSkip] on [skip].
class FilmController extends ChangeNotifier with WidgetsBindingObserver {
  FilmController({
    required List<FilmChapter> chapters,
    required TickerProvider vsync,
    this.loop = false,
    int initialChapter = 0,
    bool autoplay = true,
    this._reduceMotion = false,
    this._accessibleNavigation = false,
    bool observeLifecycle = true,
    this.onComplete,
    this.onSkip,
    this.onChapterChanged,
  }) : assert(chapters.isNotEmpty, 'A film needs at least one chapter'),
       _chapters = List.unmodifiable(chapters),
       _index = initialChapter.clamp(0, chapters.length - 1),
       _observesLifecycle = observeLifecycle {
    _anim = AnimationController(vsync: vsync, duration: chapter.duration)
      ..addStatusListener(_onStatus);
    if (!autoplay) _holds.add(FilmHold.user);
    if (observeLifecycle) {
      WidgetsBinding.instance.addObserver(this);
      final state = WidgetsBinding.instance.lifecycleState;
      if (state != null && state != AppLifecycleState.resumed) {
        _holds.add(FilmHold.background);
      }
    }
    if (_reduceMotion) _anim.value = 1;
    _sync();
  }

  List<FilmChapter> _chapters;

  /// The chapters, in order.
  List<FilmChapter> get chapters => _chapters;

  /// After the last chapter ends by itself, start again from the first
  /// (for a film that plays in a hero area). [onComplete] still fires each
  /// time the end is reached.
  final bool loop;

  /// The last chapter ended, by itself or by [next]. Once per ending.
  VoidCallback? onComplete;

  /// [skip] was called.
  VoidCallback? onSkip;

  /// Another chapter came up, with its index.
  ValueChanged<int>? onChapterChanged;

  final bool _observesLifecycle;
  late final AnimationController _anim;
  final _holds = <FilmHold>{};
  final _leftAt = <int, double>{};
  int _index;
  bool _reduceMotion;
  bool _accessibleNavigation;
  bool _finished = false;
  bool _skipped = false;
  bool _disposed = false;

  // ---------------------------------------------------------------- state

  int get index => _index;
  int get length => chapters.length;
  FilmChapter get chapter => chapters[_index];
  bool get isFirst => _index == 0;
  bool get isLast => _index == chapters.length - 1;

  /// The current chapter's timeline, 0 to 1. Holds at 1 when [settled].
  Animation<double> get progress => _anim.view;

  /// How far along chapter [i] is: 1 for chapters already seen, 0 for those
  /// still to come.
  double fillOf(int i) {
    if (_finished || i < _index) return 1;
    if (i > _index) return 0;
    return _anim.value;
  }

  /// The value chapter [i]'s picture shows: the live timeline while it is
  /// on screen, otherwise where it was when it left (so a chapter fading
  /// out does not jump back to its empty first frame).
  double sceneValueOf(int i) {
    if (i == _index) return _anim.value;
    return _leftAt[i] ?? (i < _index ? 1 : 0);
  }

  /// Reduced motion: every chapter shows its finished picture, nothing ticks.
  bool get settled => _reduceMotion;

  /// Whether the film moves on by itself at the end of a chapter.
  bool get autoAdvance => !_reduceMotion && !_accessibleNavigation;

  /// The timeline is ticking right now.
  bool get isPlaying => _anim.isAnimating;

  bool get isPausedByUser => _holds.contains(FilmHold.user);
  bool get isHeld => _holds.contains(FilmHold.press);
  bool get isInBackground => _holds.contains(FilmHold.background);

  /// The last chapter has ended and the film is resting on it.
  bool get isFinished => _finished;

  /// [skip] was called.
  bool get isSkipped => _skipped;

  /// Something on screen is moving, or will move again by itself once a
  /// press is let go or the app comes back: the moment to offer Pause.
  bool get canPause =>
      !_finished &&
      !_skipped &&
      !_reduceMotion &&
      !isPausedByUser &&
      _anim.value < 1;

  // -------------------------------------------------------------- actions

  /// Plays from where it stopped. At the end of a chapter that does not move
  /// on by itself, plays that chapter again; after the end, starts over.
  void play() {
    if (_disposed) return;
    if (_finished || _skipped) {
      restart();
      return;
    }
    _holds.remove(FilmHold.user);
    if (_anim.value >= 1 && !_reduceMotion) _anim.value = 0;
    _sync();
    _notify();
  }

  /// Stops until [play].
  void pause() {
    if (_disposed || _holds.contains(FilmHold.user)) return;
    _holds.add(FilmHold.user);
    _sync();
    _notify();
  }

  /// Pause when something moves, play otherwise.
  void togglePlay() => canPause ? pause() : play();

  /// A finger went down and stayed: stop while it is held.
  void hold() => _setHold(FilmHold.press, true);

  /// The finger came up.
  void release() => _setHold(FilmHold.press, false);

  /// Pauses while the app is not in front. Called for you unless the
  /// controller was made with `observeLifecycle: false`.
  void handleLifecycle(AppLifecycleState state) =>
      _setHold(FilmHold.background, state != AppLifecycleState.resumed);

  /// The next chapter, or the end of the film on the last one. A Pause the
  /// user chose is lifted: they asked to see more. Does nothing once the
  /// film has ended, so [onComplete] fires once per ending.
  void next() {
    if (_disposed || _skipped || _finished) return;
    if (isLast) {
      _complete(automatic: false);
      return;
    }
    _holds.remove(FilmHold.user);
    _show(_index + 1);
  }

  /// The chapter before, or this one from the start on the first.
  void previous() {
    if (_disposed || _skipped) return;
    _holds.remove(FilmHold.user);
    _show(_index > 0 ? _index - 1 : 0);
  }

  /// Jumps to chapter [i].
  void goTo(int i) {
    if (_disposed || _skipped) return;
    _holds.remove(FilmHold.user);
    _show(i.clamp(0, chapters.length - 1));
  }

  /// Leaves the film: stops and calls [onSkip].
  void skip() {
    if (_disposed || _skipped) return;
    _skipped = true;
    _sync();
    _notify();
    onSkip?.call();
  }

  /// From the first chapter again.
  void restart() {
    if (_disposed) return;
    _finished = false;
    _skipped = false;
    _holds.remove(FilmHold.user);
    _show(0);
  }

  /// Swaps in [chapters]. With the same ids in the same order (new wording
  /// after a language change, say) the film carries on where it is;
  /// otherwise it starts over from the first chapter.
  void updateChapters(List<FilmChapter> chapters) {
    assert(chapters.isNotEmpty, 'A film needs at least one chapter');
    if (_disposed || identical(chapters, _chapters)) return;
    final same =
        chapters.length == _chapters.length &&
        [
          for (var i = 0; i < chapters.length; i++)
            chapters[i].id == _chapters[i].id,
        ].every((b) => b);
    _chapters = List.unmodifiable(chapters);
    if (same) {
      _notify();
      return;
    }
    _finished = false;
    _skipped = false;
    _show(0);
    _leftAt.clear();
  }

  /// Tells the film what the system asks for. [reduceMotion] is
  /// `MediaQuery.disableAnimations`, [accessibleNavigation] is
  /// `MediaQuery.accessibleNavigation` (a screen reader or switch control is
  /// on). The player calls this for you.
  void updateAccessibility({
    required bool reduceMotion,
    required bool accessibleNavigation,
  }) {
    if (_disposed) return;
    if (reduceMotion == _reduceMotion &&
        accessibleNavigation == _accessibleNavigation) {
      return;
    }
    final wasSettled = _reduceMotion;
    _reduceMotion = reduceMotion;
    _accessibleNavigation = accessibleNavigation;
    if (_reduceMotion) {
      if (!_finished && !_skipped) _anim.value = 1;
    } else if (wasSettled && !_finished && !_skipped) {
      // Motion is back: play the chapter on screen from its start.
      _anim.value = 0;
    }
    _sync();
    // A chapter that was waiting for Next moves on now that the film may.
    if (autoAdvance &&
        _anim.value >= 1 &&
        !_finished &&
        !_skipped &&
        _holds.isEmpty) {
      _chapterEnded();
    }
    _notify();
  }

  // ------------------------------------------------------------- internal

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      handleLifecycle(state);

  void _setHold(FilmHold reason, bool on) {
    if (_disposed) return;
    final changed = on ? _holds.add(reason) : _holds.remove(reason);
    if (!changed) return;
    _sync();
    _notify();
  }

  /// Ticks exactly when something should move.
  void _sync() {
    if (_disposed) return;
    final tick =
        !_finished &&
        !_skipped &&
        !_reduceMotion &&
        _holds.isEmpty &&
        _anim.value < 1;
    if (tick && !_anim.isAnimating) {
      _anim.forward();
    } else if (!tick && _anim.isAnimating) {
      _anim.stop();
    }
  }

  void _show(int i) {
    final changed = i != _index;
    if (changed) _leftAt[_index] = _anim.value;
    _index = i;
    _finished = false;
    _anim.stop();
    _anim.duration = chapter.duration;
    _anim.value = _reduceMotion ? 1 : 0;
    _sync();
    _notify();
    if (changed) onChapterChanged?.call(i);
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (_finished || _skipped || _reduceMotion) return;
    if (autoAdvance) {
      _chapterEnded();
    } else {
      // Rests on the finished picture until the reader goes on.
      _notify();
    }
  }

  void _chapterEnded() {
    if (isLast) {
      _complete(automatic: true);
    } else {
      _show(_index + 1);
    }
  }

  void _complete({required bool automatic}) {
    _finished = true;
    _anim.stop();
    // Rest on the finished picture, also when Next cut the chapter short.
    _anim.value = 1;
    _sync();
    _notify();
    onComplete?.call();
    // The callback may have closed the film.
    if (_disposed) return;
    if (automatic && loop && !_skipped) {
      _finished = false;
      _show(0);
    }
  }

  /// Listeners hear about a change at once, or after the frame when it
  /// happens while widgets build (the player calls [updateAccessibility]
  /// from `didChangeDependencies`).
  void _notify() {
    if (_disposed) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_observesLifecycle) WidgetsBinding.instance.removeObserver(this);
    _anim.dispose();
    super.dispose();
  }
}
