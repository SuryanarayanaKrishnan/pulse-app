/// Wealth: the new kinds card (#556, #668).
///
/// One card that introduces cars, deposits, bonds, retirement and insurance.
/// It shows on Wealth once its tab tip and walkthrough are done, and comes
/// back once, 30 days later, only while the person has none of these. The
/// words and the drawing are in `lib/features/tour/wealth_intro.dart`.
library;

import '../intro.dart';

const wealthKindsIntroId = 'wealth_kinds';

/// Where the card lives.
const wealthCardScreen = '/wealth';

const wealthIntros = <Intro>[
  Intro(
    id: wealthKindsIntroId,
    surface: IntroSurface.screenCard,
    screen: wealthCardScreen,
    label: 'Cars, deposits, bonds and insurance',
    maxReintros: 1,
    reintroAfter: Duration(days: 30),
  ),
];
