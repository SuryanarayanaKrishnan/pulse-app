/// First-visit walkthroughs and tab tips for each screen (#664).
///
/// One walkthrough per session: a screen's walkthrough starts by itself on
/// its first visit only when the scheduler grants the blocking slot. When
/// it does not (this session already had one), the tab's tip shows instead
/// with a "Show me around" button that starts the walkthrough on request.
///
/// A walkthrough never comes back by itself ([Intro.maxReintros] 0): its
/// re-introduction is the tab tip, which comes back like any intro (unused,
/// 21 days later, at most twice) and carries the same "Show me around".
/// The Capture and Plus walkthroughs only run on request ([Intro.contextOnly]
/// with no moment ever signalled): the first runs mid-setup and the second
/// would cover the paywall.
///
/// The ids are the old ones (`walkthrough_<screen>` reads `coach.seen.*`,
/// `tip_<tab>` reads `tips.seen.*`), so nothing already seen is replayed.
/// Each id is listed in `AnalyticsSchema.introIds`; the screens match
/// `CoachScreen` and `TipTab` (a test keeps them in step).
library;

import '../intro.dart';

const walkthroughIntros = <Intro>[
  // ---- Walkthroughs: first visit, never re-run by themselves ----
  Intro(
    id: 'walkthrough_home',
    surface: IntroSurface.walkthrough,
    screen: '/home',
    label: 'Home walkthrough',
    firstVisit: true,
    maxReintros: 0,
  ),
  Intro(
    id: 'walkthrough_budget',
    surface: IntroSurface.walkthrough,
    screen: '/budget',
    label: 'Budget walkthrough',
    firstVisit: true,
    maxReintros: 0,
  ),
  Intro(
    id: 'walkthrough_cards',
    surface: IntroSurface.walkthrough,
    screen: '/cards',
    label: 'Cards walkthrough',
    firstVisit: true,
    maxReintros: 0,
  ),
  Intro(
    id: 'walkthrough_splits',
    surface: IntroSurface.walkthrough,
    screen: '/splits',
    label: 'Splits walkthrough',
    firstVisit: true,
    maxReintros: 0,
  ),
  Intro(
    id: 'walkthrough_wealth',
    surface: IntroSurface.walkthrough,
    screen: '/wealth',
    label: 'Wealth walkthrough',
    firstVisit: true,
    maxReintros: 0,
  ),
  Intro(
    id: 'walkthrough_categories',
    surface: IntroSurface.walkthrough,
    screen: '/categories',
    label: 'Categories walkthrough',
    firstVisit: true,
    maxReintros: 0,
  ),
  Intro(
    id: 'walkthrough_vault',
    surface: IntroSurface.walkthrough,
    screen: '/legacy',
    label: 'Family vault walkthrough',
    firstVisit: true,
    maxReintros: 0,
  ),
  // On request only.
  Intro(
    id: 'walkthrough_capture',
    surface: IntroSurface.walkthrough,
    screen: '/apple-pay-setup',
    label: 'Apple Pay capture walkthrough',
    contextOnly: true,
    maxReintros: 0,
  ),
  Intro(
    id: 'walkthrough_plus',
    surface: IntroSurface.walkthrough,
    screen: '/plus',
    label: 'Pulse Plus walkthrough',
    contextOnly: true,
    maxReintros: 0,
  ),

  // ---- Tab tips: light, and the walkthroughs' re-introduction ----
  Intro(
    id: 'tip_home',
    surface: IntroSurface.tip,
    screen: '/home',
    label: 'Home tip',
    firstVisit: true,
    light: true,
  ),
  Intro(
    id: 'tip_budget',
    surface: IntroSurface.tip,
    screen: '/budget',
    label: 'Budget tip',
    firstVisit: true,
    light: true,
  ),
  Intro(
    id: 'tip_cards',
    surface: IntroSurface.tip,
    screen: '/cards',
    label: 'Cards tip',
    firstVisit: true,
    light: true,
  ),
  Intro(
    id: 'tip_splits',
    surface: IntroSurface.tip,
    screen: '/splits',
    label: 'Splits tip',
    firstVisit: true,
    light: true,
  ),
  Intro(
    id: 'tip_wealth',
    surface: IntroSurface.tip,
    screen: '/wealth',
    label: 'Wealth tip',
    firstVisit: true,
    light: true,
  ),
];
