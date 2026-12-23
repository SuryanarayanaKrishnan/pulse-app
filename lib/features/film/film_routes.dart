import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/analytics/analytics.dart';
import '../../core/entitlement/tier_copy.dart';
import '../../core/router/router.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../tour/intro/intro_scheduler.dart';
import 'film_chapter.dart';
import 'intro_chapters.dart';
import 'film_player.dart';
import 'plus_film.dart';

/// Where the films show (#676): the intro film on the Welcome page and at
/// [Routes.filmIntro] (and [Routes.tour]), the Pulse Plus film at
/// [Routes.filmPlus], opened from the intro's last chapter, the paywall and
/// Settings. Each film reports opt-in analytics through [FilmTracker].

/// Which film.
enum FilmKind {
  intro,
  plus;

  /// The analytics name (AnalyticsSchema.films).
  String get key => name;
}

/// Where a film was opened. The names are the analytics values
/// (AnalyticsSchema.filmSources).
enum FilmSource {
  welcome,
  settings,
  paywall,
  tour,

  /// The intro film's "See what Plus adds".
  intro;

  /// The source named in an address's `from`, or [settings].
  static FilmSource parse(String? name) =>
      values.where((s) => s.name == name).firstOrNull ?? settings;
}

/// "A short film, about 40 seconds": how long [chapters] play, to the
/// nearest five seconds.
String filmLengthLabel(List<FilmChapter> chapters) {
  final secs = chapters.fold(0, (a, c) => a + c.duration.inSeconds);
  final rounded = ((secs / 5).round() * 5).clamp(5, 600);
  return 'A short film, about $rounded seconds';
}

/// Whether [path] is one of the full-screen films.
bool isFilmRoute(String path) =>
    path == Routes.filmIntro || path == Routes.filmPlus;

/// The address that opens [film] from [source].
String filmLocation(FilmKind film, FilmSource source) => Uri(
  path: film == FilmKind.intro ? Routes.filmIntro : Routes.filmPlus,
  queryParameters: {'from': source.name},
).toString();

/// Builds the intro film for a place it is shown ([source]), with the
/// context it plays in.
typedef IntroFilmBuilder = List<FilmChapter> Function(
  BuildContext context,
  FilmSource source,
);

/// The intro film: what Pulse does (#673, #674), then what Pulse Plus adds
/// (#675). [source] is where it plays, so "See what Plus adds" reports it.
List<FilmChapter> introFilm(BuildContext context, FilmSource source) => [
  ...introChapters(context),
  morePlusChapter(
    context,
    onSeePlus: (context) => openPlusFilmFromIntro(context, source),
  ),
];

/// The intro film's chapters. Tests override it with a short film.
final introFilmChaptersProvider = Provider<IntroFilmBuilder>(
  (ref) => introFilm,
);

/// The Plus film's chapters. Tests override it with a short film.
final plusFilmChaptersProvider =
    Provider<List<FilmChapter> Function(BuildContext context)>(
      (ref) => plusChapters,
    );

/// "See what Plus adds" in the intro film: opens the Plus film over it.
void openPlusFilmFromIntro(BuildContext context, FilmSource source) {
  ProviderScope.containerOf(
    context,
    listen: false,
  ).read(analyticsProvider).track(AnalyticsEvent.filmPlusTapped(source.name));
  context.push(filmLocation(FilmKind.plus, FilmSource.intro));
}

/// Reports one film's opt-in analytics: started, each chapter as it comes
/// up, skipped (with the chapter), completed. Only fixed ids are sent; the
/// schema drops anything else.
class FilmTracker {
  FilmTracker(
    this._analytics, {
    required this.film,
    required this.source,
    required List<FilmChapter> chapters,
  }) : _ids = [for (final c in chapters) c.id];

  final Analytics _analytics;
  final FilmKind film;
  final FilmSource source;
  final List<String> _ids;
  int? _last;
  bool _started = false;

