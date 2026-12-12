import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

/// Asks before something that is hard to take back: delete, remove, leave,
/// replace, sign out. Resolves to true only when [confirm] is pressed.
///
/// One look everywhere: the safe choice on the left in the normal text
/// colour, the [confirm] choice on the right in red when [destructive], on
/// the app's raised surface in light and dark. At large text the dialog
/// scrolls instead of cutting its message off, and the two buttons stack.
Future<bool?> confirmAction(
  BuildContext context, {
  required String title,
  String? message,
  required String confirm,
  String cancel = 'Cancel',
  bool destructive = true,
  Key? confirmKey,
  Key? cancelKey,
}) => showDialog<bool>(
  context: context,
  builder: (ctx) => ConfirmDialog(
    title: title,
    message: message,
    confirm: confirm,
    cancel: cancel,
    destructive: destructive,
    confirmKey: confirmKey,
    cancelKey: cancelKey,
  ),
);

class ConfirmDialog extends StatelessWidget {
  const ConfirmDialog({
    super.key,
    required this.title,
    this.message,
    required this.confirm,
    this.cancel = 'Cancel',
    this.destructive = true,
    this.confirmKey,
    this.cancelKey,
  });

  final String title;
  final String? message;
  final String confirm;
  final String cancel;
  final bool destructive;
  final Key? confirmKey;
  final Key? cancelKey;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tt = context.tt;
    final button = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: Space.md),
      ),
      textStyle: WidgetStatePropertyAll(tt.titleSmall),
    );
    return AlertDialog(
      scrollable: true,
      backgroundColor: c.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      title: Text(title, style: tt.titleLarge),
      content: message == null
          ? null
          : Text(
              message!,
              style: tt.bodyMedium!.copyWith(color: c.textSecondary),
            ),
      actionsOverflowButtonSpacing: Space.xs,
      actions: [
        TextButton(
          key: cancelKey,
          style: button.copyWith(
            foregroundColor: WidgetStatePropertyAll(c.textPrimary),
          ),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancel),
        ),
        TextButton(
          key: confirmKey,
          style: button.copyWith(
            foregroundColor: WidgetStatePropertyAll(
              destructive ? c.negative : c.accent,
            ),
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirm),
        ),
      ],
    );
  }
}
