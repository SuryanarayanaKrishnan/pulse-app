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
final ownLedgerIntros = introEnvironmentProvider.overrideWith(
  OwnLedgerIntroEnvironment.new,
);
