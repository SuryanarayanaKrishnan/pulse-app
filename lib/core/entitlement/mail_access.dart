import 'entitlement.dart';

/// How far back a free mailbox's first scan reads (#576). Later scans read
/// the new mail since the last one, so nothing new is ever skipped.
const freeMailFirstScanDays = 30;

/// What Pulse may read from Gmail on the person's plan (#576).
///
/// Free: bank and card alerts from the senders Pulse knows, the first scan
/// covering the last [freeMailFirstScanDays] days, from one mailbox.
/// Plus: the full history, receipts from any sender, emailed statements
/// imported with saved passwords, a second mailbox, and renewal and policy
/// reminders read from mail.
///
/// Nothing here deletes anything: a plan that ends only stops new reading.
class MailAccess {
  const MailAccess({
    required this.fullHistory,
    required this.anySender,
    required this.statements,
    required this.secondMailbox,
    required this.reminders,
  });

  static const free = MailAccess(
    fullHistory: false,
    anySender: false,
    statements: false,
    secondMailbox: false,
    reminders: false,
  );

  static const plus = MailAccess(
    fullHistory: true,
    anySender: true,
    statements: true,
    secondMailbox: true,
    reminders: true,
  );

  factory MailAccess.of(Entitlement e) => MailAccess(
    fullHistory: e.allows(PlusFeature.mailFullHistory),
    anySender: e.allows(PlusFeature.mailAnySender),
    statements: e.allows(PlusFeature.mailStatements),
    secondMailbox: e.allows(PlusFeature.secondMailbox),
    reminders: e.allows(PlusFeature.mailReminders),
  );

  /// Older than the first scan: the 12-month look-back and the one-time
  /// back-fill after an upgrade.
  final bool fullHistory;

  /// Receipts and invoices from any shop, not only bank alerts.
  final bool anySender;

  /// Statement PDFs emailed by the bank, imported with saved passwords.
  final bool statements;

  /// More than one connected Gmail is read.
  final bool secondMailbox;

  /// Renewal and policy reminders read from mail.
  final bool reminders;

  @override
  bool operator ==(Object other) =>
      other is MailAccess &&
      other.fullHistory == fullHistory &&
      other.anySender == anySender &&
      other.statements == statements &&
      other.secondMailbox == secondMailbox &&
      other.reminders == reminders;

  @override
  int get hashCode =>
      Object.hash(fullHistory, anySender, statements, secondMailbox, reminders);
}

/// The plan as code outside the widget tree sees it (the emailed statement
/// pull runs inside the repository, which has no Riverpod `ref`). Kept in
/// step with `entitlementProvider` by `EntitlementController`; free until
/// the saved plan has loaded, so a check made too early only reads less.
abstract final class MailGate {
  static MailAccess current = MailAccess.free;
}
