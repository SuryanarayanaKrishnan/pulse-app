import 'package:material_ui/material_ui.dart';

/// Draws a film scene at the right moment of its chapter.
///
/// The player hands a scene its chapter's progress (0 to 1, once) and
/// whether the system asks for reduced motion. [builder] gets that progress
/// as a plain number: listened to while the film plays, and held at 1, the
/// finished picture, when [settled]. The intro scenes are timed so that
/// everything has landed well before 1, and the end of a chapter rests on
/// the same frame a reduced-motion viewer sees.
class SceneFrame extends StatelessWidget {
  const SceneFrame({
    super.key,
    required this.progress,
    required this.settled,
    required this.builder,
  });

  final Animation<double> progress;
  final bool settled;
  final Widget Function(BuildContext context, double t) builder;

  @override
  Widget build(BuildContext context) {
    if (settled) return builder(context, 1);
    return AnimatedBuilder(
      animation: progress,
      builder: (context, _) => builder(context, progress.value),
    );
  }
}
