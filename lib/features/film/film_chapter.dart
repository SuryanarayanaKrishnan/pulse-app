import 'package:material_ui/material_ui.dart';

/// Draws one chapter's picture.
///
/// [progress] runs from 0 to 1 once over the chapter's duration; it stops
/// while the film is paused or held. When [settled] is true (the system
/// asks for reduced motion) [progress] holds at 1 and never ticks: draw the
/// finished picture and nothing that moves. The builder is not called every
/// frame (only when the player itself rebuilds, such as on Pause), so listen
/// to [progress] yourself with an [AnimatedBuilder] or a painter's
/// `repaint`. A chapter that is leaving keeps the value it had.
typedef FilmSceneBuilder = Widget Function(
  BuildContext context,
  Animation<double> progress,
  bool settled,
);

/// One chapter of a film: a short animated picture with a title and a
/// caption, played for [duration].
@immutable
class FilmChapter {
  const FilmChapter({
    required this.id,
    required this.title,
    required this.caption,
    required this.scene,
    required this.description,
    this.duration = defaultDuration,
    this.action,
  }) : assert(id != ''),
       assert(title != ''),
       assert(description != '');

  /// How long a chapter plays when none is given.
  static const defaultDuration = Duration(seconds: 5);

  /// Stable key for analytics and tests, such as `auto_capture`.
  final String id;

  /// Short headline, read by screen readers as a header.
  final String title;

  /// One or two sentences under the title. Scales with the system text
  /// size and is the only thing left when the text is very large.
  final String caption;

  /// The picture. See [FilmSceneBuilder].
  final FilmSceneBuilder scene;

  /// What a screen reader says for the picture: what it shows, in plain
  /// words, without repeating the title or the caption.
  final String description;

  /// How long the chapter plays before the film moves on by itself.
  final Duration duration;

  /// A link under the caption, such as "See what Plus adds". Null for none.
  final FilmAction? action;
}

/// A link a chapter offers under its caption. The player draws it as a
/// text button of at least 48dp, read after the caption.
@immutable
class FilmAction {
  const FilmAction({required this.label, required this.onPressed, this.key})
    : assert(label != '');

  final String label;

  /// Runs with the player's own context, so it can open a route.
  final void Function(BuildContext context) onPressed;

  /// Finds the button in tests.
  final Key? key;
}
