/// Carries out what was said, through the same repository calls the screens
/// use, and hands back what happened and how to take it back. It never
/// guesses: when something is missing it says what to ask instead.
///
/// Payments are saved by `saveVoiceDraft`; questions, screens and app changes
/// are in `voice_ask.dart`.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/engine/prices.dart' show bundledPriceBook;
import '../../core/engine/voice_command.dart';
import '../../core/engine/voice_entry.dart';
import '../../core/utils/app_clock.dart';
import '../../core/utils/money.dart';
import '../../data/api/api_exception.dart';
import '../../data/card_util.dart' show dueInfo;
import '../../data/local/splits_store.dart' show splitCurrencies;
import '../../data/models.dart';
import '../../data/providers.dart' show localDatabaseProvider;
import '../../data/repository.dart';
import '../../data/splits_util.dart';
import '../splits/quick_split.dart' show paidAsForSplit;
import '../transactions/paid_with.dart' show cardLabel;
import 'voice_logger.dart';
import 'voice_outcome.dart';

export 'voice_outcome.dart';

/// What was done by voice since the app opened, so "undo that" and "make it
/// 60" know what "that" is. Only ids and closures; nothing is stored.
class VoiceSession {
  /// The payments of the last spoken sentence, in the order said.
  List<String> payments = const [];

  /// A transfer, a settlement or a card bill said after [payments].
  VoiceDone? move;

  /// A fix or a split of [payments], said after them.
  VoiceDone? change;

  void logged(List<String> txIds) {
    payments = txIds;
    move = null;
    change = null;
  }

  /// [done] was taken back from the sheet.
  void undone(VoiceDone done) {
    if (identical(done, move)) move = null;
    if (identical(done, change)) change = null;
  }

  /// A hand or voice entry this recent is "the last one" when nothing was
  /// said since the app opened.
  static const recent = Duration(minutes: 10);

  /// The payment "that" means, from the ledger as it is now.
  Transaction? lastPayment(List<Transaction> txs) {
    for (final id in payments.reversed) {
      for (final t in txs) {
        if (t.id == id) return t;
      }
    }
    final now = AppClock.now();
    Transaction? best;
    for (final t in txs) {
      if (!typedOrSpoken(t) || t.isOwnTransfer || t.category.isTransfer) {
        continue;
      }
      if (now.difference(t.date).abs() > recent) continue;
      if (best == null || t.date.isAfter(best.date)) best = t;
    }
    return best;
  }

  bool hasLast(List<Transaction> txs) =>
      move != null || lastPayment(txs) != null;
}

/// Tied to the database, so another person or the demo starts afresh.
final voiceSessionProvider = Provider<VoiceSession>((ref) {
  ref.watch(localDatabaseProvider);
  return VoiceSession();
});

/// Money between the person's own accounts: neither income nor spending in
/// every total (`notIncome` and `notSpend` in cashflow.dart, and
/// [SpendCategory.isTransfer] everywhere else).
const _moveOut = SpendCategory(
  'transfer',
  'Transfer',
  kind: CategoryKind.transfer,
);

/// The same category for the side the money arrives on. `addManualTransaction`
/// takes the direction from the kind and stores only the id, so the stored
/// line is a credit filed under Transfer.
const _moveIn = SpendCategory(
  'transfer',
  'Transfer',
  kind: CategoryKind.income,
);

/// The category the payment form opens with for a move it has to finish.
const voiceTransferCategory = _moveOut;

class VoiceActions {
  VoiceActions({
    required this.repo,
    required this.session,
    required this.context,
    this.cards = const [],
    BookRate? bookRate,
  }) : _bookRate = bookRate ?? bundledPriceBook().fxTo;

  /// Today's cached rate between two currencies, null with none. Each split
  /// group keeps its balances in a currency of its own (#632).
  final BookRate _bookRate;

  double? _rate(String from, String to) => from == to ? 1 : _bookRate(from, to);

  final PulseRepository repo;
  final VoiceSession session;
  final VoiceContext context;
  final List<CreditCard> cards;

  String get _home => context.homeCurrency;
  String _money(double v) => Money.fmt(v, _home);

