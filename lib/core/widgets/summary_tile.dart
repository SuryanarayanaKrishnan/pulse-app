import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import 'pressable.dart';
import 'rows.dart';

/// One tile of a summary grid: what it is, the number that matters, and how
/// it moved. Tap it to see everything behind it. Flat: no border, no shadow.
class SummaryTile extends StatelessWidget {
  const SummaryTile({
    super.key,
    required this.icon,
    required this.label,
    required String this.value,
    this.caption,
    this.deltaPct,
    this.onTap,
    this.captionColor,
    this.valueColor,
    this.labelMaxLines = 1,
  });

  /// A tile that is a doorway rather than a number: icon, name, one quiet line.
  const SummaryTile.link({
    super.key,
    required this.icon,
    required this.label,
    this.caption,
    this.captionColor,
    required this.onTap,
    this.labelMaxLines = 2,
  }) : valueColor = null,
       value = null,
       deltaPct = null;

  final IconData icon;
  final String label;

  /// Lines the label may take before it ellipsises. Card names need two:
  /// one line cuts "Emirates NBD Cur…" and "Mashreq Cashba…" so two cards
  /// from one bank cannot be told apart (#440). The height for every line
  /// is reserved, so values stay aligned across a row of tiles.
  final int labelMaxLines;

  /// The headline: an amount or a count.
  final String? value;

  /// A quiet line under the value ("3 pieces", "Add one").
  final String? caption;

  /// Percent up or down; null shows nothing.
  final double? deltaPct;

  /// Null makes the tile a plain readout.
  final VoidCallback? onTap;

  /// Colour of the headline, for a state (over budget, a gain).
  final Color? valueColor;

  /// Overrides the quiet colour of [caption] (a warning, say).
  final Color? captionColor;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final d = deltaPct;
    final box = Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconWell(icon),
          const SizedBox(height: Space.md),
          _Label(
            label,
            maxLines: labelMaxLines,
            link: value == null,
            // Only a value tile that opted into extra label lines reserves
            // their height; link tiles keep their existing rhythm.
            reserve: value != null && labelMaxLines > 1,
          ),
          const SizedBox(height: Space.xs),
          if (value != null)
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value!,
                style: PulseTheme.amount(valueColor ?? c.textPrimary, size: 22),
                maxLines: 1,
              ),
            ),
          if (value != null) const SizedBox(height: 2),
          if (d != null)
            Text(
              _pct(d),
              style: context.tt.bodySmall!.copyWith(
                color: d >= 0 ? c.positive : c.negative,
                fontWeight: FontWeight.w600,
              ),
            )
          else
            Text(
              caption ?? ' ',
              style: context.tt.bodySmall!.copyWith(color: captionColor),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
    return Semantics(
      button: onTap != null,
      label:
          '$label${value == null ? '' : ', $value'}${d == null ? '' : ', ${_pct(d)}'}',
      excludeSemantics: true,
      child: onTap == null ? box : Pressable(onTap: onTap, child: box),
    );
  }

  static String _pct(double v) =>
      '${v >= 0 ? '+' : '−'}${v.abs().toStringAsFixed(1)}%';
}

/// A tile label with room reserved for every line it may use, so a
/// one-line label and a two-line label in the same row still put their
/// values on the same baseline. The reservation scales with text size.
class _Label extends StatelessWidget {
  const _Label(
    this.text, {
    required this.maxLines,
    required this.link,
    required this.reserve,
  });
  final String text;
  final int maxLines;
  final bool link;
  final bool reserve;

  @override
  Widget build(BuildContext context) {
    final style = link ? context.tt.titleSmall! : context.tt.bodyMedium!;
    final line = MediaQuery.textScalerOf(context)
        .scale((style.fontSize ?? 15) * (style.height ?? 1.35));
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: reserve ? line * maxLines : 0),
      child: Align(
        alignment: Alignment.topLeft,
        child: Text(
          text,
          style: style,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// Two tiles per row, even height.
class SummaryGrid extends StatelessWidget {
  const SummaryGrid({super.key, required this.tiles});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
    child: Column(
      children: [
        for (var i = 0; i < tiles.length; i += 2) ...[
          if (i > 0) const SizedBox(height: Space.md),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[i]),
                const SizedBox(width: Space.md),
                Expanded(
                  child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox(),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}
