/// Rent, loans and money sent home that the person typed in setup (#724).
/// They are kept with the hand-added recurring payments, so the bills still
/// to come pick them up. These rules keep them from being counted twice once
/// the real payment shows up under another name. Pure and deterministic.
library;

import 'dates.dart';
import 'recurring.dart';

/// The categories a typed bill can be in.
const typedBillCategories = {'rent', 'home_loan', 'car_loan', 'family'};

/// Bank lines for these payments often come in as a transfer, or unsorted.
const _loose = {null, 'other', 'transfer', 'fixed_expenses'};

/// Paid up to this many days before the due day still counts as that bill.
const typedBillEarlyDays = 7;

/// Not seen yet: it stays "still to come" this many days after its day.
const typedBillGraceDays = 5;

/// Within 10% of each other: the same bill (a fee, a rounded amount).
bool sameBillAmount(int a, int b) => (a - b).abs() * 10 <= b;

bool isTypedBill(Series s) =>
    s.manual && typedBillCategories.contains(s.categorySlug);

/// The typed [bill] over one stretch of time: the days it is [due], and the
/// payments that were it ([paid]), each with the due day it was for.
class TypedBillState {
  const TypedBillState(this.due, this.paid);
  final List<CalDate> due;
  final List<({Charge by, CalDate on})> paid;
}

/// The payments among [charges] that were the [bill] due on [due]: one of
/// about its size (its own category or name first, then one nobody sorted),
/// or several in its category that add up to it (rent in two halves, a rent
/// that went up). Empty when it is not paid yet.
List<Charge> _paidFor(
  Series bill,
  CalDate due,
  Iterable<Charge> charges,
  CalDate today,
) {
  final own = <Charge>[], loose = <Charge>[];
  for (final c in charges) {
    if (c.postedOn < due.addDays(-typedBillEarlyDays) ||
        c.postedOn > due.addDays(typedBillGraceDays) ||
        c.postedOn > today) {
      continue;
    }
    if (c.categorySlug == bill.categorySlug || c.key == bill.key) {
      own.add(c);
    } else if (_loose.contains(c.categorySlug)) {
      loose.add(c);
    }
  }
  final amount = bill.typicalAmountMinor;
  for (final c in [...own, ...loose]) {
    if (sameBillAmount(c.amountMinor, amount)) return [c];
  }
  final sum = own.fold<int>(0, (a, c) => a + c.amountMinor);
  return sum * 10 >= amount * 9 ? own : const [];
}

/// Where a typed [bill] stands in [today]..[end]: its due days with no
/// matching payment yet, one that is a few days late (expected today), and
/// the payments that settled the rest. A payment settles one bill only:
/// those in [used] are taken, and the ones found here are added to it.
TypedBillState typedBillState(
  Series bill,
  List<Charge> charges,
  CalDate today,
  CalDate end, {
  Set<Charge>? used,
}) {
  final taken = used ?? Set<Charge>.identity();
  final due = <CalDate>[];
  final paid = <({Charge by, CalDate on})>[];
  // The first day given is where the bill starts: nothing before it is late.
  var d = bill.firstChargeOn;
  var guard = 0;
  // A few days past the end: next month's bill may be paid already.
  while (d <= end.addDays(typedBillEarlyDays) && guard++ < 2000) {
    final by = _paidFor(
      bill,
      d,
      charges.where((c) => !taken.contains(c)),
      today,
    );
    taken.addAll(by);
    paid.addAll([for (final c in by) (by: c, on: d)]);
    if (by.isEmpty && d <= end) {
      if (d >= today) {
        due.add(d);
      } else if (today.daysSince(d) <= typedBillGraceDays) {
        due.add(today);
      }
    }
    d = advance(d, bill.cadence, bill.anchorDay);
  }
  return TypedBillState(due, paid);
}

/// The days in [today]..[end] a typed [bill] is still to be paid.
List<CalDate> typedBillDates(
  Series bill,
  List<Charge> charges,
  CalDate today,
  CalDate end,
) => typedBillState(bill, charges, today, end).due;

/// The series among [detected] that is the payment typed as [bill], if any:
/// still running, and about the same amount in the same category, or among
/// those nobody sorted (rent by bank transfer) the same amount, or about it on
/// about the same day.
Series? typedBillSeries(Series bill, Iterable<Series> detected) {
  bool near(CalDate a, CalDate b) {
    final gap = (a.day - b.day).abs();
    return gap <= typedBillEarlyDays || gap >= 30 - typedBillEarlyDays;
  }

  Series? found;
  for (final s in detected) {
    if (s.status == 'lapsed' || s.cadence != bill.cadence) continue;
    if (!sameBillAmount(s.typicalAmountMinor, bill.typicalAmountMinor)) {
      continue;
    }
    if (s.categorySlug == bill.categorySlug) return s;
    if (_loose.contains(s.categorySlug) &&
        (s.typicalAmountMinor == bill.typicalAmountMinor ||
            near(s.nextExpectedOn, bill.nextExpectedOn))) {
      found ??= s;
    }
  }
  return found;
}

/// The first [day] of the month on or after [today] (the 31st is the last
/// day of a shorter month).
CalDate nextBillDay(int day, CalDate today) {
  final month = CalDate(today.year, today.month, 1);
  final on = addMonths(month, 0, day);
  return on >= today ? on : addMonths(month, 1, day);
}