  /// [target] is the payment picked when it was asked which one; [asked] is
  /// set once a question was answered, so the last open choice may be filled
  /// when only one is left.
  Future<VoiceOutcome> carryOut(
    VoiceCommand cmd, {
    Transaction? target,
    bool asked = false,
  }) async {
    try {
      return switch (cmd.intent) {
        VoiceIntent.settle => await _settle(cmd),
        VoiceIntent.transfer => await _transfer(cmd, asked: asked),
        VoiceIntent.payCardBill => await _payBill(cmd),
        VoiceIntent.splitLast => await _splitLast(cmd, target),
        VoiceIntent.correctLast => await _correctLast(cmd, target),
        VoiceIntent.deleteLast => await _deleteLast(cmd, target),
        _ => const VoiceNotDone('I can’t do that by voice yet.'),
      };
    } on ApiException catch (e) {
      return VoiceNotDone(
        e.code == 'unknown' ? 'That did not work. Nothing changed.' : e.message,
      );
    }
  }

  bool _otherCurrency(String? said, String kept) =>
      (said ?? _home).toUpperCase() != kept;

  // ---- between own accounts --------------------------------------------------

  String? _accountName(String? id) {
    if (id == null) return null;
    for (final a in context.accounts) {
      if (a.id == id) return a.name;
    }
    for (final c in cards) {
      if (c.id == id) return cardLabel(c);
    }
    return null;
  }

  /// Two lines, one on each account, both filed under Transfer, so no total
  /// counts them as spending or income and both balances are right.
  ///
  /// Once the transfer links land (#700, #707) both lines should also carry
  /// `own_transfer`, `own_account_transfer`, `link:<other>` and `orig_cat:`,
  /// which needs a repository call for it; see also [_bankLeg].
  Future<VoiceOutcome> _transfer(VoiceCommand cmd, {bool asked = false}) async {
    var from = cmd.fromAccountId, to = cmd.toAccountId;
    if (cards.any((c) => c.id == to)) {
      return _payBill(cmd.withCard(to!));
    }
    final amount = cmd.amount;
    if (amount == null || amount <= 0) {
      return VoiceNeeds(cmd.asking(VoiceAsk.amount));
    }
    if (_otherCurrency(cmd.currency, _home)) {
      return VoiceNotDone('Say the amount in $_home to move it by voice.');
    }
    if (from == null || to == null) {
      final other = from ?? to;
      final left = [
        for (final a in context.accounts)
          if (a.id != other) a.id,
      ];
      // Cash is never guessed as where money went: that has to be said.
      final onlyCash =
          to == null &&
          left.length == 1 &&
          _accountName(left.single)?.toLowerCase() == 'cash';
      if (asked && other != null && left.length == 1 && !onlyCash) {
        from ??= left.single;
        to ??= left.single;
      } else {
        return VoiceNeeds(cmd.asking(VoiceAsk.account, options: left));
      }
    }
    if (from == to) {
      return const VoiceNotDone('That is the same account on both sides.');
    }
    final fromName = _accountName(from), toName = _accountName(to);
    if (fromName == null || toName == null) {
      return const VoiceNotDone('That account is no longer in Pulse.');
    }
    final before = await repo.transactions();
    final on = voiceDate(cmd.drafts.firstOrNull?.daysAgo ?? 0);
    final steps = <_Leg>[];
    Future<void> undoAll() async {
      for (final s in steps.reversed) {
        await s.undo();
      }
    }

    try {
      for (final (id, name, income) in [
        (from, 'Transfer to $toName', false),
        (to, 'Transfer from $fromName', true),
      ]) {
        final seen = _bankLeg(before, id, amount, on, income: income);
        steps.add(
          seen != null
              ? await _adoptLeg(seen)
              : await _addLeg(
                  before,
                  id: id,
                  name: name,
                  amount: amount,
                  on: on,
                  income: income,
                  note: cmd.transcript,
                ),
        );
      }
    } on Object {
      await undoAll();
      rethrow;
    }
    final headline = '${_money(amount)} · $fromName to $toName';
    if (steps.every((s) => !s.changed)) {
      return VoiceDone(
        title: 'Already there',
        headline: headline,
        lines: const ['Pulse had this move from your bank. Nothing added.'],
      );
    }
    final done = VoiceDone(
      title: 'Moved',
      headline: headline,
      lines: const ['Between your own accounts, so it is not spending'],
      undo: undoAll,
      redo: () async {
        for (final s in steps) {
          await s.redo();
        }
      },
    );
    session.move = done;
    return done;
  }

  /// The bank's own line for one side of the move, when it already came in:
  /// the same amount on the same account within two days, already a movement
  /// or not filed as anything yet.
  Transaction? _bankLeg(
    List<Transaction> txs,
    String accountId,
    double amount,
    DateTime? on, {
    required bool income,
  }) {
    final day = on ?? AppClock.now();
    final hits = [
      for (final t in txs)
        if (t.cardId == accountId &&
            t.isIncome == income &&
            !typedOrSpoken(t) &&
            (t.shownAmount - amount).abs() < 0.005 &&
            t.shownCurrency == _home &&
            t.date.difference(day).abs() <= const Duration(days: 2) &&
            (t.isOwnTransfer ||
                t.category.isTransfer ||
                t.category.id == 'other' ||
                t.category.id == 'other_income'))
          t,
    ];
    return hits.length == 1 ? hits.single : null;
  }

