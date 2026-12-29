/// Depository CAS import (#555): the bonds, NCDs, government securities and
/// gold bonds of an NSDL or CDSL statement become bond holdings, matched by
/// ISIN so importing the same statement again adds nothing. The statement
/// is read on this phone (see `parseDepositoryCas`); only the holdings are
/// saved, never the PDF, the password or the investor's details.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/dates.dart';
import '../../core/engine/depository_cas.dart';
import '../../core/engine/holdings/holding_meta.dart';
import 'bond_providers.dart';

/// One bond on the statement, ready to review.
class DepositoryRow {
  DepositoryRow({required this.upsert, required this.holding});
  final BondUpsert upsert;
  final DepositoryHolding holding;

  bool include = true;

  String get isin => holding.isin;
  String get name => upsert.name;
  bool get isUpdate => upsert.existingId != null;
}

class DepositoryPreview {
  const DepositoryPreview({
    required this.rows,
    required this.notInStatement,
    required this.unusable,
    required this.statementDate,
    required this.skipped,
  });
  final List<DepositoryRow> rows;

  /// Bonds already in Wealth that this statement does not list: shown,
  /// never deleted (sold, matured or held in another account).
  final List<ManualHolding> notInStatement;

  /// Names of bonds left out because no maturity could be told.
  final List<String> unusable;
  final CalDate? statementDate;

  /// Shares and fund units on the statement, which this import leaves out.
  final int skipped;
}

class DepositoryApplyReport {
  const DepositoryApplyReport({this.added = 0, this.updated = 0});
  final int added, updated;
}

class DepositoryImportService {
  DepositoryImportService(this.bonds);
  final BondService bonds;

  Future<DepositoryPreview> preview(DepositoryCas cas) async {
    final existing = await bonds.store.holdings(kind: BondMeta.kind);
    final plan = planDepositoryImport(cas.holdings, existing);
    final byIsin = {for (final h in cas.holdings) h.isin.toUpperCase(): h};
    final missing = plan.notInStatement.toSet();
    return DepositoryPreview(
      rows: [
        for (final u in plan.upserts)
          DepositoryRow(upsert: u, holding: byIsin[u.meta.isin.toUpperCase()]!),
      ],
      notInStatement: [
        for (final h in existing)
          if (missing.contains(h.id)) h,
      ],
      unusable: [for (final isin in plan.unusable) byIsin[isin]?.name ?? isin],
      statementDate: cas.statementDate,
      skipped: cas.skippedEquities + cas.skippedFunds,
    );
  }

  /// Saves the included rows, all of them or none (#605): the rows are
  /// written in one database transaction, and the maturity reminders are
  /// set only once it has committed. An update keeps the holding's own name,
  /// owner, privacy and maturity reminder choice.
  Future<DepositoryApplyReport> apply(DepositoryPreview p) async {
    var added = 0, updated = 0;
    final saved = await bonds.store.transaction(() async {
      final existing = {
        for (final h in await bonds.store.holdings(kind: BondMeta.kind))
          h.id: h,
      };
      final out = <ManualHolding>[];
      for (final r in p.rows) {
        if (!r.include) continue;
        final old = r.upsert.existingId == null
            ? null
            : existing[r.upsert.existingId];
        out.add(
          await bonds.write(
            id: old?.id ?? '',
            name: r.upsert.name,
            currency: old?.currency ?? 'INR',
            meta: r.upsert.meta,
            remindMaturity: old == null || old.meta[bondRemindKey] != false,
            owner: old?.owner ?? 'me',
            isPrivate: old?.isPrivate ?? false,
          ),
        );
        if (old == null) {
          added++;
        } else {
          updated++;
        }
      }
      return out;
    });
    for (final h in saved) {
      await bonds.remind(h);
    }
    return DepositoryApplyReport(added: added, updated: updated);
  }
}

final depositoryImportServiceProvider = Provider<DepositoryImportService>(
  (ref) => DepositoryImportService(ref.watch(bondServiceProvider)),
);
