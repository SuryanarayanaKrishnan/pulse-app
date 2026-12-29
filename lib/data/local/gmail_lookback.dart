import '../../core/engine/bank_email.dart';
import '../../core/engine/dates.dart';
import 'database.dart';
import 'gmail_fill.dart';

/// How far back a connected mailbox is read for bank alerts (#428): a year
/// shows every card's annual fee, a full cycle of yearly subscriptions and
/// last year's same month, which six months cannot.
const mailLookbackDays = 365;

/// How far back the first fill (and every mailbox connected before #428)
/// already read: the look-back carries on from there instead of reading it
/// again.
const mailRecentDays = gmailFirstFillDays;

/// The older stretch still to read for one mailbox: every bank email from
/// [from] up to, not including, [until] (Dubai days).
class LookbackWindow {
  const LookbackWindow(this.from, this.until);
  final CalDate from, until;
}

/// What one look-back search found: the ids it added and whether the
/// per-fill cap cut it short (newest first, so the oldest were left).
class LookbackSearch {
  const LookbackSearch(this.ids, {required this.truncated});
  final Set<String> ids;
  final bool truncated;
}

/// The 12-month look-back for bank-alert mail (#428), read in the same fill
/// as the recent emails and on the same budget ([gmailMaxMessages] a fill).
///
/// Each mailbox keeps one mark, the oldest Dubai day read to the end. A
/// mailbox with more history than one fill reads goes back a little further
/// on every fill (newest first, so nothing between the mark and today is
/// ever skipped), until it reaches a year. Messages are ingested by their
/// Gmail id, so an email read twice (a day of overlap at each edge) is
/// still one payment.
class GmailLookback {
  GmailLookback(this.db);
  final PulseDatabase db;

  static String key(String email) => 'gmail.lookback.${email.toLowerCase()}';

  /// The oldest day this mailbox is read back to, or null before the first
  /// look-back ran for it.
  Future<CalDate?> reached(String email) async {
    final v = await db.setting(key(email));
    if (v == null) return null;
    try {
      return CalDate.parse(v);
    } on Object {
      return null;
    }
  }

  /// Sets the mark to [day]: a free first scan (#576) read every bank email
  /// from [day] on, so an upgrade's look-back starts there and reads the
  /// older months once.
  Future<void> mark(String email, CalDate day) =>
      db.putSetting(key(email), day.toIso());

  /// The year's oldest day, seen from [started].
  static CalDate targetFor(DateTime started) =>
      toDubaiDate(started).addDays(-mailLookbackDays);

  /// The older stretch this fill should read, or null when the mailbox is
  /// already read back a year. [last] is when the recent emails were last
  /// read to the end (null on first connect).
  ///
  /// A mailbox connected before #428 has no mark yet: its first fill read
  /// [mailRecentDays] back from a time no later than [last], so everything
  /// from there on is in already and the look-back starts below it, once.
  Future<LookbackWindow?> window(
    String email, {
    required DateTime started,
    required DateTime? last,
  }) async {
    final target = targetFor(started);
    final until =
        await reached(email) ??
        toDubaiDate(last ?? started).addDays(-mailRecentDays);
    return until <= target ? null : LookbackWindow(target, until);
  }

  /// Searches [w] newest first, adding new ids to [ids] until it holds
  /// [max]. Pages are asked for one at a time, so a large mailbox costs no
  /// more than the cap.
  static Future<LookbackSearch> search(
    GmailReader reader,
    LookbackWindow w,
    List<String> ids, {
    required int max,
    void Function()? onPage,
  }) async {
    final seen = ids.toSet();
    final added = <String>{};
    String? page;
    var cut = false;
    do {
      final r = await reader.search(
        bankAlertQuery(
          w.from.toUtcMidnight(),
          // A day of overlap: Gmail's dates are not Dubai's.
          before: w.until.addDays(1).toUtcMidnight(),
        ),
        pageToken: page,
      );
      for (final id in r.ids) {
        if (ids.length >= max) {
          cut = true;
          break;
        }
        if (seen.add(id)) {
          ids.add(id);
          added.add(id);
        }
      }
      page = r.next;
      onPage?.call();
    } while (!cut && page != null && ids.length < max);
    return LookbackSearch(added, truncated: cut || page != null);
  }

  /// Moves the mark after a look-back search over [w] was read without a
  /// failed message. A full read reaches the year; one the cap cut short
  /// keeps the days read to the end ([oldestRead] is the oldest email it
  /// read) and always gains at least a day, so a fill never repeats itself.
  /// Returns the new mark.
  Future<CalDate> record(
    String email,
    LookbackWindow w, {
    required bool truncated,
    DateTime? oldestRead,
  }) async {
    var mark = w.from;
    if (truncated) {
      if (oldestRead == null) return w.until;
      final day = toDubaiDate(oldestRead);
      mark = day.addDays(1);
      if (mark >= w.until) mark = day;
      if (mark >= w.until) mark = w.until.addDays(-1);
      if (mark < w.from) mark = w.from;
    }
    await db.putSetting(key(email), mark.toIso());
    return mark;
  }
}