  Future<_Leg> _adoptLeg(Transaction t) async {
    if (t.isOwnTransfer || t.category.isTransfer) return _Leg.unchanged;
    Future<void> apply() => repo.recategorise(t.id, _moveOut);
    await apply();
    return _Leg(
      () => repo.recategorise(t.id, t.category, byYou: t.categoryByYou),
      apply,
    );
  }

  Future<_Leg> _addLeg(
    List<Transaction> before, {
    required String id,
    required String name,
    required double amount,
    required DateTime? on,
    required bool income,
    required String note,
  }) async {
    final tx = await repo.addManualTransaction(
      merchant: name,
      amount: amount,
      category: income ? _moveIn : _moveOut,
      date: on,
      accountId: id,
      note: note.trim().isEmpty ? null : saidNote(note),
    );
    final had = before.where((t) => t.id == tx.id).firstOrNull;
    if (had != null) {
      // It joined a line the bank had already reported: that line stays.
      return _Leg(
        () => repo.recategorise(had.id, had.category, byYou: had.categoryByYou),
        () => repo.recategorise(had.id, _moveOut),
      );
    }
    return _Leg(
      () => repo.deleteTransaction(tx.id),
      () => repo.restoreTransaction(tx.id),
    );
  }

  // ---- card bill -------------------------------------------------------------

  /// The same as "Mark as paid" on a card: a payment into the card that is
  /// not spending, which the bank's own text or email later joins.
  Future<VoiceOutcome> _payBill(VoiceCommand cmd) async {
    final card = cards.where((c) => c.id == cmd.cardId).firstOrNull;
    if (card == null) {
      return VoiceNeeds(
        cmd.asking(VoiceAsk.card, options: [for (final c in cards) c.id]),
      );
    }
    final name = cardLabel(card);
    var amount = cmd.amount;
    if (amount == null && cmd.fullBill) {
      amount = dueInfo(card).totalDue;
      if (amount <= 0) return VoiceNotDone('Nothing is due on $name.');
    } else if (amount == null || amount <= 0) {
      return VoiceNeeds(cmd.asking(VoiceAsk.amount));
    } else if (_otherCurrency(cmd.currency, 'AED')) {
      return const VoiceNotDone('Your cards bill in AED. Say it in AED.');
    }
    final r = await repo.markCardPaid(
      accountId: card.id,
      amount: amount,
      date: voiceDate(cmd.drafts.firstOrNull?.daysAgo ?? 0),
    );
    final headline = '${Money.aed(amount)} · $name';
    if (r.alreadyLogged) {
      return VoiceDone(
        title: 'Already paid',
        headline: headline,
        lines: const ['Pulse already had this payment. Nothing added.'],
      );
    }
    final id = r.transaction.id;
    final from = _accountName(cmd.fromAccountId);
    if (from != null) {
      try {
        await repo.setTransactionNote(id, 'Paid from $from');
      } on Object {
        // The payment is saved either way.
      }
    }
    final done = VoiceDone(
      title: 'Bill paid',
      headline: headline,
      lines: [
        if (from != null) 'From $from',
        'A card bill, so it is not spending',
      ],
      undo: () => repo.deleteTransaction(id),
      redo: () => repo.restoreTransaction(id),
    );
    session.move = done;
    return done;
  }

  // ---- settle up -------------------------------------------------------------

