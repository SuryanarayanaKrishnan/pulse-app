/// How Wealth splits what you own into chart slices (#549): never more than
/// nine, so every slice keeps a colour of its own.
library;

import 'package:material_ui/material_ui.dart' show Color;

import '../../data/models.dart' show AssetKind;
import 'wealth_icons.dart';

/// One slice of the allocation chart: a kind, or kinds grouped together.
class AllocationSlice {
  const AllocationSlice(this.label, this.value, this.kinds);
  final String label;
  final double value;
  final List<AssetKind> kinds;

  /// The kind whose colour the slice wears; null for the grouped "Other".
  AssetKind? get colourKind => label == _otherLabel ? null : kinds.first;
}

const _otherLabel = 'Other';

/// The most slices one chart shows: eight palette colours plus the neutral
/// grey, so every slice keeps a colour of its own (chart_palette_test).
const maxAllocationSlices = 9;

/// The allocation chart's slices, biggest first, never more than
/// [maxAllocationSlices]. Past that, retirement and insurance value share
/// one slice, then the smallest kinds fold into "Other".
List<AllocationSlice> wealthAllocation(Map<AssetKind, double> sums) {
  var slices = [
    for (final e in sums.entries)
      if (e.key != AssetKind.liability && e.value > 0)
        AllocationSlice(e.key.label, e.value, [e.key]),
  ]..sort((a, b) => b.value.compareTo(a.value));
  if (slices.length > maxAllocationSlices) {
    final ret = slices.where(
      (s) =>
          s.kinds.single == AssetKind.retirement ||
          s.kinds.single == AssetKind.insuranceValue,
    );
    if (ret.length == 2) {
      final merged = AllocationSlice(
        'Retirement and insurance',
        ret.fold(0.0, (a, s) => a + s.value),
        [AssetKind.retirement, AssetKind.insuranceValue],
      );
      slices = [...slices.where((s) => !ret.contains(s)), merged]
        ..sort((a, b) => b.value.compareTo(a.value));
    }
  }
  if (slices.length > maxAllocationSlices) {
    final named = slices.where((s) => s.kinds.first != AssetKind.other);
    final keep = named.take(maxAllocationSlices - 1).toList();
    final rest = slices.where((s) => !keep.contains(s)).toList();
    slices = [
      ...keep,
      AllocationSlice(_otherLabel, rest.fold(0.0, (a, s) => a + s.value), [
        for (final s in rest) ...s.kinds,
      ]),
    ];
  }
  return slices;
}

/// A distinct colour for each slice, each kind in its own palette colour
/// where it can (the one its tile icon wears); "Other" in the neutral.
Map<AllocationSlice, Color> allocationColors(
  List<AllocationSlice> slices, {
  required bool dark,
}) {
  final byKind = assetKindColors([
    for (final s in slices) s.colourKind ?? AssetKind.other,
  ], dark: dark);
  return {for (final s in slices) s: byKind[s.colourKind ?? AssetKind.other]!};
}
