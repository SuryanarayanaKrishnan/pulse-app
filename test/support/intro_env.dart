import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:pulse/features/tour/intro/intro_legacy.dart';
import 'package:pulse/features/tour/intro/intro_scheduler.dart';

/// The real intro environment, except that the app is treated as running on
/// the person's own ledger. Widget tests that pump the app over the mock
/// repository (no ledger) count as sample data, where the scheduler never
/// shows an intro; override with this to see walkthroughs and tab tips.
class OwnLedgerIntroEnvironment extends LiveIntroEnvironment {
  OwnLedgerIntroEnvironment(super.ref);

  @override
  bool get sampleData => false;
}

/// `introEnvironmentProvider` overridden with [OwnLedgerIntroEnvironment].
/// Use it alone where the test already fakes the old settings store
/// (`introLegacyPrefsProvider`, or `SharedPreferences.setMockInitialValues`
/// as `launchApp` does); otherwise use [introTestOverrides].
final ownLedgerIntros = introEnvironmentProvider.overrideWith(
  OwnLedgerIntroEnvironment.new,
);

/// Everything a widget test needs for intros to show: the person's own
/// ledger, and the old settings store in memory. Without the latter the
/// scheduler waits on `SharedPreferences` (no plugin in a widget test) and
/// stays loading, so no walkthrough or tip ever shows.
List<Override> introTestOverrides([MemoryLegacyPrefs? prefs]) => [
  ownLedgerIntros,
  introLegacyPrefsProvider.overrideWithValue(prefs ?? MemoryLegacyPrefs()),
];
