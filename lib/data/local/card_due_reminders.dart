import 'package:flutter/foundation.dart';

import '../../core/engine/due_reminders.dart';
import '../../core/engine/tabby_instalments.dart';
import 'tabby_instalments_store.dart';
import 'card_dues_store.dart';
import 'database.dart';
import 'reminders.dart';
import '../../core/utils/app_clock.dart';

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
  }) : _clock = clock ?? AppClock.now;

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
      if (plan.isNotEmpty) await _askPermissionOnce();
      for (final r in plan) {
        await reminders.schedule(
          id: r.notificationId,
          title: r.title,
          body: r.body,
          at: r.at,
        );
      }
      await _rescheduleInstalments();
      return plan;
    } on Object catch (e) {
      debugPrint('Card due reminders not planned: $e');
      return const [];
    }
  }

  /// Asked once, the first time there is something to remind about.
  Future<void> _askPermissionOnce() async {
    if (await db.setting(_askedKey) != null) return;
    await db.putSetting(_askedKey, '1');
    await reminders.requestPermission();
  }

  /// Removes a plan and its pending reminders.
  Future<void> deletePlan(InstalmentPlan p) async {
    for (var i = 0; i < p.items.length; i++) {
      for (final o in instalmentReminderOffsets) {
        await reminders.cancel(instalmentNotificationId(p.id, i, o));
      }
    }
    await deleteInstalmentPlan(db, p.id);
  }

  /// Tabby pay-in-4: settle what captured payments paid, then plan the
  /// reminders for what is still open.
  Future<void> _rescheduleInstalments() async {
    final plans = await autoMarkInstalments(db);
    for (final p in plans) {
      for (var i = 0; i < p.items.length; i++) {
        for (final o in instalmentReminderOffsets) {
          await reminders.cancel(instalmentNotificationId(p.id, i, o));
        }
      }
    }
    final ahead = planInstalmentReminders(plans, _clock());
    if (ahead.isNotEmpty) await _askPermissionOnce();
    for (final r in ahead) {
      await reminders.schedule(
        id: r.notificationId,
        title: r.title,
        body: r.body,
        at: r.at,
      );
    }
  }
}
