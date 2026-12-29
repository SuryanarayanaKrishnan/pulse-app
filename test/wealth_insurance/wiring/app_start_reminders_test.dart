import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/insurance_service.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/insurance_store.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/wealth/bond_providers.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/holding_reminders.dart';

/// On app open, deposit, bond and policy reminders are registered again
/// (after a reboot or a restore), next to the jewellery and document ones.
void main() {
  testWidgets('app start re-registers deposit, bond and policy reminders', (
    tester,
  ) async {
    final prev = AppClock.source;
    AppClock.source = () => DateTime.utc(2026, 12, 22, 6);
    addTearDown(() => AppClock.source = prev);
    final holdings = MemoryHoldingStore();
    final fd = await holdings.saveHolding(
      ManualHolding(
        id: '',
        kind: DepositMeta.kind,
        name: 'Test Bank',
        meta: const DepositMeta(
          bank: 'Test Bank',
          principalMinor: 10000000,
          rateBps: 500,
          startOn: CalDate(2026, 6, 1),
          maturesOn: CalDate(2027, 3, 1),
        ).toJson(),
      ),
    );
    final bond = await holdings.saveHolding(
      ManualHolding(
        id: '',
        kind: BondMeta.kind,
        name: 'Example Finance',
        meta: const BondMeta(
          faceValueMinor: 100000,
          units: 5,
          couponRateBps: 600,
          maturesOn: CalDate(2028, 1, 1),
        ).toJson(),
      ),
    );
    final policies = MemoryInsuranceStore();
    final p = await policies.savePolicy(
      const InsurancePolicy(
        id: '',
        kind: PolicyKind.health,
        insurer: 'Example Health',
        renewsOn: CalDate(2027, 6, 1),
      ),
    );
    final reminders = RecordingReminders();
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          holdingStoreProvider.overrideWithValue(holdings),
          insuranceStoreProvider.overrideWithValue(policies),
          remindersProvider.overrideWithValue(reminders),
        ],
        child: Consumer(
          builder: (_, r, _) {
            ref = r;
            return const SizedBox();
          },
        ),
      ),
    );
    await rescheduleHoldingReminders(ref);

    final ids = reminders.scheduled.keys.toSet();
    expect(
      ids,
      containsAll([
        for (final d in depositReminderDays) depositNotificationId(fd.id, d),
      ]),
    );
    expect(ids, contains(bondReminderId(bond.id)));
    expect(ids, containsAll(InsuranceService.reminderIds(p.id)));
    expect(ids, hasLength(depositReminderDays.length + 1 + 3));
  });
}