  /// Money back from a person, or to them: one line on the ledger, and their
  /// open splits settled with it, the way auto settle does it. Settled money
  /// is neither income nor spending.
  Future<VoiceOutcome> _settle(VoiceCommand cmd) async {
    final groups = await repo.splitGroups();
    final said = cmd.person?.trim() ?? '';
    if (said.isEmpty) {
      return VoiceNeeds(
        cmd.asking(
          VoiceAsk.person,
          options: [
            for (final (m, v) in peopleBalances(
              groups,
              toHome: (v, c) {
                final r = _rate(c, _home);
                return r == null ? null : v * r;
              },
            ))
              if ((v > 0) == cmd.incoming) m.name,
          ],
        ),
      );
    }
    final incoming = cmd.incoming;
    final open = [
      for (final (g, s) in settleUpWith(groups, said))
        if ((s.to == 'me') == incoming) (g, s),
    ];
    // Each group's balance is in its own currency; the total is said in the
    // home one.
    final rates = <String, double>{};
    for (final (g, _) in open) {
      final kept = groups.firstWhere((x) => x.id == g).currency;
      final r = _rate(kept, _home);
      if (r == null || r <= 0) {
        return VoiceNotDone('There is no $kept to $_home rate yet. Try later.');
      }
      rates[g] = r;
    }
    double inHome((String, Settlement) x) => x.$2.amount * rates[x.$1]!;
    open.sort((a, b) => inHome(b).compareTo(inHome(a)));
    final sum = open.fold(0.0, (a, x) => a + inHome(x));
    // Converted, the paise are not real any more: whole rupees.
    final converted = _home != 'AED' && rates.values.any((r) => r != 1);
    final owed = converted ? sum.roundToDouble() : (sum * 100).round() / 100;
    final person =
        splitPeople(groups)
            .where((p) => p.name.toLowerCase() == said.toLowerCase())
            .firstOrNull
            ?.name ??
        said;
    if (_otherCurrency(cmd.currency, _home)) {
      return VoiceNotDone('Say the amount in $_home to settle it by voice.');
    }
    final amount = cmd.amount ?? (owed > 0 ? owed : null);
    if (amount == null || amount <= 0) {
      return VoiceNotDone(
        incoming
            ? '$person does not owe you anything.'
            : 'You do not owe $person anything.',
      );
    }

    final before = await repo.transactions();
    final draft = cmd.drafts.firstOrNull;
    final saved = await saveVoiceDraft(
      repo,
      VoiceDraft(
        transcript: cmd.transcript,
        amount: amount,
        currency: _home,
        homeCurrency: _home,
        merchant: person,
        categoryId: incoming ? 'other_income' : 'other',
        income: incoming,
        daysAgo: draft?.daysAgo ?? 0,
      ),
      accountId: incoming ? null : (cmd.cardId ?? draft?.cardId),
    );
    final had = before.where((t) => t.id == saved.txId).firstOrNull;
    if (had != null && had.excluded) {
      // The bank reported it first and it was settled then.
      await repo.recategorise(had.id, had.category, byYou: had.categoryByYou);
      return VoiceDone(
        title: 'Already settled',
        headline: '${_money(amount)} · $person',
        lines: const ['Pulse had this from your bank. Nothing added.'],
      );
    }
    Future<void> dropLine() => had != null
        ? repo.recategorise(had.id, had.category, byYou: had.categoryByYou)
        : repo.deleteTransaction(saved.txId);
    Future<void> restoreLine() async {
      if (had == null) await repo.restoreTransaction(saved.txId);
    }

    final ledger = repo is SplitLedger ? repo as SplitLedger : null;
    final records = <(String, String)>[];
    Future<void> settle() async {
      final all = (owed - amount).abs() < (converted ? 0.5 : 0.005);
      var left = amount;
      for (final (i, (g, s)) in open.indexed) {
        final rate = rates[g]!;
        // Whatever is over goes on the last one, so it shows as owed back.
        final part =
            all || (i < open.length - 1 && left >= s.amount * rate - 0.005)
            ? s.amount
            : left / rate;
        if (part < 0.005) break;
        final paid = await repo.markSettlementPaid(
          g,
          from: s.from,
          to: s.to,
          amount: part,
        );
        records.add((g, paid.id));
        await repo.confirmSettlement(g, paid.id);
        left -= part * rate;
      }
      if (open.isNotEmpty) await ledger?.markSplitPayback(saved.txId);
    }

    Future<void> unsettle() async {
      for (final (g, id) in records) {
        await repo.undoSettlement(g, id);
      }
      records.clear();
      if (open.isNotEmpty)
        await ledger?.markSplitPayback(saved.txId, on: false);
    }

    try {
      await settle();
    } on Object {
      await unsettle();
      await dropLine();
      rethrow;
    }
    final after = owed - amount;
    final done = VoiceDone(
      title: open.isEmpty ? 'Recorded' : 'Settled',
      headline: incoming
          ? '${_money(amount)} from $person'
          : '${_money(amount)} to $person',
      lines: [
        if (open.isEmpty)
          incoming
              ? 'No open split with $person, so it is money in'
              : 'No open split with $person, so it counts as spending'
        else if (after.abs() < (converted ? 0.5 : 0.01))
          'You and $person are square'
        else if ((after > 0) == incoming)
          '$person owes you ${_money(after.abs())}'
        else
          'You owe $person ${_money(after.abs())}',
      ],
      undo: () async {
        await unsettle();
        await dropLine();
      },
      redo: () async {
        await restoreLine();
        await settle();
      },
    );
    session.move = done;
    return done;
  }

