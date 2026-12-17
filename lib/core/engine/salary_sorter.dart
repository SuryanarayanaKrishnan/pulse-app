/// Salary-day sorter, pure. When salary lands, one plan splits it: bills
/// due before the next payday, card payments due, goal contributions, and
/// what is left as spending money, with a daily number up to payday.
///
/// Pulse never moves money. The plan is a list of amounts the person can
/// change, then save as this month's plan; its lines are the transfers and
/// payments they make themselves, ticked off as they go.
library;

import 'dates.dart';

/// Which part of the salary a line belongs to.
enum SortBucket {
  bills('Bills before payday'),
  cards('Card payments'),
  goals('Goals');

  const SortBucket(this.title);
  final String title;

  static SortBucket fromName(Object? s) =>
      values.where((b) => b.name == s).firstOrNull ?? SortBucket.bills;
}

/// One place part of the salary goes.
class SortLine {
  const SortLine({
    required this.id,
    required this.bucket,
    required this.title,
    required this.amountMinor,
    this.dueOn,
    this.suggestedMinor,
    this.done = false,
  });

  /// Stable for the source: `bill:<series>`, `card:<id>`, `goal:<id>`...
  final String id;
  final SortBucket bucket;
  final String title;
  final int amountMinor;
  final CalDate? dueOn;

  /// What Pulse suggested, when the person changed it.
  final int? suggestedMinor;

  /// Ticked off as done (the person made the transfer or payment).
  final bool done;

  bool get edited => suggestedMinor != null && suggestedMinor != amountMinor;

  SortLine copyWith({int? amountMinor, bool? done}) => SortLine(
    id: id,
    bucket: bucket,
    title: title,
    amountMinor: amountMinor ?? this.amountMinor,
    dueOn: dueOn,
    suggestedMinor: amountMinor == null || amountMinor == this.amountMinor
        ? suggestedMinor
        : (suggestedMinor ?? this.amountMinor),
    done: done ?? this.done,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'bucket': bucket.name,
    'title': title,
    'amountMinor': amountMinor,
    if (dueOn != null) 'dueOn': dueOn!.toIso(),
    if (suggestedMinor != null) 'suggestedMinor': suggestedMinor,
    if (done) 'done': true,
  };

  static SortLine? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], title = raw['title'], amount = raw['amountMinor'];
    if (id is! String || title is! String || amount is! int || amount < 0) {
      return null;
    }
    CalDate? due;
    try {
      due = raw['dueOn'] is String
          ? CalDate.parse(raw['dueOn'] as String)
          : null;
    } on Object {
      due = null;
    }
    final s = raw['suggestedMinor'];
    return SortLine(
      id: id,
      bucket: SortBucket.fromName(raw['bucket']),
      title: title,
      amountMinor: amount,
      dueOn: due,
      suggestedMinor: s is int ? s : null,
      done: raw['done'] == true,
    );
  }
}

/// The salary split into lines, and what is left to spend.
class SalaryPlan {
  const SalaryPlan({
    required this.key,
    required this.salaryMinor,
    required this.salaryOn,
    required this.nextPayday,
    required this.lines,
    this.savedAt,
  });

  /// The budget month it belongs to (`YYYY-MM-01`).
  final String key;
  final int salaryMinor;
  final CalDate salaryOn, nextPayday;
  final List<SortLine> lines;

  /// Null for a suggestion not saved yet.
  final DateTime? savedAt;

  bool get saved => savedAt != null;

  int get allocatedMinor => lines.fold(0, (a, l) => a + l.amountMinor);

  /// What is left once every line is paid. Negative when the lines add up
  /// to more than the salary.
  int get spendingMinor => salaryMinor - allocatedMinor;

  /// Days from [today] to the day before the next payday, today included.
  int daysLeft(CalDate today) {
    final d = nextPayday.daysSince(today);
    return d < 1 ? 1 : d;
  }

  /// Spending money per day until payday; 0 when nothing is left.
  int dailyMinor(CalDate today) =>
      spendingMinor <= 0 ? 0 : spendingMinor ~/ daysLeft(today);

  List<SortLine> inBucket(SortBucket b) => [
    for (final l in lines)
      if (l.bucket == b) l,
  ];

