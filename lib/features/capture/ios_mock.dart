import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import 'capture_guide_data.dart';

/// A small, simplified drawing of an iOS Shortcuts screen. It is always drawn
/// in iOS light colours so it looks like the real screen whatever Pulse's own
/// theme is, and the thing to tap is ringed in the accent colour.
class IosMock extends StatelessWidget {
  const IosMock(this.spec, {super.key});
  final MockSpec spec;

  static const _bg = Color(0xFFF2F2F7);
  static const _card = Colors.white;
  static const _label = Color(0xFF111111);
  static const _grey = Color(0xFF8A8A8E);
  static const _blue = Color(0xFF0A84FF);
  static const _sep = Color(0xFFE5E5EA);
  static const _tabs = ['Shortcuts', 'Automation', 'Gallery'];

  @override
  Widget build(BuildContext context) {
    final ring = context.pc.accent;
    return Semantics(
      label: 'Picture of the iPhone screen: ${spec.title ?? ''}',
      excludeSemantics: true,
      child: Container(
        key: const Key('ios_mock'),
        decoration: BoxDecoration(
          color: _bg,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: _sep, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _nav(ring),
            if (spec.search != null) ...[
              const SizedBox(height: 8),
              _ringed(
                spec.highlightSearch,
                ring,
                Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE3E3E8),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.search_rounded, size: 18, color: _grey),
                      const SizedBox(width: 6),
                      Text(
                        spec.search!,
                        style: const TextStyle(color: _label, fontSize: 15),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (spec.rows.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: _card,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < spec.rows.length; i++) ...[
                      if (i > 0)
                        const Divider(height: 1, indent: 14, color: _sep),
                      _row(spec.rows[i], ring),
                    ],
                  ],
                ),
              ),
            ],
            if (spec.caption != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    spec.caption!,
                    style: const TextStyle(color: _grey, fontSize: 12),
                  ),
                ),
              ),
            if (spec.button != null) ...[
              const SizedBox(height: 12),
              _ringed(
                spec.highlightButton,
                ring,
                Container(
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _blue,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    spec.button!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (spec.tab != null) _tabBar(ring) else const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  Widget _ringed(bool on, Color ring, Widget child) {
    if (!on) return child;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ring, width: 2.5),
        boxShadow: [
          BoxShadow(color: ring.withValues(alpha: 0.35), blurRadius: 10),
        ],
      ),
      child: child,
    );
  }

  Widget _nav(Color ring) => SizedBox(
    height: 34,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Text(
          spec.title ?? '',
          style: const TextStyle(
            color: _label,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (spec.plus)
          Align(
            alignment: Alignment.centerRight,
            child: _ringed(
              spec.highlightPlus,
              ring,
              const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.add_rounded, color: _blue, size: 24),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _row(MockRow r, Color ring) {
    final label = Text(
      r.label,
      style: TextStyle(
        color: r.hint ? _grey.withValues(alpha: 0.6) : _label,
        fontSize: 15,
      ),
      overflow: TextOverflow.ellipsis,
    );
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Flexible(child: label),
          if (r.chip != null) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _blue.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  r.chip!,
                  style: const TextStyle(color: _blue, fontSize: 14),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          const Spacer(),
          if (r.value != null)
            Text(r.value!, style: const TextStyle(color: _grey, fontSize: 15)),
          if (r.check) const Icon(Icons.check_rounded, color: _blue, size: 20),
        ],
      ),
    );
    if (!r.highlight) return row;
    return Padding(
      padding: const EdgeInsets.all(3),
      child: _ringed(true, ring, row),
    );
  }

  Widget _tabBar(Color ring) => Container(
    height: 46,
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: _sep)),
    ),
    child: Row(
      children: [
        for (var i = 0; i < _tabs.length; i++)
          Expanded(
            child: Center(
              child: _ringed(
                spec.highlightTab && i == 1,
                ring,
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Text(
                    _tabs[i],
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: spec.tab == i
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: spec.tab == i ? _blue : _grey,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
