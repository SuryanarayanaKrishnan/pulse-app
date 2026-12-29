import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/env/env.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../../core/analytics/analytics.dart';
import '../auth/session.dart';
import '../demo/demo_mode.dart';
import '../film/film_chapter.dart';
import '../film/film_player.dart';
import '../film/film_routes.dart';

/// The first thing a new install shows after the launch screen (#214): the
/// Pulse logo, the intro film (#676) in the hero area, a note that the demo
/// is made-up money, and three pinned choices. The main button starts with
/// the person's own money (setup comes first, surya 2026-12-07); the demo on
/// made-up money is the second choice (#426). With a backend, a quiet link
/// goes straight to sign-in for people who already have an account. Shown
/// once: a returning launch opens on Home.
///
/// The film plays by itself only on a new install that was not opened by a
/// link ([SessionController.introFilmPending]). Anyone else, an upgrade
/// closed on this page included, gets the summary in words and a "Watch the
/// intro" link: the film is never forced on them. Skip swaps the film for
/// the same summary. The three choices stay pinned and work at any moment
/// of the film.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  /// The logo's size once it has moved into place. It starts at the launch
  /// screen's size and shrinks as it moves, so the film has the room.
  static const logoSize = 56.0;

  /// The film is never shorter than this; on a small phone with large text
  /// the page scrolls instead.
  static const minFilmHeight = 300.0;

  /// Nor taller than this, on a tall phone.
  static const maxFilmHeight = 560.0;

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  /// The logo starts where the launch screen drew it (the middle of the
  /// screen, at launch size) and moves up into place while the words fade
  /// in, so the native launch screen hands over without a jump.
  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  final _logo = GlobalKey();
  Offset? _from;
  bool _busy = false;

  /// The film is in the hero area (false: the summary in words).
  late bool _film;

  /// Whether the film in the hero started by itself.
  late bool _autoplay;

  /// Bumped to start the film again from "Watch the intro".
  int _take = 0;

  List<FilmChapter>? _chapters;
  FilmTracker? _tracker;

  @override
  void initState() {
    super.initState();
    final session = ref.read(sessionProvider);
    _film = _autoplay = session.introFilmPending && !session.openedByLink;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chapters ??= ref.read(introFilmChaptersProvider)(
      context,
      FilmSource.welcome,
    );
  }

  void _measure() {
    if (!mounted) return;
    final box = _logo.currentContext?.findRenderObject() as RenderBox?;
    final size = MediaQuery.sizeOf(context);
    final at = box == null || !box.hasSize
        ? null
        : box.localToGlobal(box.size.center(Offset.zero));
    setState(() {
      _from = at == null ? Offset.zero : size.center(Offset.zero) - at;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _in.value = 1;
    } else {
      _in.forward();
    }
    if (_film) _startTracking();
  }

  void _startTracking() {
    _tracker = FilmTracker(
      ref.read(analyticsProvider),
      film: FilmKind.intro,
      source: FilmSource.welcome,
      chapters: _chapters!,
    )..started();
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  void _filmSkipped(int at) {
    _tracker?.skipped(at);
    ref.read(sessionProvider).finishIntroFilm();
    setState(() => _film = false);
  }

  void _filmCompleted() {
    _tracker?.completed();
    ref.read(sessionProvider).finishIntroFilm();
  }

  void _watch() {
    Haptics.tap();
    setState(() {
      _film = _autoplay = true;
      _take++;
    });
    _startTracking();
  }

  void _lookAround() {
    if (_busy) return;
    Haptics.tap();
    ref.read(sessionProvider).finishWelcome();
  }

  /// Straight to the person's own money: setup, or sign-in first when this
  /// build has accounts.
  Future<void> _start() => _signIn();

  Future<void> _signIn() async {
    if (_busy) return;
    setState(() => _busy = true);
    Haptics.tap();
    await leaveDemo(ref, DemoAction.start);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final session = ref.read(sessionProvider);
    final measured = _from != null;
    return Scaffold(
      backgroundColor: c.bg,
      body: Opacity(
        // One frame of plain background while the logo is measured: the
        // same colour as the launch screen, so nothing flashes.
        opacity: measured ? 1 : 0,
        child: SafeArea(
          child: AnimatedBuilder(
            animation: _in,
            builder: (context, _) {
              final move = Curves.easeInOutCubic.transform(_in.value);
              final words = Curves.easeOut.transform(
                ((_in.value - .35) / .65).clamp(0.0, 1.0),
              );
              // The words and the film scroll when they must; the three
              // choices stay pinned at the bottom, so on a small phone
              // (iPhone SE) "Start with my money" and the demo are always
              // in reach without scrolling, at any moment of the film.
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) => SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: box.maxHeight),
                          child: _Body(
                            box: box,
                            logo: Transform.translate(
                              offset: (_from ?? Offset.zero) * (1 - move),
                              child: Transform.scale(
                                scale:
                                    1 +
                                    (PulseLogo.launchSize /
                                                WelcomeScreen.logoSize -
                                            1) *
                                        (1 - move),
                                child: PulseLogo(
                                  key: _logo,
                                  size: WelcomeScreen.logoSize,
                                ),
                              ),
                            ),
                            words: words,
                            appName: Env.appName,
                            hero: _film
                                ? FilmPlayer(
                                    key: ValueKey('welcome_film_$_take'),
                                    chapters: _chapters!,
                                    autoplay: _autoplay,
                                    onSkip: () =>
                                        _filmSkipped(_tracker?.current ?? 0),
                                    onComplete: _filmCompleted,
                                    onChapterChanged: (i) {
                                      if (i == 0) _tracker?.restarted();
                                      _tracker?.chapter(i);
                                    },
                                  )
                                : null,
                            chapters: _chapters!,
                            onWatch: _watch,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Opacity(
                    opacity: words,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.gutter,
                        Space.sm,
                        Space.gutter,
                        Space.gutter,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PrimaryButton(
                            key: const Key('welcome_start'),
                            label: 'Start with my money',
                            onPressed: _busy ? null : _start,
                          ),
                          const SizedBox(height: Space.sm),
                          TextAction(
                            'Look around the demo first',
                            key: const Key('welcome_demo'),
                            color: c.accent,
                            onTap: _busy ? null : _lookAround,
                          ),
                          if (session.requireSignIn) ...[
                            const SizedBox(height: Space.sm),
                            TextAction(
                              'I have an account. Sign in',
                              key: const Key('welcome_sign_in'),
                              color: c.textSecondary,
                              onTap: _busy ? null : _signIn,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The scrolling part of the page: logo and title, the hero (the film, or
/// the summary in words), and the note that the demo is made up. The film
/// takes the room the rest leaves, within [WelcomeScreen.minFilmHeight] and
/// [WelcomeScreen.maxFilmHeight].
class _Body extends StatelessWidget {
  const _Body({
    required this.box,
    required this.logo,
    required this.words,
    required this.appName,
    required this.hero,
    required this.chapters,
    required this.onWatch,
  });

  final BoxConstraints box;
  final Widget logo;
  final double words;
  final String appName;

  /// The film, or null for the summary.
  final Widget? hero;
  final VoidCallback onWatch;

  /// The film's chapters, to size the hero so each picture has room.
  final List<FilmChapter> chapters;

  /// The film's own bar above the picture: progress, pause and Skip.
  static const _filmChrome = Space.sm + Space.md + FilmPlayer.minTarget;

  static const _side = Space.xl;

  String get _title => 'Welcome to $appName';

  String get _note =>
      'Want to look first? The demo uses made-up sample money, and nothing '
      'in it is yours.';

  TextStyle _titleStyle(BuildContext context) =>
      DefaultTextStyle.of(context).style.merge(context.tt.headlineMedium);

  TextStyle _noteStyle(BuildContext context) => DefaultTextStyle.of(context)
      .style
      .merge(context.tt.bodySmall!.copyWith(color: context.pc.textSecondary));

  double _measure(
    BuildContext context,
    String text,
    TextStyle style,
    double width,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout(maxWidth: width);
    final h = painter.height;
    painter.dispose();
    return h;
  }

  /// The tallest title, caption and link of any chapter, as the film lays
  /// them out at [width] (the film's own side margins taken off).
  double _filmWords(BuildContext context, double width) {
    final title = DefaultTextStyle.of(context).style
        .merge(context.tt.headlineSmall);
    final caption = DefaultTextStyle.of(context).style
        .merge(context.tt.bodyLarge!.copyWith(color: context.pc.textSecondary));
    final inner = (width - 2 * Space.xl).clamp(0.0, double.infinity);
    var most = 0.0;
    for (final c in chapters) {
      final h =
          _measure(context, c.title, title, inner) +
          Space.sm +
          _measure(context, c.caption, caption, inner) +
          (c.action == null ? 0 : Space.xs + FilmPlayer.minTarget);
      if (h > most) most = h;
    }
    return most;
  }

  /// The film's height. It takes the room the title and the note leave,
  /// and grows (the page then scrolls, the choices stay pinned) until every
  /// chapter's picture fits beside its words, as on a small phone. When
  /// the text is so large that no picture would fit within
  /// [WelcomeScreen.maxFilmHeight], the film shows its words alone and
  /// takes only the room they need.
  double _filmHeight(BuildContext context) {
    final width = (box.maxWidth - 2 * _side).clamp(0.0, double.infinity);
    final titleWidth = (width - WelcomeScreen.logoSize - Space.md).clamp(
      0.0,
      double.infinity,
    );
    final header = [
      WelcomeScreen.logoSize,
      _measure(context, _title, _titleStyle(context), titleWidth),
    ].reduce((a, b) => a > b ? a : b);
    final note = _measure(context, _note, _noteStyle(context), width);
    final rest = Space.xl + header + Space.lg + Space.lg + note + Space.lg;
    final left = box.maxHeight - rest;
    final words = _filmChrome + _filmWords(context, box.maxWidth);
    final withPicture = words + 3 * Space.lg + FilmPlayer.minSceneHeight;
    if (withPicture <= WelcomeScreen.maxFilmHeight) {
      return left.clamp(
        withPicture < WelcomeScreen.minFilmHeight
            ? WelcomeScreen.minFilmHeight
            : withPicture,
        WelcomeScreen.maxFilmHeight,
      );
    }
    return left.clamp(words + 2 * Space.lg, WelcomeScreen.maxFilmHeight);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final film = hero;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(_side, Space.xl, _side, 0),
          child: Row(
            children: [
              logo,
              const SizedBox(width: Space.md),
              Expanded(
                child: Opacity(
                  opacity: words,
                  child: Semantics(
                    header: true,
                    child: Text(
                      _title,
                      key: const Key('welcome_title'),
                      style: _titleStyle(context),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.lg),
        Opacity(
          opacity: words,
          child: film != null
              ? SizedBox(
                  key: const Key('welcome_film'),
                  height: _filmHeight(context),
                  child: film,
                )
              : Padding(
                  key: const Key('welcome_summary'),
                  padding: const EdgeInsets.symmetric(horizontal: _side),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Your budget, your cards and your splits in one '
                        'place. $appName fills itself in from your bank '
                        'texts, Wallet taps and statements, and tells you '
                        'which card to pay with.',
                        style: context.tt.bodyLarge!.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                      const SizedBox(height: Space.xs),
                      _WatchIntro(onTap: onWatch),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: Space.lg),
        Opacity(
          opacity: words,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(_side, 0, _side, Space.lg),
            child: Text(
              _note,
              key: const Key('welcome_demo_note'),
              style: _noteStyle(context),
            ),
          ),
        ),
      ],
    );
  }
}

/// "Watch the intro": plays the film in the hero area again.
class _WatchIntro extends StatelessWidget {
  const _WatchIntro({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      button: true,
      label: 'Watch the intro',
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        key: const Key('welcome_watch_intro'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.play_circle_outline_rounded,
                size: 22,
                color: c.accent,
              ),
              const SizedBox(width: Space.sm),
              Flexible(
                child: Text(
                  'Watch the intro',
                  style: context.tt.titleSmall!.copyWith(color: c.accent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Pulse app icon, drawn: a heartbeat line landing on a coral dot on the
/// green tile (assets/brand/icon_light.svg and icon_dark.svg). The native
/// launch screens show the same tile at [launchSize].
class PulseLogo extends StatelessWidget {
  const PulseLogo({super.key, this.size = launchSize});
  final double size;

  /// The size of the logo on the iOS and Android launch screens, in points.
  static const launchSize = 96.0;

  @override
  Widget build(BuildContext context) {
    final dark = context.pc.isDark;
    return Semantics(
      label: 'Pulse',
      image: true,
      child: CustomPaint(
        size: Size.square(size),
        painter: _LogoPainter(dark: dark),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  _LogoPainter({required this.dark});
  final bool dark;

  // Brand colours from the app icon, not chart or status tokens.
  static const _lightTop = Color(0xFF1FC088);
  static const _lightBottom = Color(0xFF075A41);
  static const _darkTop = Color(0xFF0E5A42);
  static const _darkBottom = Color(0xFF05261D);
  static const _dot = Color(0xFFFF7E5F);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 1024;
    final rect = Offset.zero & size;
    // The iOS icon corner: about 22.4% of the side.
    final tile = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.width * .224),
    );
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark ? [_darkTop, _darkBottom] : [_lightTop, _lightBottom],
        ).createShader(rect),
    );
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.5, -.7),
          radius: .7,
          colors: dark
              ? [
                  const Color(0xFF4FD9AE).withValues(alpha: .22),
                  const Color(0x004FD9AE),
                ]
              : [Colors.white.withValues(alpha: .28), const Color(0x00FFFFFF)],
        ).createShader(rect),
    );
    canvas.save();
    canvas.scale(s);
    canvas.translate(0, -30);
    final line = Path()
      ..moveTo(205, 570)
      ..lineTo(365, 570)
      ..lineTo(448, 340)
      ..lineTo(578, 748)
      ..lineTo(655, 530)
      ..lineTo(700, 530);
    canvas.drawPath(
      line,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 76
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(const Offset(812, 530), 58, Paint()..color = _dot);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.dark != dark;
}