  // ---- the last payment ------------------------------------------------------

  /// Payments to choose from when "that" is not clear, newest first. Only
  /// your own entries when it is about removing one.
  List<Transaction> _choices(List<Transaction> txs, {bool mineOnly = false}) {
    final out = [
      for (final t in txs)
        if (!t.isOwnTransfer &&
            !t.category.isTransfer &&
            (!mineOnly || typedOrSpoken(t)))
          t,
    ]..sort((a, b) => b.date.compareTo(a.date));
    return out.take(4).toList();
  }

  VoiceOutcome _which(
    VoiceCommand cmd,
    List<Transaction> txs, {
    bool mineOnly = false,
  }) {
    final from = _choices(txs, mineOnly: mineOnly);
    return from.isEmpty
        ? const VoiceNotDone('There is no payment to change yet.')
        : VoiceNeeds(cmd.asking(VoiceAsk.target), payments: from);
  }

  /// For a command that came in asking [VoiceAsk.target].
  Future<VoiceOutcome> whichPayment(VoiceCommand cmd) async => _which(
    cmd,
    await repo.transactions(),
    mineOnly: cmd.intent == VoiceIntent.deleteLast,
  );

  static const _afterMove = VoiceNotDone(
    'That last one moved money, it was not a payment. Say “undo that”, then '
    'say it again.',
  );

  String _headline(Transaction t) =>
      '${t.isIncome ? '+' : ''}${Money.fmt(t.shownAmount, t.shownCurrency)}'
      ' · ${t.merchant}';

  Future<VoiceOutcome> _splitLast(VoiceCommand cmd, Transaction? target) async {
    if (target == null && session.move != null) return _afterMove;
    final txs = await repo.transactions();
    final tx = target ?? session.lastPayment(txs);
    if (tx == null) return _which(cmd, txs);
    final groups = await repo.splitGroups();
    final people = [
      for (final p in cmd.people)
        if (p.trim().isNotEmpty) p.trim(),
    ];
    if (people.isEmpty) {
      return VoiceNeeds(
        cmd.asking(
          VoiceAsk.person,
          options: [for (final p in splitPeople(groups).take(4)) p.name],
        ),
      );
    }
    if (tx.isIncome) {
      return const VoiceNotDone('That was money in, so there is no split.');
    }
    final had = splitForTransaction(groups, tx.id);
    if (had != null && had.$2.paidBy != 'me') {
      final who = had.$1.member(had.$2.paidBy)?.name ?? 'Someone else';
      return VoiceNotDone('$who paid that one. Change it in Splits.');
    }
    final others = {
      for (final e in cmd.shares.entries)
        if (people.any((p) => p.toLowerCase() == e.key.toLowerCase()))
          e.key.toLowerCase(): e.value,
    };
    // Said in the currency the payment is shown in; the split starts from
    // what was paid, as the Split button does.
    final paid = tx.shownAmount;
    final (paidIn, inPaid) = paidAsForSplit(tx);
    if (!splitCurrencies.contains(paidIn) || paid == 0) {
      return const VoiceNotDone(
        'There is no rate for that payment yet, so it can’t be split.',
      );
    }
    final toPaid = inPaid / paid;
    final mine = paid - others.values.fold(0.0, (a, b) => a + b);
    if (mine < -0.005) {
      return VoiceNotDone(
        'Those parts add up to more than ${Money.fmt(paid, tx.shownCurrency)}.',
      );
    }
    final ledger = repo is SplitLedger ? repo as SplitLedger : null;
    if (ledger == null) {
      return const VoiceNotDone('Splits are not available here.');
    }
    final known = {for (final p in splitPeople(groups)) p.name.toLowerCase()};
    final (groupId, ids) = await voiceSplitGroup(repo, groups, people);
    // Someone named with no part of their own keeps out of the sum only when
    // no parts were said at all.
    final shares = others.isEmpty
        ? null
        : <String, double>{
            'me': mine < 0 ? 0 : mine * toPaid,
            for (final e in ids.entries) e.value: (others[e.key] ?? 0) * toPaid,
          };
    final expense = await voiceSplitIn(
      repo,
      groupId,
      SplitExpense(
        id: 'new${tx.id}',
        title: tx.merchant,
        paidBy: 'me',
        amount: inPaid,
        participants: ['me', ...ids.values],
        date: tx.date,
        transactionId: tx.id,
        shares: shares,
      ),
      from: paidIn,
      tx: tx,
      bookRate: _bookRate,
    );
    late String madeId;
    Future<void> apply() async {
      if (had != null) await ledger.deleteSplitExpense(had.$1.id, had.$2.id);
      madeId = (await repo.addSplitExpense(groupId, expense)).id;
    }

    await apply();
    final myShare = others.isEmpty
        ? paid / (ids.length + 1)
        : mine < 0
        ? 0.0
        : mine;
    final line = VoiceSaved(
      txId: tx.id,
      amount: paid,
      myShare: myShare,
      merchant: tx.merchant,
      category: tx.category,
      income: false,
      splitWith: people,
      owed: {for (final p in people) p: others[p.toLowerCase()] ?? 0}
        ..removeWhere((_, v) => others.isEmpty),
      currency: tx.shownCurrency,
    ).splitLine;
    final fresh = [
      for (final p in people)
        if (!known.contains(p.toLowerCase())) p,
    ];
    final done = VoiceDone(
      title: 'Split',
      headline: _headline(tx),
      lines: [
        ?line,
        if (fresh.isNotEmpty)
          '${fresh.join(', ')} ${fresh.length == 1 ? 'is' : 'are'} new · '
              'added to Splits',
      ],
      undo: () async {
        await ledger.deleteSplitExpense(groupId, madeId);
        if (had != null) await repo.addSplitExpense(had.$1.id, had.$2);
      },
      redo: apply,
    );
    _changed(tx, done);
    return done;
  }

