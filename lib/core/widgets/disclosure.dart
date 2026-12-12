import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'haptics.dart';
import 'pressable.dart';

/// Progressive disclosure (#342): a calm default surface, depth one tap
/// away. The header row always says what is inside (title + summary of
/// the current values), so nothing is hidden beyond findability — a
/// person can tell whether they need to open it without opening it.
///
/// Use for customisation and secondary preferences: immensely
/// customisable, never cluttered. Primary actions and anything a person
/// needs on first read stay outside a disclosure.
class DisclosureSection extends StatefulWidget {
  const DisclosureSection({
    super.key,
    required this.title,
    required this.summary,
    required this.children,
    this.leading,
    this.initiallyExpanded = false,
  });

  final String title;

  /// Current values inside, e.g. "AED · Due dates · Face ID on".
  final String summary;
  final Widget? leading;
  final List<Widget> children;
  final bool initiallyExpanded;

  @override
  State<DisclosureSection> createState() => _DisclosureSectionState();
}

class _DisclosureSectionState extends State<DisclosureSection> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          container: true,
          button: true,
          expanded: _expanded,
          label: '${widget.title}. ${widget.summary}',
          child: Pressable(
            onTap: () {
              Haptics.tap();
              setState(() => _expanded = !_expanded);
            },
            child: ConstrainedBox(
              // Same 52pt row rhythm as ListRow; comfortably over the
              // 44pt minimum target.
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.md),
                child: Row(
                  children: [
                    if (widget.leading != null) ...[
                      widget.leading!,
                      const SizedBox(width: Space.md),
                    ],
                    Expanded(
                      // The header label already says title + summary;
                      // excluded here so a screen reader says it once.
                      child: ExcludeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.title,
                              style: context.tt.bodyLarge,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.summary,
                              style: context.tt.bodySmall,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.xs),
                    AnimatedRotation(
                      turns: _expanded ? 0.25 : 0,
                      duration: Motion.base,
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: c.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: Motion.base,
          curve: Motion.curve,
          alignment: Alignment.topCenter,
          child: _expanded
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.children,
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
