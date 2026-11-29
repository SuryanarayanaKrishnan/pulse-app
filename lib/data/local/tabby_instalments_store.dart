import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/tabby_instalments.dart';
import 'database.dart';
import 'ids.dart';

const _key = 'tabby_instalments.v1';

Future<List<InstalmentPlan>> loadInstalmentPlans(PulseDatabase db) async {
  final raw = await db.setting(_key);
  if (raw == null) return [];
  try {
    return [
      for (final j in jsonDecode(raw) as List)
        ?InstalmentPlan.fromJson(j),
    ];
  } on Object {
    return [];
  }
}

Future<void> saveInstalmentPlans(
  PulseDatabase db,
  List<InstalmentPlan> plans,
) => db.putSetting(_key, jsonEncode([for (final p in plans) p.toJson()]));

/// Adds a purchase split into instalments. Returns the new plan.
Future<InstalmentPlan> addInstalmentPlan(
  PulseDatabase db, {
  required String merchant,
  required int totalMinor,
  required CalDate first,
  int count = 4,
  int? everyDays,
}) async {
  final plan = InstalmentPlan(
    id: newId(),
    merchant: merchant.trim().isEmpty ? 'Tabby' : merchant.trim(),
    items: splitInstalments(
      totalMinor: totalMinor,
      first: first,
      count: count,
      everyDays: everyDays,
    ),
  );
  await saveInstalmentPlans(db, [...await loadInstalmentPlans(db), plan]);
  return plan;
}

Future<void> deleteInstalmentPlan(PulseDatabase db, String id) async {
  final all = await loadInstalmentPlans(db);
  await saveInstalmentPlans(db, [
    for (final p in all)
      if (p.id != id) p,
  ]);
}

/// One tap on an instalment: paid by hand, or put back to unpaid.
Future<void> setInstalmentPaid(
  PulseDatabase db,
  String planId,
  int index, {
  required bool paid,
  required CalDate today,
}) async {
  final all = await loadInstalmentPlans(db);
  await saveInstalmentPlans(db, [
    for (final p in all)
      if (p.id != planId || index < 0 || index >= p.items.length)
        p
      else
        p.withItems([
          for (var i = 0; i < p.items.length; i++)
            i == index
                ? (paid
                      ? p.items[i].copyWith(paidOn: today)
                      : p.items[i].copyWith(unpay: true))
                : p.items[i],
        ]),
  ]);
}

/// Marks instalments paid from payments to Tabby that Pulse captured: a debit
/// whose merchant names Tabby, for the instalment's amount, near its due
/// date. Returns the plans after matching (already saved).
Future<List<InstalmentPlan>> autoMarkInstalments(PulseDatabase db) async {
  final plans = await loadInstalmentPlans(db);
  final open = plans.where((p) => !p.done).toList();
  if (open.isEmpty) return plans;
  var from = open.first.items.first.dueOn, to = from;
  for (final p in open) {
    for (final i in p.items) {
      if (i.paid) continue;
      if (i.dueOn < from) from = i.dueOn;
      if (i.dueOn > to) to = i.dueOn;
    }
  }
  final lo = from.addDays(-instalmentMatchDays),
      hi = to.addDays(instalmentMatchDays + 1);
  final rows =
      await (db.select(db.transactions)..where(
            (t) =>
                t.deletedAt.isNull() &
                t.direction.equals('debit') &
                t.postedAt.isBiggerOrEqualValue(
                  DateTime(lo.year, lo.month, lo.day),
                ) &
                t.postedAt.isSmallerThanValue(
                  DateTime(hi.year, hi.month, hi.day),
                ),
          ))
          .get();
  final payments = [
    for (final t in rows)
      if ('${t.merchantRaw} ${t.merchantNormalized}'.toLowerCase().contains(
        'tabby',
      ))
        InstalmentPayment(
          txId: t.id,
          amountMinor: t.amountMinor,
          on: CalDate(t.postedAt.year, t.postedAt.month, t.postedAt.day),
        ),
  ];
  final next = matchInstalmentPayments(plans, payments);
  await saveInstalmentPlans(db, next);
  return next;
}
