// Shared by the 4c9b43d seed writer and the upgrade test: what every main
// screen reads, as plain values, plus a raw dump of every table. Must compile
// against both the old and the new app code.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pulse/core/household/household_bridge.dart' show HRows;
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/household/household_providers.dart';

import '../../flows/flow_harness.dart';

String _d(DateTime? t) => t == null ? '-' : t.toUtc().toIso8601String();
String _m(double v) => v.toStringAsFixed(2);

/// Everything a person reads off the main screens.
Future<Map<String, Object?>> upgradeSnapshot(ProviderContainer c) async {
  final f = Flow.adopt(c);
  final base = await f.snapshot();
  final repo = c.read(repositoryProvider);
  final txs = await c.read(transactionsProvider.future);
  final cards = await c.read(myCardsProvider.future);
  final accounts = await c.read(bankAccountsProvider.future);
  final assets = await c.read(assetsProvider.future);
  final worth = await c.read(netWorthProvider.future);
  final cats = await c.read(categoriesProvider.future);
  final rules = await c.read(rulesProvider.future);
  final goals = await c.read(goalsProvider.future);
  final jewellery = await c.read(jewelleryProvider.future);
  final docs = await c.read(documentsProvider.future);
  final funds = await c.read(fundsProvider.future);
  final upcoming = await c.read(upcomingProvider.future);
  final groups = await c.read(splitGroupsProvider.future);
  final friends = await c.read(splitFriendsProvider.future);
  final vault = await c.read(vaultEntriesProvider.future);
  final nominees = await c.read(vaultNomineesProvider.future);
  final salary = await c.read(manualSalaryProvider.future);
  final hh = c.read(householdStoreProvider);
  final cfg = await hh.config();
  final members = await hh.members();
  final bills = await hh.bills();
  final limits = await hh.limits();
  final mirror = await hh.mirror();
  final loans = <String>[];
  for (final a in assets) {
    final l = await repo.loanDetails(a.id);
    if (l != null) {
      loans.add(
        '${a.id}|${l.kind.name}|${l.lender}|${l.principal}|'
        '${l.interestRatePct}|${l.monthlyPayment}|${_d(l.nextDueOn)}|'
        '${_d(l.endDate)}',
      );
    }
  }
  return {
    ...base,
    'txDetail': [
      for (final t in txs)
        '${t.id}|${_m(t.amount)}|${t.currency}|${t.source.name}|${t.cardId}|'
            '${t.accountLabel}|${t.foreign?.currency}|${t.foreign?.amount}|'
            '${t.foreign?.approximate}|${_m(t.othersShare)}|${t.refund}|'
            '${t.note}|${t.transferKind}|${t.categoryByYou}',
    ],
    'cardDetail': [
      for (final k in cards)
        '${k.id}|${k.catalogId}|${k.issuer}|${k.name}|${k.last4}|'
            '${k.nickname}|${k.statementDay}|${k.dueDay}|${_m(k.limit)}|'
            '${_m(k.balance)}|${_m(k.totalDue)}|${_m(k.minDue)}|'
            '${_d(k.dueDate)}',
    ],
    'bankAccounts': [
      for (final a in accounts)
        '${a.id}|${a.bank}|${a.name}|${a.kind.name}|${a.last4}|'
            '${_m(a.balance)}|${_m(a.monthIn)}|${_m(a.monthOut)}',
    ],
    'assetDetail': [
      for (final a in assets)
        '${a.id}|${a.name}|${a.kind.name}|${_m(a.value)}|${a.editable}|'
            '${a.note}',
    ],
    'netWorthSeries': [for (final v in worth.series) _m(v)],
    'loans': loans,
    'categories': [
      for (final k in cats)
        '${k.id}|${k.label}|${k.iconKey}|${k.kind.name}|${k.custom}',
    ],
    'rules': [
      for (final r in rules)
        '${r.id}|${r.field.name}|${r.op.name}|${r.value}|${r.action.name}|${r.category?.id}|${r.enabled}',
    ],
    'goals': [
      for (final g in goals)
        '${g.record.id}|${g.record.name}|${g.record.kind.name}|'
            '${g.record.targetMinor}|${g.record.monthlyMinor}|'
            '${g.state.currentMinor}|${g.state.remainingMinor}|'
            '${g.plannedMinor}|${g.contributions.length}',
    ],
    'jewellery': [
      for (final j in jewellery)
        '${j.item.id}|${j.item.name}|${j.item.weightGrams}|${j.item.karat}|'
            '${j.item.purchasePriceMinor}|${j.value.valueMinor}|'
            '${j.value.pricePerGram}',
    ],
    'documents': [
      for (final d in docs)
        '${d.id}|${d.title}|${d.category}|${d.dueOn}|${d.dueKind}|'
            '${d.remindDaysBefore}|${d.notificationId}',
    ],
    'funds': [
      for (final v in funds)
        '${v.holding.id}|${v.holding.name}|${v.holding.currency}|'
            '${v.holding.units}|${v.holding.nav}|${v.holding.sipAmountMinor}|'
            '${v.holding.sipDay}|${v.value.valueAedMinor}|'
            '${v.value.costAedMinor}',
    ],
    'upcoming': [
      for (final u in upcoming)
        '${u.kind.name}|${u.refId}|${u.title}|${u.detail}|${u.date}|'
            '${u.status.name}',
    ],
    'splitDetail': [
      for (final g in groups)
        '${g.id}|${g.name}|${g.kind.name}|'
            '${g.members.map((m) => '${m.id}:${m.name}').join(',')}|'
            '${g.expenses.map((e) => '${e.id}:${e.title}:${e.amount}:${e.paidBy}:${e.participants.join('+')}').join(',')}|'
            '${g.settlements.map((s) => '${s.from}>${s.to}:${s.amount}').join(',')}',
    ],
    'friends': [for (final p in friends) '${p.id}|${p.name}'],
    'vault': [
      for (final e in vault)
        '${e.id}|${e.type.name}|${e.institution}|${e.title}|'
            '${e.whereToFind}|${e.nomineeName}|${e.estimatedValueMinor}',
    ],
    'nominees': [
      for (final n in nominees) '${n.id}|${n.name}|${n.relationship}',
    ],
    'salary': salary == null ? null : '${salary.amountMinor}|${salary.day}',
    'household': cfg == null
        ? null
        : '${cfg.id}|${cfg.name}|${cfg.myMemberId}|'
              '${members.map((m) => '${m.id}:${m.name}').join(',')}',
    'householdBills': [
      for (final b in bills)
        '${b.id}|${b.name}|${b.amountMinor}|${b.dueDay}|${b.categoryId}',
    ],
    'householdLimits': [
      for (final l in limits) '${l.id}|${l.categoryId}|${l.limitMinor}',
    ],
    'householdMirror': [
      for (final t in mirror.keys.toList()..sort())
        for (final id in mirror[t]!.keys.toList()..sort())
          '$t|$id|${mirror[t]![id]}',
    ],
  };
}

/// Every row of every table, by table name, rows as column -> value.
Future<Map<String, List<Map<String, Object?>>>> rawTables(
  PulseDatabase db,
) async {
  final names = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' ORDER BY name",
      )
      .get();
  final out = <String, List<Map<String, Object?>>>{};
  for (final n in names) {
    final t = n.read<String>('name');
    final rows = await db
        .customSelect('SELECT * FROM "$t" ORDER BY rowid')
        .get();
    // The bundled card catalog is reloaded by every build (a newer build may
    // ship newer cards), so only which cards are there is kept.
    out[t] = t == 'catalog_cards'
        ? [
            for (final r in rows) {'id': r.data['id']},
          ]
        : [for (final r in rows) Map.of(r.data)];
  }
  return out;
}

/// Unused here; keeps the household model import honest in both versions.
typedef HouseholdRowTables = HRows;
