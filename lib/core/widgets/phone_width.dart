import 'package:material_ui/material_ui.dart';

/// Keeps the app a readable column on tablets and wide windows.
///
/// Pulse is laid out for a phone. Stretched across an iPad, rows run so wide
/// that a name and its amount sit a hand-span apart and the card art fills the
/// screen. Past [maxWidth] the whole app, sheets and the floating button
/// included, is centred at [maxWidth] on the page colour, and everything below
/// sees that width as the screen width.
class PhoneWidth extends StatelessWidget {
  const PhoneWidth({super.key, required this.child});

  static const maxWidth = 600.0;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    if (mq.size.width <= maxWidth) return child;
    final side = (mq.size.width - maxWidth) / 2;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Center(
        child: SizedBox(
          width: maxWidth,
          child: MediaQuery(
            data: mq.copyWith(
              size: Size(maxWidth, mq.size.height),
              padding: mq.padding.copyWith(
                left: (mq.padding.left - side).clamp(0, double.infinity),
                right: (mq.padding.right - side).clamp(0, double.infinity),
              ),
              viewPadding: mq.viewPadding.copyWith(
                left: (mq.viewPadding.left - side).clamp(0, double.infinity),
                right: (mq.viewPadding.right - side).clamp(0, double.infinity),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