  void _changed(Transaction tx, VoiceDone done) {
    if (!session.payments.contains(tx.id)) session.payments = [tx.id];
    session
      ..move = null
      ..change = done;
  }

  Future<VoiceOutcome> _correctLast(
    VoiceCommand cmd,
    Transaction? target,
  ) async {
    final fix = cmd.correction;
    if (target == null && session.move != null) return _afterMove;
    final txs = await repo.transactions();
    final tx = target ?? session.lastPayment(txs);
    if (tx == null) return _which(cmd, txs);
    if (fix.isEmpty) return VoiceNeeds(cmd.asking(VoiceAsk.amount));
    if ((fix.amount != null || fix.currency != null) &&
        _otherCurrency(fix.currency, _home)) {
      return VoiceNotDone('Say the amount in $_home, or open the payment.');
    }
    final groups = await repo.splitGroups();
    final split = splitForTransaction(groups, tx.id);
    final theirs = split != null && split.$2.paidBy != 'me';

    final amount =
        fix.amount != null &&
            fix.amount! > 0 &&
            ((fix.amount! - tx.shownAmount).abs() >= 0.005 ||
                tx.shownCurrency != _home)
        ? fix.amount
        : null;
    if (amount != null && theirs) {
      return const VoiceNotDone(
        'That is your share of a split. Change the amount in Splits.',
      );
    }
    final name = fix.merchant?.trim() ?? '';
    final merchant = name.isEmpty || name == tx.merchant ? null : name;
    final date = fix.daysAgo == null ? null : _onDay(tx.date, fix.daysAgo!);
    SpendCategory? category;
    if (fix.categoryId != null && fix.categoryId != tx.category.id) {
      category = [
        ...SpendCategory.defaults,
        ...await repo.categories(),
      ].where((c) => c.id == fix.categoryId).firstOrNull;
      if (category != null && category.isIncome != tx.isIncome) category = null;
    }
    final card = tx.isIncome || fix.cardId == null || fix.cardId == tx.cardId
        ? null
        : fix.cardId;
    final cardName = card == null
        ? null
        : card == cashAccountKey
        ? 'Cash'
        : _accountName(card);

    // A split of this payment follows its new amount and name.
    SplitExpense? newSplit;
    if (split != null && !theirs && (amount != null || merchant != null)) {
      final e = split.$2;
      // The split is in its group's currency; the new amount in the home one.
      final kept = split.$1.currency;
      final rate = _rate(_home, kept);
      if (amount != null && rate == null) {
        return VoiceNotDone('There is no $_home to $kept rate yet. Try later.');
      }
      final now = amount == null
          ? null
          : (amount * rate! * 100).roundToDouble() / 100;
      var shares = e.shares;
      if (shares != null && now != null) {
        final others = shares.entries
            .where((x) => x.key != 'me')
            .fold(0.0, (a, x) => a + x.value);
        if (others > now + 0.005) {
          return VoiceNotDone(
            'The others’ parts of this split add up to more than '
            '${_money(amount!)}.',
          );
        }
        shares = {...shares, 'me': now - others};
      }
      newSplit = SplitExpense(
        id: e.id,
        title: merchant ?? e.title,
        paidBy: e.paidBy,
        amount: now ?? e.amount,
        participants: e.participants,
        date: e.date,
        shares: shares,
        transactionId: e.transactionId,
        originalAmount: now == null
            ? e.originalAmount
            : kept == _home
            ? null
            : amount,
        originalCurrency: now == null
            ? e.originalCurrency
            : kept == _home
            ? null
            : _home,
      );
    }

    final rows = [
      if (amount != null)
        VoiceChangeRow(
          'Amount',
          Money.fmt(tx.shownAmount, tx.shownCurrency),
          _money(amount),
        ),
      if (merchant != null) VoiceChangeRow('Shop', tx.merchant, merchant),
      if (category != null)
        VoiceChangeRow('Category', tx.category.label, category.label),
      if (date != null) VoiceChangeRow('Day', _day(tx.date), _day(date)),
      if (cardName != null)
        VoiceChangeRow(
          'Paid with',
          _accountName(tx.cardId) ?? tx.accountLabel,
          cardName,
        ),
    ];
    if (rows.isEmpty) {
      return VoiceDone(
        title: 'Already right',
        headline: _headline(tx),
        lines: const ['Nothing needed changing.'],
      );
    }

    final ledger = repo is SplitLedger ? repo as SplitLedger : null;
    final undos = <VoiceStep>[];
    Future<void> undo() async {
      for (final u in undos.reversed) {
        await u();
      }
      undos.clear();
    }

    Future<void> apply() async {
      try {
        if (amount != null || merchant != null || date != null) {
          final u = await repo.editTransaction(
            tx.id,
            merchant: merchant,
            amount: amount,
            date: date,
          );
          undos.add(() => repo.undoTransactionEdit(u));
        }
        if (category != null) {
          await repo.recategorise(tx.id, category);
          undos.add(
            () =>
                repo.recategorise(tx.id, tx.category, byYou: tx.categoryByYou),
          );
        }
        if (cardName != null) {
          await repo.setPaymentsCard([tx.id], card!);
          undos.add(() async {
            await repo.setPaymentsCard([tx.id], tx.cardId);
          });
        }
        if (newSplit != null && ledger != null) {
          final (g, e) = split!;
          await ledger.updateSplitExpense(g.id, newSplit);
          undos.add(() async {
            await ledger.updateSplitExpense(g.id, e);
          });
        }
      } on Object {
        await undo();
        rethrow;
      }
    }

    await apply();
    final done = VoiceDone(
      title: 'Changed',
      headline:
          '${tx.isIncome ? '+' : ''}'
          '${amount != null ? _money(amount) : Money.fmt(tx.shownAmount, tx.shownCurrency)}'
          ' · ${merchant ?? tx.merchant}',
      changes: rows,
      undo: undo,
      redo: apply,
    );
    _changed(tx, done);
    return done;
  }

