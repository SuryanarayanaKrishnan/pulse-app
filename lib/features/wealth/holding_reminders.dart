/// Re-registers the reminders of deposits, bonds and insurance policies on
/// app open (#549), next to the jewellery and document reminders. Each one
/// is best effort: a failure in one never stops the others or the app.
///
/// Each kind first clears the reminders of items that are no longer saved
/// and finishes a delete that a kill cut off (#600, #601); policies saved
/// for monthly get their fund set up again and any premium a kill left
/// outside it filed back in (#603, #604).
library;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../data/premium_service.dart' show PremiumKeys;
import '../../data/providers.dart';
import '../insurance/insurance_providers.dart';
import '../insurance/premium_providers.dart';
import 'bond_providers.dart';
import 'deposit_providers.dart';

Future<void> rescheduleHoldingReminders(WidgetRef ref) =>
    rescheduleHoldingRemindersWith(ref.read);

/// [rescheduleHoldingReminders] for any reader (a [WidgetRef]'s or a
/// [ProviderContainer]'s `read`).
Future<void> rescheduleHoldingRemindersWith(
  T Function<T>(ProviderListenable<T> provider) read,
) async {
  final steps = <String, Future<void> Function()>{
    'Deposit': () => read(depositServiceProvider).rescheduleAll(),
    'Bond': () => read(bondServiceProvider).rescheduleReminders(),
    'Policy': () => read(insuranceServiceProvider).rescheduleAll(),
    'Premium fund': () async {
      final saving = (await read(
        insuranceStoreProvider,
      ).policies()).any((p) => p.details[PremiumKeys.fund] == true);
      if (!saving) return;
      await (await read(premiumServiceProvider.future)).repairFunds();
    },
  };
  for (final MapEntry(key: name, value: run) in steps.entries) {
    try {
      await run();
    } on Object catch (e) {
      debugPrint('$name reminders skipped: $e');
    }
  }
}
