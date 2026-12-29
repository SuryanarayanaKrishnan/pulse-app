/// Home: the "worth knowing" cards (#663).
///
/// One intro per card in `lib/features/tour/nudge_catalog.dart`, with the
/// card's own id after `card_` (the id older builds kept under
/// `nudge.rec.<id>`, so nothing seen is replayed). The words, the icon,
/// where it opens and when it applies stay with the card; how often it may
/// show is decided here and by the scheduler: at most one intro a day, two
/// re-intros 21 days apart while the feature is unused.
///
/// Each id is listed in `AnalyticsSchema.introIds`; a test keeps this list
/// in step with the cards.
library;

import '../intro.dart';

/// Where the cards live.
const homeCardScreen = '/home';

const homeIntros = <Intro>[
  // Contextual: only when the data says so, and they jump the queue.
  Intro(
    id: 'card_cap_near',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Cashback cap nearly used',
    contextOnly: true,
    // Once per card per cap cycle; two dismissals in a row turn it off.
    perMoment: true,
  ),
  Intro(
    id: 'card_shared_cap',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'One cap for both of you',
    contextOnly: true,
    maxReintros: 0,
  ),
  // The queue, in order.
  Intro(
    id: 'card_which_card',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Best card, before you pay',
  ),
  Intro(
    id: 'card_statements',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Check a statement',
  ),
  Intro(
    id: 'card_review',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Quick review',
  ),
  Intro(
    id: 'card_roundups',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Round up to save',
  ),
  Intro(
    id: 'card_combos',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Card combos',
  ),
  Intro(
    id: 'card_recurring',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Bills and subscriptions',
  ),
  Intro(
    id: 'card_goals',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Save toward something',
  ),
  Intro(
    id: 'card_reports',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Where the month went',
  ),
  Intro(
    id: 'card_household',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Share with a partner',
  ),
  Intro(
    id: 'card_ask_pulse',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Ask Pulse',
  ),
  Intro(
    id: 'card_backup',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Back up your data',
  ),
  // "Did you know": at most one every few days, once nothing else is due.
  Intro(
    id: 'card_vault',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Family vault',
    spotlight: true,
  ),
  Intro(
    id: 'card_salary_plan',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Salary day plan',
    spotlight: true,
  ),
  Intro(
    id: 'card_benefits',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Benefits wallet',
    spotlight: true,
  ),
  Intro(
    id: 'card_automations',
    surface: IntroSurface.homeCard,
    screen: homeCardScreen,
    label: 'Auto-sort',
    spotlight: true,
  ),
];
