import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.compact = false,
  });
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  /// For an empty list under a hero card, where the card already says what
  /// the screen is: no big icon and screen-margin padding, so the action
  /// sits higher, clear of the floating "Say it" button (#695).
  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
    padding: compact
        ? const EdgeInsets.fromLTRB(
            Space.gutter,
            Space.xl,
            Space.gutter,
            Space.xl,
          )
        : const EdgeInsets.all(Space.xxl),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!compact) ...[
          Icon(icon, color: context.pc.textTertiary, size: 40),
          const SizedBox(height: Space.lg),
        ],
        Text(title, style: context.tt.titleMedium, textAlign: TextAlign.center),
        const SizedBox(height: Space.sm),
        Text(
          message,
          style: context.tt.bodyMedium,
          textAlign: TextAlign.center,
        ),
        if (action != null) ...[const SizedBox(height: Space.xl), action!],
      ],
    ),
  );
}
