import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/haptics.dart';
import '../../core/widgets/pressable.dart';
import '../../core/widgets/primary_button.dart';
import 'film_chapter.dart';
import 'film_controller.dart';
import 'film_kit.dart';

/// Plays a film (#671): chapters of animated pictures drawn from the app's
/// own widgets, with a title and a caption each, shown like a short video.
///
/// * A segmented progress bar, one segment per chapter, with the coral head
///   from the logo.
/// * A visible Pause / Play button (WCAG 2.2.2: content moves for more than
///   five seconds), press and hold the picture to pause, tap its forward
///   half (right, or left in right-to-left languages) to go on and the other
///   half to go back, or swipe.
/// * Skip, top right, at all times.
/// * Reduced motion: finished stills, nothing ticks, a Next button. A screen
///   reader on: the film never moves on by itself; a Next button, the title
///   read as a header, then the caption, then a description of the picture.
/// * Large text: captions grow with the system text, the picture keeps its
///   proportions and shrinks; above 2x text, or when the picture would be
///   under [minSceneHeight] tall, only the captions are shown.
///
/// It fills the space it is given, so it can sit in a hero area or fill a
/// screen ([FilmScreen]). Pass [chapters] and the callbacks, or your own
/// [controller] (whose callbacks are then used instead).
class FilmPlayer extends StatefulWidget {
  const FilmPlayer({
    super.key,
    this.chapters,
    this.controller,
    this.onSkip,
    this.onComplete,
    this.onChapterChanged,
    this.loop = false,
    this.autoplay = true,
    this.skipLabel = 'Skip',
    this.nextLabel = 'Next',
    this.doneLabel = 'Done',
  }) : assert(
         (chapters == null) != (controller == null),
         'Give either chapters or a controller',
       ),
       assert(
         controller == null ||
             (onSkip == null &&
                 onComplete == null &&
                 onChapterChanged == null &&
                 !loop &&
                 autoplay),
         'With your own controller, set callbacks, loop and autoplay on it',
       );

  /// The chapters to play, when the player makes its own controller.
  final List<FilmChapter>? chapters;

  /// Your own controller, to drive the film from outside.
  final FilmController? controller;

  /// Skip was pressed. The host decides where to go.
  final VoidCallback? onSkip;

  /// The last chapter ended (by itself, or by Next / Done).
  final VoidCallback? onComplete;

  final ValueChanged<int>? onChapterChanged;

  /// Start again after the last chapter (a film in a hero area).
  final bool loop;

  /// Start playing at once. When false the film waits on Play.
  final bool autoplay;

  final String skipLabel;

  /// The button that moves on when the film does not do so by itself.
  final String nextLabel;

  /// That button on the last chapter, such as "Get started".
  final String doneLabel;

  /// Below this height the picture is dropped and only the words remain.
  static const minSceneHeight = 160.0;

  /// Above this text scale only the words remain.
  static const maxSceneTextScale = 2.0;

  /// The height it takes where nothing bounds it, such as in a list.
  static const unboundedHeight = 480.0;

  /// Every control is at least this big (Android's 48dp).
  static const minTarget = 48.0;

  @override
  State<FilmPlayer> createState() => _FilmPlayerState();
}

class _FilmPlayerState extends State<FilmPlayer> with TickerProviderStateMixin {
  FilmController? _own;
  FilmController? _listening;
  final _progress = <int, _ChapterProgress>{};

