/// "What's new" once after an update (#670).
///
/// One Home card on the first open after an update that added catalog
/// features ("New in this update: X, Y and Z", opening Search filtered to
/// New). Its moment is the release now running
/// (`lib/features/discover/whats_new.dart` fires it), so it shows once per
/// update and never on a fresh install. Tapping it does not stop the next
/// update's card ([Intro.perMoment]); two dismissals in a row do.
///
/// Each entry's id must be listed in `AnalyticsSchema.introIds`.
library;

import '../intro.dart';
import 'home.dart' show homeCardScreen;

const whatsNewIntros = <Intro>[
  Intro(
    id: 'whats_new',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: "What's new after an update",
    whatsNew: true,
    perMoment: true,
    maxReintros: 0,
  ),
];
