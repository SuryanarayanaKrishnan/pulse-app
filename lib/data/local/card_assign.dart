import 'package:drift/drift.dart';

import 'database.dart';
import 'ingest_pipeline.dart';

/// Puts payments on the card or account the person says they paid with.
/// Optional everywhere: nothing ever waits for this answer.
///
/// When every payment comes from one placeholder that carries card digits
/// ("Card ending 1234") and the chosen card has no digits yet, the digits are
/// the chosen card's: it takes them, and every payment with those digits
/// (the rest of the statement, earlier and later alerts) moves with it.
/// Otherwise exactly the given payments move.
///
/// A statement whose payments sat on a placeholder now belongs to the card,
/// so its next read and its reconciliation use it. A placeholder left with
/// no payments is removed. Returns how many payments are on the card now.
Future<int> movePaymentsToAccount(
  PulseDatabase db,
  IngestPipeline pipeline, {
  required List<String> txIds,
  required String accountId,
  DateTime Function()? clock,
}) async {
  final now = (clock ?? DateTime.now)().toUtc();
  final target = await (db.select(
    db.accounts,
  )..where((a) => a.id.equals(accountId) & a.deletedAt.isNull())).getSingle();
  final rows = await (db.select(
    db.transactions,
  )..where((t) => t.id.isIn(txIds) & t.deletedAt.isNull())).get();
  if (rows.isEmpty) return 0;
  final fromIds = {for (final r in rows) r.accountId};
  final from = await (db.select(
    db.accounts,
  )..where((a) => a.id.isIn(fromIds))).get();
  final byId = {for (final a in from) a.id: a};

  var moved = 0;
  await db.transaction(() async {
    final only = fromIds.length == 1 ? byId[fromIds.single] : null;
    final digits = only != null && IngestPipeline.isAutoCard(only)
        ? only.last4
        : null;
    if (digits != null &&
        !IngestPipeline.isAutoCard(target) &&
        target.last4 == null) {
      // "These are my SIB card": the card takes the digits and everything
      // with them.
      await (db.update(db.accounts)..where((a) => a.id.equals(target.id)))
          .write(AccountsCompanion(last4: Value(digits)));
      moved =
          await (db.update(db.transactions)..where(
                (t) => t.accountId.equals(only!.id) & t.deletedAt.isNull(),
              ))
              .write(TransactionsCompanion(accountId: Value(target.id)));
    } else {
      moved =
          await (db.update(db.transactions)
                ..where((t) => t.id.isIn([for (final r in rows) r.id])))
              .write(TransactionsCompanion(accountId: Value(target.id)));
    }
    // Statements that lived on a placeholder follow their payments.
    final autos = [
      for (final a in from)
        if (IngestPipeline.isAutoCard(a)) a.id,
    ];
    final stmtIds = {
      for (final r in rows)
        if (r.statementId != null) r.statementId!,
    };
    if (autos.isNotEmpty && stmtIds.isNotEmpty) {
      await (db.update(db.statements)
            ..where((s) => s.id.isIn(stmtIds) & s.accountId.isIn(autos)))
          .write(StatementsCompanion(accountId: Value(target.id)));
    }
    if (digits != null && target.last4 == null) {
      await (db.update(db.statements)
            ..where((s) => s.accountId.equals(only!.id)))
          .write(StatementsCompanion(accountId: Value(target.id)));
    }
    // A placeholder with nothing left on it has no reason to be shown.
    for (final id in autos) {
      final left =
          await (db.select(db.transactions)
                ..where((t) => t.accountId.equals(id) & t.deletedAt.isNull())
                ..limit(1))
              .get();
      if (left.isEmpty) {
        await (db.update(db.accounts)..where((a) => a.id.equals(id))).write(
          AccountsCompanion(deletedAt: Value(now)),
        );
      }
    }
  });
  return moved;
}

/// Sets the card for a whole statement: every payment the statement added
/// that still sits on a placeholder (payments a card alert already put on a
/// real card stay where they are). Returns how many moved.
Future<int> setStatementAccount(
  PulseDatabase db,
  IngestPipeline pipeline, {
  required String statementId,
  required String accountId,
  DateTime Function()? clock,
}) async {
  final txs =
      await (db.select(db.transactions)..where(
            (t) => t.statementId.equals(statementId) & t.deletedAt.isNull(),
          ))
          .get();
  final accts = {
    for (final a in await (db.select(
      db.accounts,
    )..where((a) => a.id.isIn({for (final t in txs) t.accountId}))).get())
      a.id: a,
  };
  final ids = [
    for (final t in txs)
      if (accts[t.accountId] case final a?
          when IngestPipeline.isAutoCard(a) || a.id == accountId)
        t.id,
  ];
  final n = ids.isEmpty
      ? 0
      : await movePaymentsToAccount(
          db,
          pipeline,
          txIds: ids,
          accountId: accountId,
          clock: clock,
        );
  await (db.update(db.statements)..where((s) => s.id.equals(statementId)))
      .write(StatementsCompanion(accountId: Value(accountId)));
  return n;
}

/// "Start fresh": the payments a statement added (not the ones it only
/// checked) are taken out, for every account the same file held. The
/// statement itself stays, with its balances, and reading it again does not
/// bring them back. Returns how many were taken out.
Future<int> removeStatementPayments(
  PulseDatabase db, {
  required String statementId,
  DateTime Function()? clock,
}) async {
  final now = (clock ?? DateTime.now)().toUtc();
  final st = await (db.select(
    db.statements,
  )..where((s) => s.id.equals(statementId))).getSingleOrNull();
  if (st == null) return 0;
  final sha = st.fileSha256;
  final ids = sha == null
      ? [statementId]
      : [
          for (final s
              in await (db.select(db.statements)..where(
                    (s) =>
                        s.fileSha256.equals(sha) | s.fileSha256.like('$sha#%'),
                  ))
                  .get())
            s.id,
        ];
  var n = 0;
  await db.transaction(() async {
    final txs =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.statementId.isIn(ids) &
                  t.source.equals('statement') &
                  t.deletedAt.isNull(),
            ))
            .get();
    if (txs.isEmpty) return;
    final txIds = [for (final t in txs) t.id];
    n = await (db.update(db.transactions)..where((t) => t.id.isIn(txIds)))
        .write(TransactionsCompanion(deletedAt: Value(now)));
    await (db.update(db.statementLines)
          ..where((l) => l.transactionId.isIn(txIds)))
        .write(const StatementLinesCompanion(transactionId: Value(null)));
    // A placeholder left with nothing on it goes too.
    for (final a in {for (final t in txs) t.accountId}) {
      final acct = await (db.select(
        db.accounts,
      )..where((x) => x.id.equals(a))).getSingleOrNull();
      if (acct == null || !IngestPipeline.isAutoCard(acct)) continue;
      final left =
          await (db.select(db.transactions)
                ..where((t) => t.accountId.equals(a) & t.deletedAt.isNull())
                ..limit(1))
              .get();
      if (left.isEmpty) {
        await (db.update(db.accounts)..where((x) => x.id.equals(a))).write(
          AccountsCompanion(deletedAt: Value(now)),
        );
      }
    }
  });
  return n;
}