  String _id(int i) => _ids[i.clamp(0, _ids.length - 1)];

  /// The chapter last reported as on screen.
  int get current => _last ?? 0;

  /// The film started playing, on its first chapter.
  void started() {
    if (_started) return;
    _started = true;
    _analytics.track(
      AnalyticsEvent.filmStarted(film: film.key, source: source.name),
    );
    chapter(0);
  }

  /// Chapter [i] came up. Reported once each time it comes up.
  void chapter(int i) {
    if (_last == i) return;
    _last = i;
    _analytics.track(
      AnalyticsEvent.filmChapterViewed(film: film.key, chapter: _id(i)),
    );
  }

  void skipped(int i) => _analytics.track(
    AnalyticsEvent.filmSkipped(film: film.key, chapter: _id(i)),
  );

  void completed() => _analytics.track(AnalyticsEvent.filmCompleted(film.key));

  /// Played again from the start: the first chapter counts again.
  void restarted() => _last = null;
}

/// A film full screen, at [Routes.filmIntro] or [Routes.filmPlus].
///
/// Skip closes it. At the end it rests on the last chapter with a button to
/// leave: "Back to Plus" when it came from the paywall, otherwise "Done".
/// With reduced motion or a screen reader the film's own last button is
/// that button. No intro, tip or prompt opens over it while it plays.
class FilmRouteScreen extends ConsumerStatefulWidget {
  const FilmRouteScreen({super.key, required this.film, required this.source});

  final FilmKind film;
  final FilmSource source;

  @override
  ConsumerState<FilmRouteScreen> createState() => _FilmRouteScreenState();
}

class _FilmRouteScreenState extends ConsumerState<FilmRouteScreen> {
  List<FilmChapter>? _chapters;
  late FilmTracker _tracker;
  IntroPromptHold? _hold;
  bool _finished = false;
  int _index = 0;

  String get _doneLabel => widget.source == FilmSource.paywall
      ? 'Back to $kPaidTierShortName'
      : 'Done';

  @override
  void initState() {
    super.initState();
    try {
      _hold = ref.read(introProvider.notifier).holdPrompt('film');
    } catch (_) {
      // No intro scheduler in this scope (a bare screen in a test).
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_chapters != null) return;
    final chapters = widget.film == FilmKind.intro
        ? ref.read(introFilmChaptersProvider)(context, widget.source)
        : ref.read(plusFilmChaptersProvider)(context);
    _chapters = chapters;
    _tracker = FilmTracker(
      ref.read(analyticsProvider),
      film: widget.film,
      source: widget.source,
      chapters: chapters,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tracker.started();
    });
  }

  @override
  void dispose() {
    _hold?.release();
    super.dispose();
  }

  void _leave() => context.popOrHome();

  void _skip() {
    _tracker.skipped(_index);
    _leave();
  }

  void _complete() {
    _tracker.completed();
    final manual =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    // With reduced motion or a screen reader the last button was "Done"
    // (or "Back to Plus"): the person chose to leave.
    if (manual) {
      _leave();
    } else {
      setState(() => _finished = true);
    }
  }

  void _chapterChanged(int i) {
    if (i == 0 && _index != 0) _tracker.restarted();
    _index = i;
    _tracker.chapter(i);
    if (_finished) setState(() => _finished = false);
  }

  @override
  Widget build(BuildContext context) {
    final chapters = _chapters!;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: FilmPlayer(
                key: const Key('film_route_player'),
                chapters: chapters,
                skipLabel: _finished ? 'Close' : 'Skip',
                doneLabel: _doneLabel,
                onSkip: _finished ? _leave : _skip,
                onComplete: _complete,
                onChapterChanged: _chapterChanged,
              ),
            ),
            if (_finished)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  0,
                  Space.gutter,
                  Space.lg,
                ),
                child: PrimaryButton(
                  key: const Key('film_route_done'),
                  label: _doneLabel,
                  onPressed: _leave,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
