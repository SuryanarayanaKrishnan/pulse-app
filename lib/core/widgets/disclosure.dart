import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    this.storageKey,
    this.headerPadding = EdgeInsets.zero,
  });

  final String title;

  /// Current values inside, e.g. "AED · Due dates · Face ID on".
  final String summary;
  final Widget? leading;
  final List<Widget> children;
  final bool initiallyExpanded;

  /// When set, open or closed is remembered on this phone per section
  /// (`disclosure.<storageKey>` in shared preferences), so a section a
  /// person opened stays open next time. Wiped with every other preference
  /// by "Erase everything on this phone".
  final String? storageKey;

  /// Insets for the header row only, so a section can sit at the page
  /// gutter while its children (row groups, cards) keep their own insets.
  final EdgeInsetsGeometry headerPadding;

  /// Open or closed per [storageKey] for this run of the app, so a section
  /// that a long list rebuilds as it scrolls back into view comes back as
  /// it was on its first frame, with no jump while the stored value loads.
  static final Map<String, bool> _session = {};

  /// Forgets every remembered section (with "Erase everything on this
  /// phone", which also clears the stored copies).
  static void forgetAll() => _session.clear();

  @override
  State<DisclosureSection> createState() => _DisclosureSectionState();
}

class _DisclosureSectionState extends State<DisclosureSection> {
  late bool _expanded =
      DisclosureSection._session[widget.storageKey] ?? widget.initiallyExpanded;

  /// Set once the person taps, so a slow read never undoes their tap.
  bool _touched = false;

  String? get _prefKey =>
      widget.storageKey == null ? null : 'disclosure.${widget.storageKey}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final key = _prefKey;
    if (key == null) return;
    if (DisclosureSection._session.containsKey(widget.storageKey)) return;
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getBool(key);
      if (v == null || _touched) return;
      DisclosureSection._session[widget.storageKey!] = v;
      if (mounted && v != _expanded) setState(() => _expanded = v);
    } catch (_) {
      // No storage (tests, private mode): keep the default.
    }
  }

  Future<void> _save(bool v) async {
    final key = _prefKey;
    if (key == null) return;
    DisclosureSection._session[widget.storageKey!] = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(key, v);
    } catch (_) {}
  }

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
              _touched = true;
              setState(() => _expanded = !_expanded);
              _save(_expanded);
            },
            child: ConstrainedBox(
              // Same 52pt row rhythm as ListRow; comfortably over the
              // 44pt minimum target.
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.md)
                    .add(widget.headerPadding),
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
