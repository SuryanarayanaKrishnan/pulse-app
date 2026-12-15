import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'primary_button.dart';

/// Section title. 32pt above (the section rhythm), 4pt below.
class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.title, {
    super.key,
    this.action,
    this.onAction,
    this.top = Space.section,
  });
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(Space.gutter, top, Space.gutter, Space.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: context.tt.titleLarge!.copyWith(
                color: context.tabInk(strength: 0.6),
              ),
              // With a trailing action the title stays on one line:
              // "Your cards" + "Compare cards" wrapped to two lines at
              // phone width, growing the header past the action's 44pt
              // tap height and pushing the wallet stack down under the
              // floating pill, whose shortcut then ate the card tap.
              // Without an action a long title may still wrap at large
              // text; the semantics header always reads in full.
              maxLines: action == null ? 2 : 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (action != null) TextAction(action!, onTap: onAction),
      ],
    ),
  );
}
