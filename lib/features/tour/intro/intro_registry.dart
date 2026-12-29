/// Every intro the scheduler knows, built from one file per area so work in
/// parallel only adds a file under `areas/` and one line here.
///
/// The order is the order of preference within each kind (see
/// `intro_picker.dart`): areas listed first win ties.
library;

import 'areas/home.dart';
import 'areas/plus.dart';
import 'areas/walkthroughs.dart';
import 'areas/wealth.dart';
import 'areas/whats_new.dart';
import 'intro.dart';

/// Area lists in order. Add a new area here (one line).
const introAreas = <List<Intro>>[
  whatsNewIntros,
  homeIntros,
  walkthroughIntros,
  wealthIntros,
  plusIntros,
];

/// All intros, in order. Throws in debug builds when two share an id.
List<Intro> buildIntroRegistry([List<List<Intro>> areas = introAreas]) {
  final all = [for (final a in areas) ...a];
  assert(() {
    final ids = <String>{};
    for (final i in all) {
      if (!ids.add(i.id)) throw StateError('Duplicate intro id: ${i.id}');
    }
    return true;
  }());
  return List.unmodifiable(all);
}

final introRegistry = buildIntroRegistry();

/// The registered intro with [id], or null.
Intro? introById(String id, [List<Intro>? intros]) {
  for (final i in intros ?? introRegistry) {
    if (i.id == id) return i;
  }
  return null;
}
