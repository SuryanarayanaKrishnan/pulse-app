/// First-visit walkthroughs and tab tips for each screen (#664).
///
/// Filled in by its own ticket. Each entry's id must be listed in
/// `AnalyticsSchema.introIds`; an intro that replaces an older one keeps
/// that one's id (see `IntroLegacy.sources`) so nothing seen is replayed.
library;

import '../intro.dart';

const walkthroughIntros = <Intro>[];