  /// "undo that", "delete the last one". What the bank reported is never
  /// removed.
  Future<VoiceOutcome> _deleteLast(
    VoiceCommand cmd,
    Transaction? target,
  ) async {
    if (target == null) {
      // The newest thing said wins: a move, or a fix when they said "undo".
      final move = session.move, change = session.change;
      final undoWord = RegExp(r'\bundo\b', caseSensitive: false);
      final last = move ?? (undoWord.hasMatch(cmd.transcript) ? change : null);
      if (last?.undo != null) {
        await last!.undo!();
        session.undone(last);
        final wasMove = identical(last, move);
        return VoiceDone(
          title: 'Undone',
          headline: last.headline,
          lines: [
            wasMove ? 'It is as if it was never said' : 'Back to how it was',
          ],
          changes: [
            for (final r in last.changes)
              VoiceChangeRow(r.label, r.after, r.before),
          ],
          undo: last.redo == null
              ? null
              : () async {
                  await last.redo!();
                  wasMove ? session.move = last : session.change = last;
                },
        );
      }
    }
    final txs = await repo.transactions();
    final said = session.payments.toSet();
    final all = target != null
        ? [target]
        : [
            // Everything said in that one sentence goes, as Undo does.
            for (final t in txs)
              if (said.contains(t.id)) t,
          ];
    if (all.isEmpty) {
      final t = session.lastPayment(txs);
      if (t == null) return _which(cmd, txs, mineOnly: true);
      all.add(t);
    }
    final mine = all.where(typedOrSpoken).toList();
    if (mine.isEmpty) {
      return const VoiceNotDone(
        'Your bank reported that payment, so I left it as it is.',
      );
    }
    final groups = await repo.splitGroups();
    final ledger = repo is SplitLedger ? repo as SplitLedger : null;
    Future<void> remove() async {
      for (final t in mine) {
        final split = splitForTransaction(groups, t.id);
        if (split != null) {
          await ledger?.deleteSplitExpense(split.$1.id, split.$2.id);
        }
        if (split == null || split.$2.paidBy == 'me') {
          await repo.deleteTransaction(t.id);
        }
      }
      session.logged(const []);
    }

    Future<void> restore() async {
      for (final t in mine) {
        final split = splitForTransaction(groups, t.id);
        final theirs = split != null && split.$2.paidBy != 'me';
        if (!theirs) await repo.restoreTransaction(t.id);
        if (split != null) {
          await repo.addSplitExpense(split.$1.id, split.$2);
        }
        // My share of what they paid is written again, under Other.
        if (theirs && t.category.id != 'other') {
          await repo.recategorise(t.id, t.category, byYou: t.categoryByYou);
        }
      }
      session.logged([for (final t in mine) t.id]);
    }

    await remove();
    return VoiceDone(
      title: 'Removed',
      headline: mine.length == 1
          ? _headline(mine.single)
          : '${mine.length} payments',
      lines: [
        if (mine.length > 1)
          for (final t in mine) _headline(t),
        if (mine.any((t) => splitForTransaction(groups, t.id) != null))
          'Its split is gone too',
      ],
      undo: restore,
      redo: remove,
    );
  }
}