  FilmController get _ctl => widget.controller ?? _own!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    final reader = MediaQuery.accessibleNavigationOf(context);
    if (widget.controller == null && _own == null) {
      _own = _makeController(reduce: reduce, reader: reader);
    }
    _listen();
    _ctl.updateAccessibility(
      reduceMotion: reduce,
      accessibleNavigation: reader,
    );
  }

  FilmController _makeController({
    required bool reduce,
    required bool reader,
  }) => FilmController(
    chapters: widget.chapters!,
    vsync: this,
    loop: widget.loop,
    autoplay: widget.autoplay,
    reduceMotion: reduce,
    accessibleNavigation: reader,
    // Read the widget at call time, so a rebuilt host's callbacks are
    // the ones that run.
    onComplete: () => widget.onComplete?.call(),
    onSkip: () => widget.onSkip?.call(),
    onChapterChanged: (i) => widget.onChapterChanged?.call(i),
  );

  @override
  void didUpdateWidget(FilmPlayer old) {
    super.didUpdateWidget(old);
    if (widget.controller != old.controller) {
      _listening?.removeListener(_changed);
      _listening = null;
      _own?.dispose();
      _own = null;
      _progress.clear();
      final reduce = MediaQuery.disableAnimationsOf(context);
      final reader = MediaQuery.accessibleNavigationOf(context);
      if (widget.controller == null) {
        _own = _makeController(reduce: reduce, reader: reader);
      }
      _listen();
      _ctl.updateAccessibility(
        reduceMotion: reduce,
        accessibleNavigation: reader,
      );
    } else if (_own != null && !identical(widget.chapters, old.chapters)) {
      // A host that rebuilds with the same film keeps its place.
      _own!.updateChapters(widget.chapters!);
    }
  }

  void _listen() {
    if (identical(_listening, _ctl)) return;
    _listening?.removeListener(_changed);
    _listening = _ctl..addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _listening?.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  _ChapterProgress _progressOf(int i) =>
      _progress.putIfAbsent(i, () => _ChapterProgress(_ctl, i));

  // ------------------------------------------------------------- gestures

  double _drag = 0;

  bool get _forwardIsRight => Directionality.of(context) == TextDirection.ltr;

  void _tapAt(Offset local, double width) {
    final right = local.dx >= width / 2;
    Haptics.tap();
    if (right == _forwardIsRight) {
      _ctl.next();
    } else {
      _ctl.previous();
    }
  }

  void _dragEnd(DragEndDetails d, double width) {
    _ctl.release();
    final v = d.primaryVelocity ?? 0;
    final far = _drag.abs() > width * .2;
    final fast = v.abs() > 300;
    if (!far && !fast) return;
    // A swipe against the reading direction brings the next chapter in.
    final leftward = fast ? v < 0 : _drag < 0;
    Haptics.tap();
    if (leftward == _forwardIsRight) {
      _ctl.next();
    } else {
      _ctl.previous();
    }
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final ctl = _ctl;
    final manual = !ctl.autoAdvance;
    final quick = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Motion.base;
    final player = Semantics(
      container: true,
      explicitChildNodes: true,
      child: Column(
        children: [
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: FilmPlayer.maxSceneTextScale,
            child: _TopBar(controller: ctl, skipLabel: widget.skipLabel),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                // Tap zones are for sight; screen readers get the buttons.
                excludeFromSemantics: true,
                onTapUp: (d) => _tapAt(d.localPosition, box.maxWidth),
                onLongPressStart: (_) => ctl.hold(),
                onLongPressEnd: (_) => ctl.release(),
                onLongPressCancel: ctl.release,
                onHorizontalDragStart: (_) {
                  _drag = 0;
                  ctl.hold();
                },
                onHorizontalDragUpdate: (d) => _drag += d.delta.dx,
                onHorizontalDragEnd: (d) => _dragEnd(d, box.maxWidth),
                onHorizontalDragCancel: ctl.release,
                child: _Body(
                  controller: ctl,
                  progressOf: _progressOf,
                  box: box,
                  switchDuration: quick,
                ),
              ),
            ),
          ),
          if (manual)
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: FilmPlayer.maxSceneTextScale,
              child: _ManualNav(
                controller: ctl,
                nextLabel: widget.nextLabel,
                doneLabel: widget.doneLabel,
              ),
            ),
        ],
      ),
    );
    // In a list or other unbounded space, take a sensible size instead of
    // failing to lay out.
    return LayoutBuilder(
      builder: (context, box) {
        if (box.hasBoundedHeight && box.hasBoundedWidth) return player;
        final screen = MediaQuery.sizeOf(context);
        return SizedBox(
          width: box.hasBoundedWidth ? null : screen.width,
          height: box.hasBoundedHeight
              ? null
              : math.min(FilmPlayer.unboundedHeight, screen.height),
          child: player,
        );
      },
    );
  }
}

