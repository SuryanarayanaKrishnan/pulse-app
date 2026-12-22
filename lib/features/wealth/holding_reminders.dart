/// Re-registers the reminders of deposits, bonds and insurance policies on
/// app open (#549), next to the jewellery and document reminders. Each one
/// is best effort: a failure in one never stops the others or the app.
library;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../insurance/insurance_providers.dart';
import 'bond_providers.dart';
import 'deposit_providers.dart';

Future<void> rescheduleHoldingReminders(WidgetRef ref) async {
  final steps = <String, Future<void> Function()>{
    'Deposit': () => rescheduleDepositReminders(
      ref.read(holdingStoreProvider),
      ref.read(remindersProvider),
    ),
    'Bond': () => ref.read(bondServiceProvider).rescheduleReminders(),
    'Policy': () => ref.read(insuranceServiceProvider).rescheduleAll(),
  };
  for (final MapEntry(key: name, value: run) in steps.entries) {
    try {
      await run();
    } on Object catch (e) {
      debugPrint('$name reminders skipped: $e');
    }
  }
}
