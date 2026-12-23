/// Screens that have a walkthrough.
///
/// Whether a walkthrough was seen, and whether it may start now, is the
/// intro scheduler's (`introProvider`, #661 and #664): each screen's
/// walkthrough is the intro [CoachScreen.introId] (`walkthrough_<key>`),
/// which reads and writes the old `coach.seen.<key>` flag, so an update
/// replays nothing already seen.
library;

enum CoachScreen {
  home('home', '/home'),
  budget('budget', '/budget'),
  cards('cards', '/cards'),
  splits('splits', '/splits'),
  wealth('wealth', '/wealth'),
  categories('categories', '/categories'),
  vault('vault', '/legacy'),
  capture('capture', '/apple-pay-setup'),
  plus('plus', '/plus');

  const CoachScreen(this.key, this.path);
  final String key;

  /// The route this walkthrough lives on (the scheduler's `screen`).
  final String path;

  /// The scheduler's id for this screen's walkthrough.
  String get introId => 'walkthrough_$key';

  /// The screen whose walkthrough has [introId], or null.
  static CoachScreen? byIntroId(String introId) {
    for (final s in values) {
      if (s.introId == introId) return s;
    }
    return null;
  }

  /// The screen with [key], or null.
  static CoachScreen? byKey(String key) {
    for (final s in values) {
      if (s.key == key) return s;
    }
    return null;
  }
}
