// Renewal heads-up scheduling (#285), with a synthetic ledger only.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/engine/valuation.dart' show notificationIdFor;
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/recurring_providers.dart';

import '../support/recurring_fixtures.dart';

void main() {
  late RecordingReminders rec;
  late ProviderContainer container;

  setUp(() {
    AppClock.source = () => DateTime(2026, 11, 14, 8);
    rec = RecordingReminders();
    container = ProviderContainer(
      overrides: [
        repositoryProvider.overrideWithValue(
          MockPulseRepository(latency: Duration.zero),
        ),
        transactionsProvider.overrideWith((ref) async => syntheticLedger()),
        myCardsProvider.overrideWith((ref) async => []),
        recurringTodayProvider.overrideWithValue(fixtureToday),
        kvStoreProvider.overrideWithValue(MemoryKvStore()),
        remindersProvider.overrideWithValue(rec),
        mailRenewalsProvider.overrideWith((ref) async => const []),
      ],
    );
  });
  tearDown(() {
    container.dispose();
    AppClock.source = DateTime.now;
  });

  test('a heads-up 3 days before, with the amount and the card', () async {
    await container.read(rescheduleSubscriptionRemindersProvider)();
    // FitBox Gym renews on 28 Nov: the heads-up comes on 25 Nov at 9:00.
    final gym = rec.scheduled.values.singleWhere(
      (r) => r.$1.startsWith('FitBox Gym'),
    );
    expect(gym.$1, 'FitBox Gym renews in 3 days');
    expect(gym.$2, startsWith('AED 349 on Test account.'));
    expect(gym.$3, DateTime(2026, 11, 25, 9));
  });

  test('"Renewal heads-up" off in Settings: none is set', () async {
    await container.read(rescheduleSubscriptionRemindersProvider)();
    expect(rec.scheduled, isNotEmpty);
    await container.read(renewalHeadsUpProvider.notifier).set(false);
    expect(rec.scheduled, isEmpty);
    // Remembered, and on again brings them back.
    container.invalidate(renewalHeadsUpProvider);
    expect(await container.read(renewalHeadsUpProvider.future), isFalse);
    await container.read(renewalHeadsUpProvider.notifier).set(true);
    expect(
      rec.scheduled.keys,
      contains(notificationIdFor('sub-renew:fitbox gym')),
    );
  });
}
