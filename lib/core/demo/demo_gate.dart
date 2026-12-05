/// The demo household is a sealed sandbox: the real app and the real card
/// catalog over a ledger that lives only in memory. While it shows:
/// * nothing reaches backup, sync, the share relay, Gmail or reminders
///   (each of those checks [isDemo] on the database it was handed);
/// * capture keeps whatever arrives queued for the person's own ledger;
/// * actions that would make something real ask to "Make it yours" first.
abstract final class DemoGate {
  /// The demo household's in-memory database while it shows, else null.
  static Object? db;

  static bool get active => db != null;

  /// True when [database] is the demo household's (never the person's own).
  static bool isDemo(Object? database) =>
      database != null && identical(database, db);
}