/// A film that fills the screen, inside the safe area.
class FilmScreen extends StatelessWidget {
  const FilmScreen({
    super.key,
    required this.chapters,
    required this.onSkip,
    this.onComplete,
    this.onChapterChanged,
    this.doneLabel = 'Done',
  });

  final List<FilmChapter> chapters;
  final VoidCallback onSkip;
  final VoidCallback? onComplete;
  final ValueChanged<int>? onChapterChanged;
  final String doneLabel;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: FilmPlayer(
        chapters: chapters,
        onSkip: onSkip,
        onComplete: onComplete,
        onChapterChanged: onChapterChanged,
        doneLabel: doneLabel,
      ),
    ),
  );
}

// -------------------------------------------------------------------------
// Semantic order: title, caption, picture, chapter count, Back / Next,
// Pause, Skip. The content comes first so a screen reader starts on what the
// chapter says; the controls follow.
// -------------------------------------------------------------------------

const _orderTitle = OrdinalSortKey(0);
const _orderCaption = OrdinalSortKey(1);
const _orderAction = OrdinalSortKey(1.5);
const _orderScene = OrdinalSortKey(2);
const _orderProgress = OrdinalSortKey(3);
const _orderBack = OrdinalSortKey(4);
const _orderNext = OrdinalSortKey(5);
const _orderPause = OrdinalSortKey(6);
const _orderSkip = OrdinalSortKey(7);

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller, required this.skipLabel});
  final FilmController controller;
  final String skipLabel;

  @override
  Widget build(BuildContext context) {
    final ctl = controller;
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.sm, 0),
      child: Column(
        children: [
          Semantics(
            sortKey: _orderProgress,
            label: 'Chapter ${ctl.index + 1} of ${ctl.length}',
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(right: Space.sm),
                child: _FilmProgressBar(controller: ctl),
              ),
            ),
          ),
          Row(
            children: [
              if (ctl.settled && !ctl.isFinished)
                // Nothing moves, so there is nothing to pause.
                const SizedBox(height: FilmPlayer.minTarget)
              else
                Semantics(
                  sortKey: _orderPause,
                  child: _RoundIconButton(
                    key: const Key('film_play_pause'),
                    icon: ctl.canPause
                        ? Icons.pause_rounded
                        : ctl.isFinished
                        ? Icons.replay_rounded
                        : Icons.play_arrow_rounded,
                    label: ctl.canPause
                        ? 'Pause'
                        : ctl.isFinished
                        ? 'Play again'
                        : 'Play',
                    onTap: ctl.togglePlay,
                  ),
                ),
              const Spacer(),
              Semantics(
                sortKey: _orderSkip,
                child: _TextButton(
                  key: const Key('film_skip'),
                  label: skipLabel,
                  color: c.textSecondary,
                  onTap: ctl.skip,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.controller,
    required this.progressOf,
    required this.box,
    required this.switchDuration,
  });

  final FilmController controller;
  final Animation<double> Function(int chapter) progressOf;
  final BoxConstraints box;
  final Duration switchDuration;

  static const _side = Space.xl;

  TextStyle _titleStyle(BuildContext context) =>
      DefaultTextStyle.of(context).style.merge(context.tt.headlineSmall);

  TextStyle _captionStyle(BuildContext context) => DefaultTextStyle.of(context)
      .style
      .merge(context.tt.bodyLarge!.copyWith(color: context.pc.textSecondary));

  /// Height [text] takes in [style] at [width], with the system text size.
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

  @override
  Widget build(BuildContext context) {
    final ctl = controller;
    final chapter = ctl.chapter;
    final scaler = MediaQuery.textScalerOf(context);
    final bodySize = context.tt.bodyLarge!.fontSize ?? 17;
    final scale = scaler.scale(bodySize) / bodySize;
    final width = (box.maxWidth - 2 * _side).clamp(0.0, double.infinity);
    final action = chapter.action;
    final words =
        _measure(context, chapter.title, _titleStyle(context), width) +
        Space.sm +
        _measure(context, chapter.caption, _captionStyle(context), width) +
        (action == null ? 0 : Space.xs + FilmPlayer.minTarget);
    // Room left for the picture: gaps above it, between it and the title,
    // and under the caption.
    final sceneRoom = box.maxHeight - words - Space.lg - Space.lg - Space.lg;
    final captionsOnly =
        scale > FilmPlayer.maxSceneTextScale ||
        sceneRoom < FilmPlayer.minSceneHeight;

    final text = _switch(
      Column(
        key: ValueKey('film_words_${ctl.index}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            sortKey: _orderTitle,
            header: true,
            liveRegion: ctl.length > 1,
            child: Text(
              chapter.title,
              key: const Key('film_title'),
              style: _titleStyle(context),
            ),
          ),
          const SizedBox(height: Space.sm),
          Semantics(
            sortKey: _orderCaption,
            child: Text(
              chapter.caption,
              key: const Key('film_caption'),
              style: _captionStyle(context),
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: Space.xs),
            Semantics(
              sortKey: _orderAction,
              child: Builder(
                builder: (context) => _TextButton(
                  key: action.key ?? const Key('film_action'),
                  label: action.label,
                  color: context.pc.accent,
                  // Flush with the caption: the target still reaches 48dp.
                  padding: EdgeInsets.zero,
                  onTap: () => action.onPressed(context),
                ),
              ),
            ),
          ],
        ],
      ),
      alignment: AlignmentDirectional.topStart,
    );

    if (captionsOnly) {
      return SingleChildScrollView(
        key: const Key('film_captions_only'),
        padding: const EdgeInsets.symmetric(
          horizontal: _side,
          vertical: Space.lg,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: width,
            minHeight: (box.maxHeight - 2 * Space.lg).clamp(
              0.0,
              double.infinity,
            ),
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: text,
          ),
        ),
      );
    }

    final i = ctl.index;
    return Padding(
      padding: const EdgeInsets.fromLTRB(_side, Space.lg, _side, Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _switch(
              Semantics(
                key: ValueKey('film_scene_$i'),
                sortKey: _orderScene,
                container: true,
                image: true,
                label: chapter.description,
                // The picture's own numbers and labels move and change as
                // it plays; the description says what it shows instead.
                excludeSemantics: true,
                child: Center(
                  child: _Scene(
                    chapter: chapter,
                    progress: progressOf(i),
                    settled: ctl.settled,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.lg),
          text,
        ],
      ),
    );
  }

  Widget _switch(
    Widget child, {
    AlignmentGeometry alignment = Alignment.center,
  }) => AnimatedSwitcher(
    duration: switchDuration,
    switchInCurve: Motion.curve,
    switchOutCurve: Motion.curve,
    layoutBuilder: (current, previous) =>
        Stack(alignment: alignment, children: [...previous, ?current]),
    transitionBuilder: (child, animation) =>
        _FadeSwap(animation: animation, child: child),
    child: child,
  );
}

/// Calls the chapter's scene builder.
class _Scene extends StatelessWidget {
  const _Scene({
    required this.chapter,
    required this.progress,
    required this.settled,
  });
  final FilmChapter chapter;
  final Animation<double> progress;
  final bool settled;

  @override
  Widget build(BuildContext context) =>
      chapter.scene(context, progress, settled);
}

/// Cross-fade, with the leaving child hidden from screen readers so a
/// header is never read twice mid-swap.
class _FadeSwap extends StatelessWidget {
  const _FadeSwap({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    builder: (context, child) => ExcludeSemantics(
      excluding: animation.status == AnimationStatus.reverse,
      child: child!,
    ),
    child: FadeTransition(opacity: animation, child: child),
  );
}

class _ManualNav extends StatelessWidget {
  const _ManualNav({
    required this.controller,
    required this.nextLabel,
    required this.doneLabel,
  });
  final FilmController controller;
  final String nextLabel;
  final String doneLabel;

  @override
  Widget build(BuildContext context) {
    final ctl = controller;
    final c = context.pc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        0,
        Space.gutter,
        Space.lg,
      ),
      child: Row(
        children: [
          if (!ctl.isFirst)
            Semantics(
              sortKey: _orderBack,
              child: _TextButton(
                key: const Key('film_back'),
                label: 'Back',
                color: c.accent,
                onTap: ctl.previous,
              ),
            ),
          const Spacer(),
          if (!ctl.isFinished)
            Flexible(
              flex: 3,
              child: Semantics(
                sortKey: _orderNext,
                button: true,
                label: ctl.isLast ? doneLabel : nextLabel,
                onTap: ctl.next,
                // PrimaryButton on its own reads its label twice.
                excludeSemantics: true,
                child: PrimaryButton(
                  key: const Key('film_next'),
                  label: ctl.isLast ? doneLabel : nextLabel,
                  expand: false,
                  onPressed: ctl.next,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// An icon in a soft round well, inside a 48dp target.
class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Semantics(
      button: true,
      label: label,
      // The press handler below is hidden with the rest of the subtree, so
      // the action is given here: a screen reader's double tap runs it.
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: SizedBox.square(
          dimension: FilmPlayer.minTarget,
          child: Center(
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 22, color: c.textPrimary),
            ),
          ),
        ),
      ),
    );
  }
}

/// A plain text action inside a target of at least 48dp each way.
class _TextButton extends StatelessWidget {
  const _TextButton({
    super.key,
    required this.label,
    required this.color,
    required this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: Space.md),
  });
  final String label;
  final Color color;
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: FilmPlayer.minTarget,
          minWidth: FilmPlayer.minTarget,
        ),
        child: Padding(
          padding: padding,
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: context.tt.titleSmall!.copyWith(color: color),
            ),
          ),
        ),
      ),
    ),
  );
}

