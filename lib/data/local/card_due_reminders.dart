import 'package:flutter/foundation.dart';

import '../../core/engine/due_reminders.dart';
import 'card_dues_store.dart';
import 'database.dart';
import 'reminders.dart';

/// Plans the phone notifications before each card's payment is due.
///
/// Safe to call often (app open, after a statement, after a payment was
/// captured): each call cancels the old reminders and schedules the current
/// ones, so a bill paid in the meantime simply loses its reminders.
const _askedKey = 'card_dues.permission_asked';

class CardDueReminderService {
  CardDueReminderService({
    required this.db,
    required this.reminders,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final PulseDatabase db;
  final Reminders reminders;
  final DateTime Function() _clock;

  /// Returns what was scheduled.
  Future<List<DueReminder>> reschedule() async {
    try {
      final loaded = await loadDueInputs(db);
      for (final id in loaded.allIds) {
        for (final o in dueReminderOffsets) {
          await reminders.cancel(dueNotificationId(id, o));
        }
      }
      final plan = planDueReminders(loaded.cards, _clock());
      if (plan.isNotEmpty && await db.setting(_askedKey) == null) {
        // Asked once, the first time there is a bill to remind about.
        await db.putSetting(_askedKey, '1');
        await reminders.requestPermission();
      }
      for (final r in plan) {
        await reminders.schedule(
          id: r.notificationId,
          title: r.title,
          body: r.body,
          at: r.at,
        );
      }
      return plan;
    } on Object catch (e) {
      debugPrint('Card due reminders not planned: $e');
      return const [];
    }
  }
}