/// One side of a move, and how to take it back.
class _Leg {
  const _Leg(this.undo, this.redo, {this.changed = true});
  final VoiceStep undo, redo;
  final bool changed;
  static Future<void> _none() async {}
  static const unchanged = _Leg(_none, _none, changed: false);
}

/// The day [daysAgo] days back, or null when [was] is already on it.
DateTime? _onDay(DateTime was, int daysAgo) {
  final to = voiceDate(daysAgo) ?? AppClock.now();
  return _day(to) == _day(was) ? null : to;
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "5 Dec", on the UAE calendar the ledger is kept on.
String _day(DateTime at) {
  final d = at.toUtc().add(const Duration(hours: 4));
  return '${d.day} ${_months[d.month - 1]}';
}

/// The same command with one thing different.
extension VoiceCommandWith on VoiceCommand {
  VoiceCommand _copy({
    VoiceIntent? intent,
    VoiceAsk? Function()? ask,
    List<String>? options,
    String? person,
    String? fromAccountId,
    String? toAccountId,
    String? cardId,
    List<String>? people,
    VoiceCorrection? correction,
  }) => VoiceCommand(
    intent: intent ?? this.intent,
    transcript: transcript,
    confidence: confidence,
    ask: ask == null ? this.ask : ask(),
    maybe: maybe,
    options: options ?? this.options,
    drafts: drafts,
    amount: amount,
    currency: currency,
    person: person ?? this.person,
    incoming: incoming,
    fromAccountId: fromAccountId ?? this.fromAccountId,
    toAccountId: toAccountId ?? this.toAccountId,
    cardId: cardId ?? this.cardId,
    fullBill: fullBill,
    people: people ?? this.people,
    shares: shares,
    correction: correction ?? this.correction,
    screen: screen,
    topic: topic,
    changeWhat: changeWhat,
    changeName: changeName,
  );

  VoiceCommand asking(VoiceAsk? what, {List<String> options = const []}) =>
      _copy(ask: () => what, options: options);

  VoiceCommand meaning(VoiceIntent intent) =>
      _copy(intent: intent, ask: () => null, options: const []);

  VoiceCommand withCard(String id) => _copy(
    cardId: id,
    intent: intent == VoiceIntent.transfer ? VoiceIntent.payCardBill : null,
    ask: () => null,
    correction: intent != VoiceIntent.correctLast
        ? null
        : VoiceCorrection(
            amount: correction.amount,
            currency: correction.currency,
            merchant: correction.merchant,
            categoryId: correction.categoryId,
            daysAgo: correction.daysAgo,
            cardId: id,
          ),
  );

  /// A tapped account fills the side that was missing, "from" first.
  VoiceCommand withAccount(String id) => fromAccountId == null
      ? _copy(fromAccountId: id, ask: () => null)
      : _copy(toAccountId: id, ask: () => null);

  VoiceCommand withPerson(String name) => intent == VoiceIntent.splitLast
      ? _copy(people: [name], ask: () => null)
      : _copy(person: name, ask: () => null);
}