  int bucketMinor(SortBucket b) =>
      inBucket(b).fold(0, (a, l) => a + l.amountMinor);

  /// The transfers and payments to make, with something in them.
  List<SortLine> get todo => [
    for (final l in lines)
      if (l.amountMinor > 0) l,
  ];
  int get doneCount => todo.where((l) => l.done).length;

  SalaryPlan _with(List<SortLine> lines, {DateTime? savedAt}) => SalaryPlan(
    key: key,
    salaryMinor: salaryMinor,
    salaryOn: salaryOn,
    nextPayday: nextPayday,
    lines: lines,
    savedAt: savedAt ?? this.savedAt,
  );

  /// The same plan with one line's amount changed; the rest reflows.
  SalaryPlan withAmount(String lineId, int amountMinor) => _with([
    for (final l in lines)
      l.id == lineId
          ? l.copyWith(amountMinor: amountMinor < 0 ? 0 : amountMinor)
          : l,
  ]);

  SalaryPlan withDone(String lineId, bool done) => _with([
    for (final l in lines) l.id == lineId ? l.copyWith(done: done) : l,
  ]);

  SalaryPlan savedOn(DateTime at) => _with(lines, savedAt: at);

  Map<String, Object?> toJson() => {
    'key': key,
    'salaryMinor': salaryMinor,
    'salaryOn': salaryOn.toIso(),
    'nextPayday': nextPayday.toIso(),
    'lines': [for (final l in lines) l.toJson()],
    if (savedAt != null) 'savedAt': savedAt!.toUtc().toIso8601String(),
  };

  static SalaryPlan? fromJson(Object? raw) {
    if (raw is! Map) return null;
    try {
      final lines = raw['lines'];
      return SalaryPlan(
        key: raw['key'] as String,
        salaryMinor: raw['salaryMinor'] as int,
        salaryOn: CalDate.parse(raw['salaryOn'] as String),
        nextPayday: CalDate.parse(raw['nextPayday'] as String),
        lines: [
          if (lines is List)
            ...lines.map(SortLine.fromJson).whereType<SortLine>(),
        ],
        savedAt: raw['savedAt'] is String
            ? DateTime.tryParse(raw['savedAt'] as String)
            : null,
      );
    } on Object {
      return null;
    }
  }
}

/// Something due, as the sorter reads it.
class DueInput {
  const DueInput(this.id, this.title, this.dueOn, this.amountMinor);
  final String id, title;
  final CalDate dueOn;
  final int amountMinor;
}

/// A goal and what it plans to put aside each month.
class GoalInputLine {
  const GoalInputLine(this.id, this.title, this.monthlyMinor);
  final String id, title;
  final int monthlyMinor;
}

/// Splits a salary of [salaryMinor] that landed on [salaryOn]. Only bills
/// and card dues falling before [nextPayday] are taken; anything already
/// overdue is taken too (it still has to be paid from this salary). Lines
/// with nothing to pay are left out. Lines are ordered by due date within
/// each bucket.
SalaryPlan sortSalary({
  required String key,
  required int salaryMinor,
  required CalDate salaryOn,
  required CalDate nextPayday,
  List<DueInput> bills = const [],
  List<DueInput> cardDues = const [],
  List<GoalInputLine> goals = const [],
}) {
  List<SortLine> due(List<DueInput> items, SortBucket b) {
    final seen = <String>{};
    final keep = [
      for (final i in items)
        if (i.amountMinor > 0 && i.dueOn < nextPayday && seen.add(i.id)) i,
    ]..sort((a, c) => a.dueOn.compareTo(c.dueOn));
    return [
      for (final i in keep)
        SortLine(
          id: i.id,
          bucket: b,
          title: i.title,
          amountMinor: i.amountMinor,
          dueOn: i.dueOn,
        ),
    ];
  }

  return SalaryPlan(
    key: key,
    salaryMinor: salaryMinor,
    salaryOn: salaryOn,
    nextPayday: nextPayday,
    lines: [
      ...due(bills, SortBucket.bills),
      ...due(cardDues, SortBucket.cards),
      for (final g in goals)
        if (g.monthlyMinor > 0)
          SortLine(
            id: g.id,
            bucket: SortBucket.goals,
            title: g.title,
            amountMinor: g.monthlyMinor,
          ),
    ],
  );
}