/// One thin segment per chapter: seen chapters filled, the current one
/// filling as it plays, with the coral dot from the logo at its head.
class _FilmProgressBar extends StatelessWidget {
  const _FilmProgressBar({required this.controller});
  final FilmController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return SizedBox(
      key: const Key('film_progress'),
      height: 12,
      width: double.infinity,
      child: CustomPaint(
        painter: _ProgressPainter(
          controller: controller,
          track: Color.lerp(c.border, c.textTertiary, .25)!,
          fill: c.accent,
          head: kBrandCoral,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
      ),
    );
  }
}

class _ProgressPainter extends CustomPainter {
  _ProgressPainter({
    required this.controller,
    required this.track,
    required this.fill,
    required this.head,
    required this.rtl,
  }) : super(repaint: Listenable.merge([controller, controller.progress]));

  final FilmController controller;
  final Color track;
  final Color fill;
  final Color head;
  final bool rtl;

  static const _gap = 4.0;
  static const _bar = 3.0;
  static const _dot = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final n = controller.length;
    final w = (size.width - _gap * (n - 1)) / n;
    if (w <= 0) return;
    final y = size.height / 2;
    final trackPaint = Paint()..color = track;
    final fillPaint = Paint()..color = fill;
    double x(double dx) => rtl ? size.width - dx : dx;
    Offset? headAt;
    for (var i = 0; i < n; i++) {
      final start = i * (w + _gap);
      final f = controller.fillOf(i).clamp(0.0, 1.0);
      RRect bar(double from, double to) => RRect.fromLTRBR(
        rtl ? x(to) : x(from),
        y - _bar / 2,
        rtl ? x(from) : x(to),
        y + _bar / 2,
        const Radius.circular(_bar / 2),
      );
      canvas.drawRRect(bar(start, start + w), trackPaint);
      if (f > 0) canvas.drawRRect(bar(start, start + w * f), fillPaint);
      if (i == controller.index) headAt = Offset(x(start + w * f), y);
    }
    if (headAt != null) {
      canvas.drawCircle(headAt, _dot, Paint()..color = head);
    }
  }

  @override
  bool shouldRepaint(_ProgressPainter old) =>
      old.controller != controller ||
      old.track != track ||
      old.fill != fill ||
      old.head != head ||
      old.rtl != rtl;
}

/// The timeline of one chapter, as its scene sees it: the controller's
/// progress while the chapter is on screen, then held where it was when the
/// chapter left (see [FilmController.sceneValueOf]).
class _ChapterProgress extends Animation<double>
    with AnimationWithParentMixin<double> {
  _ChapterProgress(this._ctl, this.chapter);

  final FilmController _ctl;
  final int chapter;

  @override
  Animation<double> get parent => _ctl.progress;

  @override
  double get value => _ctl.sceneValueOf(chapter);
}
