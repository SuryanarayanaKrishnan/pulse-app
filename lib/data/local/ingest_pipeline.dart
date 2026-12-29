import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../core/currency/capture_currency.dart';
import '../../core/engine/alert_fields.dart';
import '../../core/engine/card_value.dart';
import '../../core/engine/dates.dart';
import '../../core/engine/dedupe.dart';
import '../../core/engine/habit_model.dart';
import '../../core/engine/holds.dart';
import '../../core/engine/account_digits.dart';
import '../../core/engine/account_roles.dart';
import '../../core/engine/indian_banks.dart'
    show indianBankFromSender, indianBankNamed;
import '../../core/engine/institutions.dart';
import '../../core/engine/mail_detector.dart' show descriptorAliasesFor;
import '../../core/engine/receipts/receipt_booking.dart';
import '../../core/engine/receipts/receipt_matcher.dart' show Charge;
import '../digit_suggestion.dart';
import '../../core/engine/merchants.dart';
import '../../core/engine/message_sense.dart';
import '../../core/engine/own_transfers.dart';
import '../../core/engine/owner_name.dart' show namesOwnPayee;
import '../../core/engine/wallet_parser.dart' show walletNamed;
import '../../core/learning/global_merchant_map.dart';
import '../../core/learning/merchant_memory.dart';
import '../../core/engine/rewards.dart';
import '../../core/engine/rule_engine.dart';
import '../../core/engine/salary.dart';
import '../../core/engine/second_look.dart';
import '../../core/engine/sms_parser.dart';
import '../../core/engine/superapps.dart';
import '../../core/engine/transfer_form.dart';
import '../../core/engine/transfer_match.dart' show moveReferences, namesBank;
import '../../core/engine/types.dart';
import '../../core/engine/unread_message.dart';
import 'card_cycles.dart';
import 'card_dues_store.dart' show recordDueNotice;
import 'tabby_instalments_store.dart'
    show recordTabbyReceipt, recordTabbySchedule;
import 'database.dart';
import 'ids.dart';
import 'own_transfers_store.dart';
import 'remittance_store.dart';
import 'returned_moves.dart';
import 'transfer_links.dart' show relinkTransfers;
import '../../core/utils/app_clock.dart';

/// Structured fields supplied by a capture that already knows them (the iOS
/// Shortcut, a wallet notification parsed natively).
class IngestFields {
  const IngestFields({
    required this.amountMinor,
    String? currency,
    this.direction = 'debit',
    this.merchant,
    this.last4,
    this.postedAt,
    this.dateOnly = false,
  }) : statedCurrency = currency;
  final int amountMinor;
  final String direction;

  /// The currency the capture named, or null when it named none (an Apple
  /// Pay Shortcut with no currency): the pipeline then books it in the bank's
  /// own currency or the home currency (#580).
  final String? statedCurrency;

  /// [statedCurrency], or AED when none was named (for older callers; the
  /// pipeline itself reads [statedCurrency]).
  String get currency => statedCurrency ?? 'AED';
  final String? merchant, last4;
  final DateTime? postedAt;

  /// [postedAt] is only right to the day (a late screenshot or receipt).
  final bool dateOnly;

  Map<String, Object?> toJson() => {
    'amount_minor': amountMinor,
    'currency': ?statedCurrency,
    'direction': direction,
    if (merchant != null) 'merchant': merchant,
    if (last4 != null) 'last4': last4,
    if (postedAt != null) 'posted_at': postedAt!.toUtc().toIso8601String(),
    if (dateOnly) 'date_only': true,
  };

  static IngestFields? fromJson(Object? j) {
    if (j is! Map) return null;
    final amount = (j['amount_minor'] as num?)?.toInt();
    if (amount == null || amount <= 0) return null;
    return IngestFields(
      amountMinor: amount,
      // No currency named: left for the pipeline to fill in (#580).
      currency: switch ((j['currency'] as String?)?.trim()) {
        final String c when c.isNotEmpty => c.toUpperCase(),
        _ => null,
      },
      direction: j['direction'] == 'credit' ? 'credit' : 'debit',
      merchant: j['merchant'] as String?,
      last4: j['last4'] as String?,
      postedAt: j['posted_at'] == null
          ? null
          : DateTime.tryParse('${j['posted_at']}'),
      dateOnly: j['date_only'] == true,
    );
  }
}

/// One captured message, as the capture layer hands it over (the same shape
/// the ingest queue stores).
class IngestInput {
  const IngestInput({
    required this.channel,
    this.rawText,
    this.sender,
    this.institution,
    this.receivedAt,
    this.externalId,
    this.appName,
    this.title,
    this.fields,
    this.historic = false,
  });

  final TxnSource channel;

  /// Read from history (a Gmail backfill), not arriving now. History never
  /// pops a "Logged" banner, and it never adds a payment to a stretch the
  /// person already brought in from a sheet or a statement: there it can only
  /// confirm a row that is already there.
  final bool historic;
  final String? rawText, sender, institution, externalId, appName, title;
  final DateTime? receivedAt;
  final IngestFields? fields;

  /// From a queue payload (`IngestRequestDto.toJson`). Notifications from a
  /// known wallet app are filed under that wallet.
  factory IngestInput.fromPayload(TxnSource channel, Map<String, Object?> p) {
    final app = (p['app_name'] as String?)?.toLowerCase() ?? '';
    var ch = channel;
    if (ch == TxnSource.notification) {
      if (app.contains('samsung')) {
        ch = TxnSource.samsungWallet;
      } else if (app.contains('google') ||
          app.contains('wallet') ||
          app.contains('gms')) {
        ch = TxnSource.googleWallet;
      }
    }
    return IngestInput(
      channel: ch,
      rawText: p['raw_text'] as String?,
      sender: p['sender'] as String?,
      institution: p['institution'] as String?,
      receivedAt: p['received_at'] == null
          ? null
          : DateTime.tryParse('${p['received_at']}'),
      externalId: p['external_id'] as String?,
      appName: p['app_name'] as String?,
      title: p['title'] as String?,
      fields: IngestFields.fromJson(p['fields']),
      historic: p['historic'] == true,
    );
  }

  Map<String, Object?> toJson() => {
    'channel': channel.wire,
    if (rawText != null) 'raw_text': rawText,
    if (sender != null) 'sender': sender,
    if (institution != null) 'institution': institution,
    if (receivedAt != null)
      'received_at': receivedAt!.toUtc().toIso8601String(),
    if (externalId != null) 'external_id': externalId,
    if (appName != null) 'app_name': appName,
    if (title != null) 'title': title,
    if (fields != null) 'fields': fields!.toJson(),
    if (historic) 'historic': true,
  };

  static IngestInput fromStored(Map<String, Object?> j) =>
      IngestInput.fromPayload(
        TxnSource.tryParse(j['channel'] as String?) ?? TxnSource.sms,
        j,
      );
}

enum IngestStatus {
  /// A new transaction was stored.
  stored,

  /// The purchase was already known (statement or another channel); sources merged.
  merged,

  /// The same message was seen before.
  duplicate,

  /// Parsed, but no account matches it yet. Kept for [IngestPipeline.reprocessPending].
  needsReview,

  /// Not a transaction (OTP, promotion, unknown format). Nothing is stored.
  ignored,

  /// A merchant's pre-authorisation notice (hold, settlement or release) was
  /// applied to a held transaction, or remembered for the bank's own alert.
  holdUpdated,
}

/// What the card earned for a captured purchase.
/// Tag on a credit that gives money back for an earlier purchase. Budgets
/// net it against that category's spend.
const refundTag = 'refund';

/// On the side known only from a message about both accounts, until that
/// account's own alert is here.
const assumedSideTag = 'assumed_side';

/// On that side once both have told of it.
const assumedMetTag = 'assumed_met';

/// Money sent abroad can take days to land.
const _onItsWay = Duration(days: 5);

final _atAShop = RegExp(
  r'\b(?:purchase|spent|pos|merchant|card (?:ending )?(?:with )?[xX*]*\d{4} (?:was|has been) used)\b',
  caseSensitive: false,
);

final _refundWords = RegExp(
  r'\b(refund(?:ed)?|rfnd|reversal|reversed|returned to your card)\b',
  caseSensitive: false,
);

/// Firms that send money abroad greet the person by name too.
final _moneyFirm = RegExp(
  r'@(?:[\w\-]+\.)*(?:wise|remitly|westernunion|[a-z]*ansari[a-z]*|lulu[a-z]*|[a-z]*exchange)\.|^(?:[a-z]{2}-)?(?:al ?ansari|lulu|wise|remitly|western ?union)[\w ]*$',
  caseSensitive: false,
);

bool looksLikeRefund(String text) => _refundWords.hasMatch(text);

class RewardOutcome {
  const RewardOutcome({
    required this.accountId,
    required this.cardTitle,
    required this.earnedValueMinor,
    required this.ratePct,
    required this.rule,
    this.capLimitAed,
    this.capUsedAed,
    this.nudge,
    this.suggestedAccountId,
    this.check,
  });
  final String accountId, cardTitle;
  final int earnedValueMinor;
  final double ratePct;
  final String? rule;

  /// Cap of the rule that applied, in AED of reward, and what is used after
  /// this purchase. Null when uncapped.
  final double? capLimitAed, capUsedAed;
  final String? nudge, suggestedAccountId;

  /// Right/wrong card result for this payment; null when there is nothing
  /// to compare (a single card, nothing earnable).
  final CardCheck? check;
}

class IngestOutcome {
  const IngestOutcome(
    this.status, {
    this.transactionId,
    this.reward,
    this.reason,
  });
  final IngestStatus status;
  final String? transactionId;
  final RewardOutcome? reward;
  final String? reason;

  bool get isNew => status == IngestStatus.stored;

  @override
  String toString() =>
      'IngestOutcome($status${reason == null ? '' : ', $reason'})';
}

/// The AED amount an alert says was billed for a foreign-currency payment
/// ("... USD 50.00 ... AED 183.63 ..."), never the limit or balance it also
/// names. Null when it names none.
int? billedAedMinor(String text, int foreignMinor) => homeAmount(text);

/// The on-device ingest pipeline: parse, de-duplicate, resolve the account,
/// categorise, store and work out what the card earned. Mirrors the
/// backend's `process_raw_ingest`, with every step running on the phone.
class IngestPipeline {
  IngestPipeline(
    this.db, {
    ParserRegistry? registry,
    DateTime Function()? clock,
    this.globalMap,
    this.memory,
    this.aiFallback,
    this._homeCurrency,
  }) : registry = registry ?? defaultParserRegistry,
       _clock = clock ?? AppClock.now;

  final PulseDatabase db;

  /// Default categories for common merchants; used after the user's rules and
  /// the built-in dictionary.
  final GlobalMerchantMap? globalMap;

  /// The person's own earlier category choices (on this phone only).
  final MerchantMemory? memory;
  final ParserRegistry registry;

  /// Asked only when the rules read nothing from a message. May return null.
  /// Must never throw into the pipeline (a failure here means "no guess").
  final Future<ParsedTransaction?> Function(IngestInput input)? aiFallback;
  final DateTime Function() _clock;
  final String Function()? _homeCurrency;

  /// The person's home currency (ISO code): what a capture with no currency
  /// of its own books in (#580). AED until the app says otherwise.
  String get homeCurrency {
    final c = _homeCurrency?.call().trim().toUpperCase();
    return c == null || c.isEmpty ? 'AED' : c;
  }

  final _results = StreamController<IngestOutcome>.broadcast();

  /// Every outcome that produced a new transaction, for the reward banner.
  Stream<IngestOutcome> get results => _results.stream;

  Future<void> dispose() async {
    await _results.close();
    await _dueChanges.close();
  }

  final _dueChanges = StreamController<void>.broadcast();

  /// Fires when a card's due date or amount was learned from a message (a
  /// Tabby "payment due" email), so reminders can be planned again.
  Stream<void> get cardDueChanges => _dueChanges.stream;

  /// Runs one message through the pipeline. Never throws for bad input.
  Future<IngestOutcome> ingest(IngestInput input) async {
    final text = input.rawText ?? '';
    // OTP messages are dropped before anything is parsed, hashed or stored.
    if (input.fields == null &&
        (isOtpMessage(text) || isOtpMessage(input.title ?? ''))) {
      return const IngestOutcome(IngestStatus.ignored, reason: 'otp');
    }
    if (input.fields == null && text.isNotEmpty) {
      // A card's "payment due" message is not a purchase: keep its due date
      // and amount for the reminders.
      if (await recordDueNotice(db, text, input.receivedAt ?? _clock())) {
        _dueChanges.add(null);
        return const IngestOutcome(IngestStatus.ignored, reason: 'card_due');
      }
      // Tabby pay-later emails: the schedule, or a receipt for one payment.
      final at = input.receivedAt ?? _clock();
      if (await recordTabbySchedule(db, text, at) ||
          await recordTabbyReceipt(db, text, at)) {
        _dueChanges.add(null);
        return const IngestOutcome(
          IngestStatus.ignored,
          reason: 'tabby_instalments',
        );
      }
    }
    if (input.fields == null &&
        input.sender != null &&
        (bankFromEmailSender(input.sender) != null ||
            indianBankFromSender(input.sender) != null ||
            _moneyFirm.hasMatch(input.sender!) ||
            institutions.fromSender(input.sender!) != null)) {
      await learnOwnerName(db, text);
      if (_moneyFirm.hasMatch(input.sender!)) {
        await learnRemittanceSlip(db, text, input.receivedAt ?? _clock());
      }
    }
    // One message about both of the person's own accounts (#704).
    if (input.fields == null) {
      final own =
          parseOwnTransferNotice(text) ?? await _formBetweenOwn(input, text);
      final byRole = own == null ? await _betweenByRoles(input, text) : null;
      if (own != null || byRole != null) {
        final done = await _ingestOwnTransfer(
          input,
          own ?? byRole!.$1,
          text,
          told: byRole?.$2 ?? Direction.debit,
        );
        if (done != null) return done;
      }
    }
    await voidExpiredHolds();
    final notice = input.fields == null
        ? parseHoldNotice(text, sender: input.sender, subject: input.title)
        : null;
    var parsed = notice == null ? _parse(input) : null;
    if (notice == null && input.fields == null) {
      parsed = secondLook(
        parsed,
        text,
        sender: _senderBank(input),
        own: await _ownEnds(),
        receivedAt: input.receivedAt,
        knownSender: !registry.isStrangerSender(input.sender),
      );
    }
    var viaAi = false;
    final knownSender =
        input.institution != null || !registry.isStrangerSender(input.sender);
    if (notice == null &&
        parsed == null &&
        input.fields == null &&
        knownSender) {
      try {
        parsed = await aiFallback?.call(input);
        viaAi = parsed != null;
      } on Object catch (e) {
        debugPrint('AI fallback failed: $e');
      }
    }
    // Nothing read it with confidence, but it still looks like a bank or a
    // wallet saying money moved: keep it for the "Couldn't read" list
    // rather than dropping a real payment.
    final unread =
        notice == null &&
        parsed == null &&
        input.fields == null &&
        looksLikeUnreadMoneyMessage(text, knownSender: knownSender);
    if (notice == null && parsed == null && !unread) {
      return const IngestOutcome(
        IngestStatus.ignored,
        reason: 'not_a_transaction',
      );
    }
    final hash = computeExternalHash(
      input.channel,
      externalId: input.externalId,
      sender: input.sender,
      rawText: text,
      fieldsJson: input.fields == null
          ? null
          : jsonEncode(input.fields!.toJson()),
      receivedAt: input.receivedAt,
    );
    final seen = await (db.select(
      db.rawIngests,
    )..where((r) => r.externalHash.equals(hash))).getSingleOrNull();
    if (seen != null) {
      return IngestOutcome(
        IngestStatus.duplicate,
        transactionId: seen.transactionId,
      );
    }
    if (await _isRedelivery(input, text)) {
      return const IngestOutcome(IngestStatus.duplicate, reason: 'redelivered');
    }
    final rawId = newId();
    await db
        .into(db.rawIngests)
        .insert(
          RawIngestsCompanion.insert(
            id: rawId,
            channel: input.channel.wire,
            externalHash: hash,
            payload: jsonEncode(input.toJson()),
            parseStatus: Value(unread ? unreadStatus : 'pending'),
          ),
        );
    if (unread) {
      return const IngestOutcome(IngestStatus.ignored, reason: 'couldnt_read');
    }
    if (notice != null) {
      final txId = await applyHoldNotice(
        notice,
        at: input.receivedAt ?? _clock(),
      );
      await _markRaw(rawId, 'parsed', txId: txId);
      return IngestOutcome(
        IngestStatus.holdUpdated,
        transactionId: txId,
        reason: notice.kind.name,
      );
    }
    final outcome = await _process(
      rawId,
      input,
      parsed!,
      text,
      extraTags: viaAi ? const [aiReadTag] : const [],
    );
    if (outcome.isNew && !input.historic) _results.add(outcome);
    return outcome;
  }

  Future<List<OwnEnd>> _ownEnds() async => [
    for (final a in await (db.select(
      db.accounts,
    )..where((a) => a.deletedAt.isNull())).get())
      if ((a.type == 'bank' || a.type == 'credit_card') && a.last4 != null)
        OwnEnd(
          id: a.id,
          digits: a.last4!,
          currency: a.currency,
          isCard: a.type == 'credit_card',
          bank: a.institution == null ? null : _bankKey(a.institution!),
        ),
  ];

  /// The bank that wrote, when the sender or the caller says so.
  static String? _senderBank(IngestInput input) {
    final named =
        input.institution ??
        (input.sender == null
            ? null
            : institutions.fromSender(input.sender!) ??
                  bankFromEmailSender(input.sender) ??
                  indianBankFromSender(input.sender)?.key);
    return named == null ? null : _bankKey(named);
  }

  /// One message about two of the person's bank accounts, worded in a way
  /// nobody wrote down: found by the accounts it names and what the words
  /// next to each say. With it, which of the two the message is an alert of.
  Future<(OwnTransferNotice, Direction)?> _betweenByRoles(
    IngestInput input,
    String text,
  ) async {
    final own = await _ownEnds();
    final n = moveBetween(text, own);
    if (n == null) return null;
    if (!saysFinishedMove(text) &&
        !(saysOwnAccounts(text) &&
            saysMoneyMoved(text) &&
            !isNoMoneyMoved(text) &&
            MessageSense.of(text).moved > .3)) {
      return null;
    }
    OwnEnd end(String d) => own.firstWhere((e) => e.digits == d);
    final from = end(n.fromDigits), to = end(n.toDigits);
    // Digits alone can be a stranger's: the name or the bank has to agree.
    if (from.bank != to.bank &&
        !sentToOwnName(text) &&
        !namesOwnPayee(text) &&
        !saysOwnAccounts(text) &&
        !namesBank(text, to.bank) &&
        !namesBank(text, from.bank)) {
      return null;
    }
    final by = _senderBank(input);
    final sense = MessageSense.of(text);
    // The bank that keeps only one of them wrote about that one.
    final told = by == to.bank && by != from.bank
        ? Direction.credit
        : by == from.bank && by != to.bank
        ? Direction.debit
        : statedDirection(text) ??
              (sense.waySure > .6 ? sense.way : Direction.debit);
    // The bank it reached names where it came from; that bank tells its own
    // side.
    if (told == Direction.credit && from.bank != to.bank) return null;
    return (n, told);
  }

  /// Both digits are accounts of the person's at the one bank that wrote.
  static bool _sameBank(List<AccountRow> banks, OwnTransferNotice n) {
    final at = {
      for (final a in banks)
        if (a.last4 == n.fromDigits || a.last4 == n.toDigits) a.institution,
    };
    return at.length == 1 && at.single != null;
  }

  /// Books both sides of a transfer the bank told in one message, on the
  /// accounts that are in Pulse. Null when neither is: the message is then
  /// left out as before, so nobody gets accounts they never added.
  /// A confirmation form whose two ends are both bank accounts the person has
  /// here ("From account: ***5038 To account: ***4821 Beneficiary bank: Liv"):
  /// one message about both. The other bank's own message, if it writes, is
  /// the same credit told again.
  Future<OwnTransferNotice?> _formBetweenOwn(
    IngestInput input,
    String text,
  ) async {
    final two = parseTwoAmountForm(text);
    if (two != null) {
      final banks = await (db.select(
        db.accounts,
      )..where((a) => a.deletedAt.isNull() & a.type.equals('bank'))).get();
      bool mine(String digits, String? ccy) =>
          banks.where((a) => a.last4 == digits && a.currency == ccy).length ==
          1;
      if (mine(two.fromDigits, two.currency) &&
          mine(two.toDigits, two.arrivedCurrency ?? two.currency) &&
          (sentToOwnName(text) ||
              namesOwnPayee(text) ||
              saysOwnAccounts(text) ||
              _sameBank(banks, two))) {
        return two;
      }
      if (two.arrivedCurrency != null) return null;
    }
    final f = parseTransferForm(text);
    if (f == null || f.toCard || f.fromDigits == f.toDigits) return null;
    // What arrives in another currency is not on the form for certain.
    if (sendsAbroad(text)) return null;
    final accounts = await (db.select(
      db.accounts,
    )..where((a) => a.deletedAt.isNull() & a.type.equals('bank'))).get();
    AccountRow? at(String digits) {
      final hit = accounts.where((a) => a.last4 == digits).toList();
      return hit.length == 1 ? hit.single : null;
    }

    final from = at(f.fromDigits), to = at(f.toDigits);
    if (from == null || to == null) return null;
    if (from.currency != f.currency || to.currency != f.currency) return null;
    // Digits alone can be a stranger's: the name or the bank has to agree.
    final same = from.institution == to.institution;
    if (!sentToOwnName(text) && !same && !namesBank(text, to.institution)) {
      return null;
    }
    return OwnTransferNotice(
      amountMinor: f.amountMinor,
      currency: f.currency,
      fromDigits: f.fromDigits,
      toDigits: f.toDigits,
    );
  }

  Future<IngestOutcome?> _ingestOwnTransfer(
    IngestInput input,
    OwnTransferNotice n,
    String text, {
    Direction told = Direction.debit,
  }) async {
    final accounts = await (db.select(
      db.accounts,
    )..where((a) => a.deletedAt.isNull())).get();
    final bank =
        input.institution ??
        (input.sender == null
            ? null
            : institutions.fromSender(input.sender!) ??
                  bankFromEmailSender(input.sender));
    final toCard = accounts.any(
      (a) => a.last4 == n.toDigits && a.type == 'credit_card',
    );
    ParsedTransaction side(String digits, Direction d) => ParsedTransaction(
      amountMinor: d == Direction.credit
          ? n.arrivedMinor ?? n.amountMinor
          : n.amountMinor,
      currency: d == Direction.credit
          ? n.arrivedCurrency ?? n.currency
          : n.currency,
      direction: d,
      merchantRaw: toCard
          ? 'Card payment'
          : d == Direction.debit
          ? 'Transfer to own account'
          : 'Transfer from own account',
      last4: digits,
      postedAt: input.receivedAt,
      institution: bank,
      confidence: 0.85,
    );
    final sides = [
      side(n.fromDigits, Direction.debit),
      side(n.toDigits, Direction.credit),
    ];
    final known = [
      for (final p in sides)
        if (_resolveAccount(accounts, p) case final a?
            when a.type == 'bank' ||
                a.type == unconfirmedType ||
                (a.type == 'credit_card' && p.direction == Direction.credit))
          (p, a),
    ];
    if (known.isEmpty) return null;
    if (await _isRedelivery(input, text)) {
      return const IngestOutcome(IngestStatus.duplicate, reason: 'redelivered');
    }
    // The account the message is an alert of comes first: told of already, so
    // was the other side, and it is not booked again.
    known.sort((a, b) => a.$1.direction == told ? -1 : 1);
    IngestOutcome? first;
    for (final (p, at) in known) {
      if (p.direction != told &&
          first?.status == IngestStatus.merged &&
          await _sideKnown(at, p)) {
        continue;
      }
      final hash = computeExternalHash(
        input.channel,
        externalId: input.externalId == null
            ? null
            : '${input.externalId}#${p.direction.name}',
        sender: input.sender,
        rawText: '$text#${p.direction.name}',
        fieldsJson: null,
        receivedAt: input.receivedAt,
      );
      final seen = await (db.select(
        db.rawIngests,
      )..where((r) => r.externalHash.equals(hash))).getSingleOrNull();
      if (seen != null) {
        first ??= IngestOutcome(
          IngestStatus.duplicate,
          transactionId: seen.transactionId,
        );
        continue;
      }
      final rawId = newId();
      await db
          .into(db.rawIngests)
          .insert(
            RawIngestsCompanion.insert(
              id: rawId,
              channel: input.channel.wire,
              externalHash: hash,
              payload: jsonEncode(input.toJson()),
              parseStatus: const Value('pending'),
            ),
          );
      final o = await _process(
        rawId,
        input,
        p,
        text,
        extraTags: [if (p.direction != told) assumedSideTag],
      );
      if (o.isNew && !input.historic) _results.add(o);
      first ??= o;
    }
    if (first?.transactionId case final id?) await dropAssumedSide(db, id);
    return first;
  }

  /// The other side of a transfer told again is in Pulse already.
  Future<bool> _sideKnown(AccountRow at, ParsedTransaction p) async {
    final seen = (p.postedAt ?? _clock()).toUtc();
    final rows =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.accountId.equals(at.id) &
                  t.direction.equals(p.direction.name) &
                  t.currency.equals(p.currency) &
                  t.amountMinor.equals(p.amountMinor) &
                  t.deletedAt.isNull() &
                  (t.tags.like('%"$assumedMetTag"%') |
                      t.tags.like('%"$assumedSideTag"%')) &
                  t.postedAt.isBetweenValues(
                    seen.subtract(noticeLag),
                    seen.add(noticeLag),
                  ),
            ))
            .get();
    return rows.isNotEmpty;
  }

  // ---- the "Couldn't read" list -------------------------------------------

  /// Bank and wallet messages nothing could read, newest first, each with a
  /// best guess for the one-tap add.
  Future<List<UnreadMessage>> unreadMessages() async {
    final rows =
        await (db.select(db.rawIngests)
              ..where((r) => r.parseStatus.equals(unreadStatus))
              ..orderBy([(r) => OrderingTerm.desc(r.createdAt)]))
            .get();
    return [
      for (final r in rows)
        () {
          final input = IngestInput.fromStored(
            Map<String, Object?>.from(jsonDecode(r.payload) as Map),
          );
          final text = input.rawText ?? '';
          return UnreadMessage(
            id: r.id,
            text: text,
            sender: input.sender,
            receivedAt: input.receivedAt ?? r.createdAt,
            guess: guessUnread(text),
          );
        }(),
    ];
  }

  /// Books a "Couldn't read" message with the person's amount, direction and
  /// shop (the guess unless they changed it). Marked for the statement
  /// check, since no reader vouched for it.
  Future<IngestOutcome> addUnread(
    String id, {
    required int amountMinor,
    required String currency,
    required Direction direction,
    String? merchant,
    String? last4,
  }) async {
    final r = await (db.select(
      db.rawIngests,
    )..where((r) => r.id.equals(id))).getSingleOrNull();
    if (r == null || r.parseStatus != unreadStatus) {
      return const IngestOutcome(IngestStatus.ignored, reason: 'not_waiting');
    }
    final input = IngestInput.fromStored(
      Map<String, Object?>.from(jsonDecode(r.payload) as Map),
    );
    final text = input.rawText ?? '';
    final p = ParsedTransaction(
      amountMinor: amountMinor,
      currency: currency,
      direction: direction,
      merchantRaw: merchant,
      last4: last4 ?? guessUnread(text)?.last4,
      postedAt: input.receivedAt,
      institution: input.institution,
      confidence: 0.5,
    );
    final o = await _process(
      id,
      input,
      p,
      text,
      extraTags: const [addedFromUnreadTag],
    );
    if (o.isNew && !input.historic) _results.add(o);
    return o;
  }

  /// Sets a "Couldn't read" message aside: it was not a payment.
  Future<void> dismissUnread(String id) =>
      (db.update(
            db.rawIngests,
          )..where((r) => r.id.equals(id) & r.parseStatus.equals(unreadStatus)))
          .write(
            const RawIngestsCompanion(
              parseStatus: Value(unreadDismissedStatus),
            ),
          );

  /// After a statement: a "Couldn't read" message whose amount the statement
  /// shows (a statement row of that amount within five days) is settled by
  /// the statement, so it leaves the list. Returns how many left.
  Future<int> reconcileUnreadWithStatement() async {
    final waiting = await unreadMessages();
    var n = 0;
    for (final u in waiting) {
      final g = u.guess;
      if (g == null || g.currency != 'AED') continue;
      final from = u.receivedAt.subtract(const Duration(days: 5));
      final to = u.receivedAt.add(const Duration(days: 5));
      final hit =
          await (db.select(db.transactions)
                ..where(
                  (t) =>
                      t.deletedAt.isNull() &
                      t.amountMinor.equals(g.amountMinor) &
                      t.postedAt.isBetweenValues(from, to) &
                      t.sources.like('%"statement"%'),
                )
                ..limit(1))
              .getSingleOrNull();
      if (hit == null) continue;
      await _markRaw(
        u.id,
        'covered',
        txId: hit.id,
        error: 'covered_by_statement',
      );
      n++;
    }
    return n;
  }

  /// The same text from the same sender on the same channel within two
  /// minutes is the phone delivering one message twice (SMS observer plus an
  /// inbox scan, a retried queue upload), not a second purchase: two real
  /// identical coffees arrive minutes apart. When the text carries something
  /// a second real purchase would change (a balance or limit, a time stamp, a
  /// reference number), an identical copy within [redeliveryWindowFor] is a
  /// bank resend too. Anything older is left alone. A message id does not
  /// tell two deliveries of such a stamped text apart: the phone gives a
  /// resent text a new id. Plain texts with their own ids stay apart.
  Future<bool> _isRedelivery(IngestInput input, String text) async {
    final at = input.receivedAt;
    if (input.fields != null || text.trim().isEmpty || at == null) {
      return false;
    }
    final norm = text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    if ((input.externalId ?? '').isNotEmpty &&
        redeliveryWindowFor(norm) <= const Duration(minutes: 2)) {
      return false; // two ids and nothing unique to one purchase
    }
    final recent =
        await (db.select(db.rawIngests)
              ..where((r) => r.channel.equals(input.channel.wire))
              ..orderBy([(r) => OrderingTerm.desc(r.createdAt)])
              ..limit(200))
            .get();
    for (final r in recent) {
      try {
        final p = jsonDecode(r.payload) as Map;
        final other = DateTime.tryParse('${p['received_at']}');
        if (other == null) continue;
        final t = '${p['raw_text'] ?? ''}'
            .trim()
            .replaceAll(RegExp(r'\s+'), ' ')
            .toLowerCase();
        if (t == norm &&
            '${p['sender'] ?? ''}' == (input.sender ?? '') &&
            other.difference(at).abs() <= redeliveryWindowFor(norm)) {
          return true;
        }
      } on Object {
        continue;
      }
    }
    return false;
  }

  // ---- pre-authorisation holds -------------------------------------------

  static const _noticesKey = 'holds.notices';

  Future<List<Map<String, Object?>>> _notices() async {
    final raw = await db.setting(_noticesKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          Map<String, Object?>.from(e as Map),
      ];
    } on Object {
      return [];
    }
  }

  Future<void> _saveNotice(HoldNotice n, DateTime at) async {
    final cutoff = _clock().subtract(holdExpiry * 2);
    final kept = [
      for (final e in await _notices())
        if (DateTime.tryParse('${e['at']}')?.isAfter(cutoff) ?? false) e,
      {
        'kind': n.kind.name,
        'merchant': n.merchant,
        'hold': n.holdMinor,
        'final': n.finalMinor,
        'at': at.toUtc().toIso8601String(),
      },
    ];
    await db.putSetting(_noticesKey, jsonEncode(kept));
  }

  /// True when a settlement or release notice already closed a hold of this
  /// size at this merchant, so a late bank alert for the hold is not spend.
  Future<bool> _holdAlreadyClosed(String? merchant, int amountMinor) async {
    final cutoff = _clock().subtract(holdExpiry);
    for (final e in await _notices()) {
      if (e['kind'] == HoldNoticeKind.hold.name || e['hold'] != amountMinor)
        continue;
      if ((DateTime.tryParse('${e['at']}') ?? cutoff).isBefore(cutoff))
        continue;
      if (sameHoldMerchant('${e['merchant']}', merchant)) return true;
    }
    return false;
  }

  bool _hasTag(TxRow t, String tag) =>
      (jsonDecode(t.tags) as List).contains(tag);

  Future<void> _settle(TxRow hold, int finalMinor, {String? channel}) async {
    final tags = [for (final x in jsonDecode(hold.tags) as List) '$x']
      ..remove(holdTag);
    final sources = {
      ...[for (final x in jsonDecode(hold.sources) as List) '$x'],
      ?channel,
    }.toList();
    await (db.update(
      db.transactions,
    )..where((t) => t.id.equals(hold.id))).write(
      TransactionsCompanion(
        amountMinor: Value(finalMinor),
        excludeFromBudget: const Value(false),
        tags: Value(jsonEncode(tags)),
        sources: Value(jsonEncode(sources)),
      ),
    );
  }

  Future<void> _void(TxRow t) =>
      (db.update(db.transactions)..where((x) => x.id.equals(t.id))).write(
        TransactionsCompanion(deletedAt: Value(_clock().toUtc())),
      );

  /// Applies a merchant's hold / settlement / release email. Returns the id of
  /// the transaction it changed, if any. Notices are also remembered so the
  /// bank's own alert, which may arrive before or after, is read correctly.
  Future<String?> applyHoldNotice(HoldNotice n, {DateTime? at}) async {
    final now = at ?? _clock();
    await _saveNotice(n, now);
    final day = const Duration(days: 1);
    final recent =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.direction.equals('debit') &
                  t.postedAt.isBetweenValues(
                    now.subtract(holdExpiry),
                    now.add(day),
                  ),
            ))
            .get();
    final sameShop = [
      for (final t in recent)
        if (sameHoldMerchant(n.merchant, t.merchantNormalized ?? t.merchantRaw))
          t,
    ];
    final holds = [
      for (final t in sameShop)
        if (_hasTag(t, holdTag)) t,
    ];
    // The row for the blocked amount, held or not yet recognised as a hold.
    TxRow? blocked;
    for (final t in sameShop) {
      if (t.amountMinor == n.holdMinor &&
          (blocked == null || t.postedAt.isAfter(blocked.postedAt)))
        blocked = t;
    }
    switch (n.kind) {
      case HoldNoticeKind.hold:
        if (blocked != null && !_hasTag(blocked, holdTag)) {
          final tags = [
            for (final x in jsonDecode(blocked.tags) as List) '$x',
            holdTag,
          ];
          await (db.update(
            db.transactions,
          )..where((t) => t.id.equals(blocked!.id))).write(
            TransactionsCompanion(
              tags: Value(jsonEncode(tags)),
              excludeFromBudget: const Value(true),
            ),
          );
        }
        return blocked?.id;
      case HoldNoticeKind.settlement:
        final fin = n.finalMinor!;
        // The real charge may already be a row of its own (its bank alert came first).
        final real = [
          for (final t in sameShop)
            if (t.amountMinor == fin && !_hasTag(t, holdTag)) t,
        ];
        if (blocked != null && real.isNotEmpty) {
          await _void(
            blocked,
          ); // the hold row is redundant: the charge is already there
          return real.first.id;
        }
        if (blocked != null) {
          await _settle(blocked, fin);
          return blocked.id;
        }
        return real.isEmpty ? null : real.first.id;
      case HoldNoticeKind.release:
        for (final h in holds.where((h) => h.amountMinor == n.holdMinor)) {
          await _void(h);
        }
        return null;
    }
  }

  /// Holds the bank never settled are released by the bank: stop counting them.
  Future<int> voidExpiredHolds() async {
    final cutoff = _clock().subtract(holdExpiry);
    final rows =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.deletedAt.isNull() & t.postedAt.isSmallerThanValue(cutoff),
            ))
            .get();
    var n = 0;
    for (final t in rows) {
      if (_hasTag(t, holdTag)) {
        await _void(t);
        n++;
      }
    }
    return n;
  }

  /// Retries messages that had no matching account (after the user added a
  /// card or account). Returns how many became transactions.
  Future<int> reprocessPending() async {
    final absorbed = await absorbAutoCards();
    final rows =
        await (db.select(db.rawIngests)
              ..where((r) => r.parseStatus.equals('needs_review'))
              ..orderBy([(r) => OrderingTerm.asc(r.createdAt)]))
            .get();
    var made = 0;
    for (final r in rows) {
      try {
        final input = IngestInput.fromStored(
          Map<String, Object?>.from(jsonDecode(r.payload) as Map),
        );
        final parsed = _parse(input);
        if (parsed == null) continue;
        final o = await _process(r.id, input, parsed, input.rawText ?? '');
        if (o.isNew) {
          made++;
          if (!input.historic) _results.add(o);
        }
      } on Object catch (e) {
        debugPrint('Reprocess failed for ${r.id}: $e');
      }
    }
    // Payments already here may be two sides of one move: once after an
    // update, and again when a new account took over some of them (#705).
    try {
      await relinkTransfers(db, force: absorbed > 0);
    } on Object catch (e) {
      debugPrint('Relinking transfers failed: $e');
    }
    return made;
  }

  /// Waiting alerts whose card digits match no account, grouped by digits and
  /// bank, with the digit-less accounts at that bank that could own them.
  Future<List<DigitSuggestion>> digitSuggestions() async {
    final rows = await (db.select(
      db.rawIngests,
    )..where((r) => r.parseStatus.equals('needs_review'))).get();
    final accounts = await (db.select(
      db.accounts,
    )..where((a) => a.deletedAt.isNull())).get();
    final autos = accounts.where(isAutoCard).toList();
    if (rows.isEmpty && autos.isEmpty) return const [];
    final known = {
      for (final a in accounts)
        if (a.last4 != null && !isAutoCard(a)) a.last4!,
    };
    final waiting = <String, int>{};
    final inst = <String, String>{};
    // Payments already shown on a card made up from their digits still ask
    // "Is ••1234 your card?" once a digit-less card at that bank exists.
    for (final a in autos) {
      final bank = a.institution;
      if (bank == null || known.contains(a.last4)) continue;
      final n = await (db.select(
        db.transactions,
      )..where((t) => t.accountId.equals(a.id) & t.deletedAt.isNull())).get();
      if (n.isEmpty) continue;
      final k = '${a.last4}|${_bankKey(bank)}';
      waiting[k] = (waiting[k] ?? 0) + n.length;
      inst[k] = bank;
    }
    for (final r in rows) {
      try {
        final input = IngestInput.fromStored(
          Map<String, Object?>.from(jsonDecode(r.payload) as Map),
        );
        final p = _parse(input);
        final last4 = p?.last4;
        final bank = p?.institution;
        if (p == null || last4 == null || bank == null || known.contains(last4))
          continue;
        final k = '$last4|${institutions.resolveKey(bank) ?? normName(bank)}';
        waiting[k] = (waiting[k] ?? 0) + 1;
        inst[k] = bank;
      } on Object {
        continue;
      }
    }
    final out = <DigitSuggestion>[];
    for (final e in waiting.entries) {
      final last4 = e.key.split('|').first;
      final key = e.key.split('|').last;
      final cands = [
        for (final a in accounts)
          if (a.last4 == null &&
              a.institution != null &&
              (institutions.resolveKey(a.institution!) ??
                      normName(a.institution!)) ==
                  key)
            (id: a.id, label: '${a.institution} ${a.name}'.trim()),
      ];
      if (cands.isEmpty) continue;
      out.add(
        DigitSuggestion(
          last4: last4,
          institution: inst[e.key]!,
          candidates: cands,
          waiting: e.value,
        ),
      );
    }
    out.sort((a, b) => b.waiting.compareTo(a.waiting));
    return out;
  }

  ParsedTransaction? _parse(IngestInput input) {
    final f = input.fields;
    if (f != null) {
      return ParsedTransaction(
        amountMinor: f.amountMinor,
        // Named, else the bank's own currency, else the home currency.
        currency: captureCurrency(
          stated: f.statedCurrency,
          institution: input.institution,
          sender: input.sender,
          home: homeCurrency,
        ),
        direction: f.direction == 'credit' ? Direction.credit : Direction.debit,
        merchantRaw: f.merchant,
        last4: f.last4,
        postedAt: f.postedAt ?? input.receivedAt,
        institution: input.institution,
        confidence: 1,
        dateOnly: f.dateOnly && f.postedAt != null,
      );
    }
    final text = input.rawText ?? '';
    ParsedTransaction? p = registry.parse(
      text,
      institution: input.institution,
      sender: input.sender,
      receivedAt: input.receivedAt,
    );
    if (p == null && (input.title ?? '').isNotEmpty) {
      p = registry.parse(
        '${input.title}. $text',
        institution: input.institution,
        sender: input.sender,
        receivedAt: input.receivedAt,
      );
    }
    return p;
  }

  /// Account type of a card or account made up from an alert's digits. It is
  /// not a credit card and not a bank account until the person adds the real
  /// one: no card dues, rewards, caps, balances or net worth come from it.
  static const unconfirmedType = 'unconfirmed';

  static bool isAutoCard(AccountRow a) => a.type == unconfirmedType;

  /// The one placeholder for payments that name no card at all (a Wallet
  /// automation with Card left empty, a typed test). It has no digits, so it
  /// is never absorbed by digits; a later bank text for the same payment
  /// moves the payment onto the real card instead (see [_process]).
  static bool isUnknownCard(AccountRow a) => isAutoCard(a) && a.last4 == null;

  static const unknownCardName = 'Card not known';

  static final _accountWording = RegExp(
    r'\b(a/c|acct|account|debit card)\b',
    caseSensitive: false,
  );

  /// True when a digit-less account at the alert's bank exists, so the
  /// "Is ••1234 your card?" question can place it.
  bool _couldBeAnswered(List<AccountRow> all, ParsedTransaction p) {
    final bank = p.institution;
    if (p.last4 == null || bank == null) return false;
    final key = _bankKey(bank);
    return all.any(
      (a) =>
          a.last4 == null &&
          a.institution != null &&
          _bankKey(a.institution!) == key,
    );
  }

  static String _bankKey(String name) =>
      institutions.resolveKey(name) ??
      indianBankNamed(name)?.key ??
      normName(name);

  /// An alert that names the last four digits gets a placeholder of its own.
  /// Without digits there is nothing to tell two cards apart by, so every
  /// such payment shares one "Card not known" placeholder: it is shown at
  /// once instead of being parked out of sight.
  Future<AccountRow?> _autoCard(ParsedTransaction p, String text) async {
    final last4 = p.last4;
    if (last4 == null && _isWallet(p.institution)) return _walletAccount(p);
    if (last4 == null) return _unknownCard(create: true);
    final id = newId();
    final account = _accountWording.hasMatch(text);
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: id,
            type: unconfirmedType,
            name: '${account ? 'Account' : 'Card'} ending $last4',
            institution: Value(p.institution),
            last4: Value(last4),
            // An account keeps its bank's currency, not the payment's: a USD
            // purchase on a UAE card is still a dirham card (#699).
            currency: Value(
              bankCurrencyFor(institution: p.institution) ?? 'AED',
            ),
          ),
        );
    return (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();
  }

  static bool _isWallet(String? institution) =>
      institution == 'Wallet' || walletNamed(institution) != null;

  /// An e-money wallet's own account ("e& money wallet"), made the first time
  /// the wallet texts: it has no card number, so it is known by its name.
  Future<AccountRow> _walletAccount(ParsedTransaction p) async {
    final name = walletNamed(p.institution)?.name ?? 'Wallet';
    final same =
        (await (db.select(
                  db.accounts,
                )..where((a) => a.deletedAt.isNull() & a.type.equals('wallet')))
                .get())
            .where((a) => normName(a.institution ?? a.name) == normName(name));
    if (same.isNotEmpty) return same.first;
    // A wallet's text that names no wallet (forwarded with no sender) is the
    // person's one wallet, when they have one.
    if (name == 'Wallet') {
      final mine = await (db.select(
        db.accounts,
      )..where((a) => a.deletedAt.isNull() & a.type.equals('wallet'))).get();
      if (mine.length == 1) return mine.single;
    }
    final id = newId();
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: id,
            type: 'wallet',
            name: name == 'Wallet' ? 'Wallet' : '$name wallet',
            institution: Value(name),
          ),
        );
    return (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();
  }

  /// Where a statement's payments go when Pulse cannot tell which of the
  /// person's cards or accounts it is for: the placeholder with the
  /// statement's digits (made if needed), else the shared "Card not known".
  /// The payments show at once; adding the card, or setting it on any one
  /// payment, moves them onto it ([absorbAutoCards]).
  Future<AccountRow> statementPlaceholder({
    String? institution,
    String? last4,
    bool isAccount = false,
    String currency = 'AED',
  }) async {
    if (last4 != null) {
      final autos = (await (db.select(
        db.accounts,
      )..where((a) => a.deletedAt.isNull())).get()).where(isAutoCard);
      final same = autos.where((a) {
        if (a.last4 != last4) return false;
        final x = a.institution;
        return x == null ||
            institution == null ||
            _bankKey(x) == _bankKey(institution);
      }).toList();
      if (same.isNotEmpty) return same.first;
      final id = newId();
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: id,
              type: unconfirmedType,
              name: '${isAccount ? 'Account' : 'Card'} ending $last4',
              institution: Value(institution),
              last4: Value(last4),
              currency: Value(
                bankCurrencyFor(institution: institution) ?? currency,
              ),
            ),
          );
      return (db.select(
        db.accounts,
      )..where((a) => a.id.equals(id))).getSingle();
    }
    return (await _unknownCard(create: true))!;
  }

  Future<AccountRow?> _unknownCard({bool create = false}) async {
    final rows =
        await (db.select(db.accounts)..where(
              (a) =>
                  a.deletedAt.isNull() &
                  a.type.equals(unconfirmedType) &
                  a.last4.isNull(),
            ))
            .get();
    if (rows.isNotEmpty || !create) return rows.firstOrNull;
    final id = newId();
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: id,
            type: unconfirmedType,
            name: unknownCardName,
          ),
        );
    return (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();
  }

  /// Moves payments from a placeholder onto the real account with the same
  /// digits (and the same bank, when both name one) once the person adds it,
  /// and removes the placeholder. Returns how many were merged.
  Future<int> absorbAutoCards() async {
    final all = await (db.select(
      db.accounts,
    )..where((a) => a.deletedAt.isNull())).get();
    var merged = 0;
    for (final auto in all.where(isAutoCard)) {
      if (auto.last4 == null) continue;
      final real = all.where((a) {
        if (isAutoCard(a) || a.last4 != auto.last4) return false;
        final x = auto.institution, y = a.institution;
        return x == null || y == null || _bankKey(x) == _bankKey(y);
      }).toList();
      // Two real accounts with these digits (and no bank to tell them
      // apart): keep the placeholder, whose payments stay visible.
      if (real.length != 1) continue;
      await db.transaction(() async {
        await (db.update(db.transactions)
              ..where((t) => t.accountId.equals(auto.id)))
            .write(TransactionsCompanion(accountId: Value(real.single.id)));
        await (db.update(db.accounts)..where((a) => a.id.equals(auto.id)))
            .write(AccountsCompanion(deletedAt: Value(_clock().toUtc())));
      });
      merged++;
    }
    return merged;
  }

  AccountRow? _resolveAccount(List<AccountRow> all, ParsedTransaction p) {
    // A real account always wins over a placeholder with the same digits.
    final real = all.where((a) => !isAutoCard(a)).toList();
    return _resolveIn(real, p) ?? _resolveIn(all.where(isAutoCard).toList(), p);
  }

  AccountRow? _resolveIn(List<AccountRow> all, ParsedTransaction p) {
    final key = p.institution == null
        ? null
        : (institutions.resolveKey(p.institution!) ??
              indianBankNamed(p.institution)?.key ??
              p.institution);
    bool sameInstitution(AccountRow a) {
      if (key == null) return true;
      final name = a.institution;
      if (name == null) return false;
      return _bankKey(name) == key || normName(name) == normName(key);
    }

    if (p.last4 != null) {
      var cands = [
        for (final a in all)
          if (a.last4 == p.last4 ||
              // A bank that masks all but three digits ("0712XXXXX345").
              (p.last4!.length == 3 && (a.last4 ?? '').endsWith(p.last4!)))
            a,
      ];
      if (cands.length > 1) {
        final narrowed = cands.where(sameInstitution).toList();
        if (narrowed.isNotEmpty) cands = narrowed;
      }
      return cands.length == 1 ? cands.first : null;
    }
    if (key != null) {
      final cands = all.where(sameInstitution).toList();
      return cands.length == 1 ? cands.first : null;
    }
    return null;
  }

  /// A payment the person typed in themselves (not a sheet import, not the
  /// salary placeholder) on the same Dubai day for the same amount: when a
  /// backfilled email finds exactly one, it is that payment. Any account, as
  /// a typed payment is often filed under Cash.
  /// A card bill the person marked paid by hand, that this bank text or
  /// email is the record of: a payment into the same card of the same amount
  /// within [handPaidWindow], so far logged only by hand. Exactly one such
  /// line, or none: two taps of the same amount are left for the person.
  Future<StoredTxn?> _markedPaidByHand(
    AccountRow account,
    int amountMinor,
    String currency,
    Direction direction,
    DateTime postedAt,
  ) async {
    if (direction != Direction.credit || account.type != 'credit_card') {
      return null;
    }
    final rows =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.accountId.equals(account.id) &
                  t.source.equals(TxnSource.manual.wire) &
                  t.amountMinor.equals(amountMinor) &
                  t.currency.equals(currency) &
                  t.direction.equals('credit') &
                  t.postedAt.isBetweenValues(
                    postedAt.subtract(handPaidWindow),
                    postedAt.add(handPaidWindow),
                  ),
            ))
            .get();
    List<String> srcs(TxRow t) => [
      for (final s in jsonDecode(t.sources) as List) '$s',
    ];
    final hits = [
      for (final t in rows)
        if ((jsonDecode(t.tags) as List).contains(cardBillTag) &&
            srcs(t).every((s) => s == 'manual'))
          t,
    ];
    if (hits.length != 1) return null;
    final t = hits.single;
    return StoredTxn(
      id: t.id,
      accountId: t.accountId,
      amountMinor: t.amountMinor,
      currency: t.currency,
      direction: direction,
      postedAt: t.postedAt,
      source: TxnSource.manual,
      sources: srcs(t),
      merchantRaw: t.merchantRaw,
      merchantNormalized: t.merchantNormalized,
    );
  }

  Future<StoredTxn?> _typedInSameDay(
    TxnSource channel,
    int amountMinor,
    String currency,
    Direction direction,
    DateTime postedAt, {
    String? merchant,
    String? accountId,
  }) async {
    final day = toDubaiDate(postedAt);
    final strict = accountId != null;
    final cashIds = strict
        ? {
            for (final a
                in await (db.select(db.accounts)..where(
                      (a) => a.type.equals('cash') & a.deletedAt.isNull(),
                    ))
                    .get())
              a.id,
          }
        : const <String>{};
    final rows =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.source.equals(TxnSource.manual.wire) &
                  t.amountMinor.equals(amountMinor) &
                  t.currency.equals(currency) &
                  t.direction.equals(direction.name) &
                  t.postedAt.isBetweenValues(
                    postedAt.subtract(const Duration(days: 2)),
                    postedAt.add(const Duration(days: 2)),
                  ),
            ))
            .get();
    List<String> srcs(TxRow t) => [
      for (final s in jsonDecode(t.sources) as List) '$s',
    ];
    final hits = [
      for (final t in rows)
        if (toDubaiDate(t.postedAt) == day &&
            srcs(t).every((s) => s == 'manual') &&
            (!strict ||
                ((t.accountId == accountId || cashIds.contains(t.accountId)) &&
                    (merchantScore(
                              t.merchantNormalized ?? t.merchantRaw,
                              merchant,
                            ) ??
                            0) >=
                        minMerchantScore)))
          t,
    ];
    if (hits.length != 1) return null;
    final t = hits.single;
    return StoredTxn(
      id: t.id,
      accountId: t.accountId,
      amountMinor: t.amountMinor,
      currency: t.currency,
      direction: direction,
      postedAt: t.postedAt,
      source: TxnSource.manual,
      sources: srcs(t),
      merchantRaw: t.merchantRaw,
      merchantNormalized: t.merchantNormalized,
    );
  }

  /// Rows brought in from a sheet or CSV (`sources` = ["import"]): the person's
  /// own record for those days. A backfilled payment dated between the first
  /// and last imported day confirms a matching imported row (same amount and
  /// direction within 2 days) or is left out. Null when the day is not
  /// covered.
  Future<IngestOutcome?> _coveredByImport(
    String rawId,
    TxnSource channel,
    ParsedTransaction p,
    DateTime postedAt,
  ) async {
    final imported =
        await (db.select(db.transactions)..where(
              (t) => t.sources.equals('["import"]') & t.deletedAt.isNull(),
            ))
            .get();
    if (imported.isEmpty) return null;
    final day = toDubaiDate(postedAt);
    var first = toDubaiDate(imported.first.postedAt), last = first;
    for (final t in imported) {
      final d = toDubaiDate(t.postedAt);
      if (d.daysSince(first) < 0) first = d;
      if (d.daysSince(last) > 0) last = d;
    }
    // A sheet with monthly totals files each month on the 15th: it covers
    // the whole of its first and last month.
    first = CalDate(first.year, first.month, 1);
    last = CalDate(last.year, last.month + 1, 1).addDays(-1);
    if (day.daysSince(first) < 0 || day.daysSince(last) > 0) return null;
    final match = imported.where(
      (t) =>
          t.amountMinor == p.amountMinor &&
          t.direction == p.direction.name &&
          toDubaiDate(t.postedAt).daysSince(day).abs() <= 2 &&
          !(jsonDecode(t.sources) as List).contains(channel.wire),
    );
    if (match.isNotEmpty) {
      // Keep the imported row as it is (the person's own name and category);
      // only note that the bank confirmed it. `sources` stays a list that
      // starts with "import" so later imports still recognise the row.
      final t = match.first;
      await (db.update(db.transactions)..where((x) => x.id.equals(t.id))).write(
        TransactionsCompanion(
          notes: Value(
            t.notes == null || t.notes!.isEmpty
                ? 'Also in your bank emails.'
                : t.notes,
          ),
        ),
      );
      await _markRaw(rawId, 'parsed', txId: t.id);
      return IngestOutcome(
        IngestStatus.merged,
        transactionId: t.id,
        reason: 'confirms_import',
      );
    }
    await _markRaw(rawId, 'covered', error: 'covered_by_import');
    return const IngestOutcome(
      IngestStatus.ignored,
      reason: 'covered_by_import',
    );
  }

  /// A statement already read for this account is the full record of its
  /// period. A backfilled payment inside it that matched no statement line is
  /// left out, except in the last 3 days, which may post on the next one.
  Future<IngestOutcome?> _coveredByStatement(
    String rawId,
    String accountId,
    DateTime postedAt,
  ) async {
    final rows =
        await (db.select(db.statements)..where(
              (s) =>
                  s.accountId.equals(accountId) &
                  s.deletedAt.isNull() &
                  s.parseStatus.equals('parsed'),
            ))
            .get();
    final day = toDubaiDate(postedAt);
    for (final s in rows) {
      final start = s.periodStart == null ? null : parseDate(s.periodStart!);
      final end = s.periodEnd == null ? null : parseDate(s.periodEnd!);
      if (start == null || end == null) continue;
      if (day.daysSince(start) >= 0 && day.daysSince(end.addDays(-3)) <= 0) {
        await _markRaw(rawId, 'covered', error: 'covered_by_statement');
        return const IngestOutcome(
          IngestStatus.ignored,
          reason: 'covered_by_statement',
        );
      }
    }
    return null;
  }

  Future<void> _markRaw(
    String rawId,
    String status, {
    String? txId,
    String? error,
  }) => (db.update(db.rawIngests)..where((r) => r.id.equals(rawId))).write(
    RawIngestsCompanion(
      parseStatus: Value(status),
      transactionId: Value(txId),
      error: Value(error),
    ),
  );

  Future<IngestOutcome> _process(
    String rawId,
    IngestInput input,
    ParsedTransaction p,
    String text, {
    List<String> extraTags = const [],
  }) async {
    final notice = p.direction == Direction.debit ? MoveNotice.of(text) : null;
    if (notice != null) {
      final told = await _toldAlready(rawId, input, p, text, notice);
      if (told != null) return told;
    }
    if (p.direction == Direction.credit || p.last4 != null) {
      final met = await _assumedSide(
        rawId,
        input,
        p,
        assumed: extraTags.contains(assumedSideTag),
      );
      if (met != null) return met;
    }
    final accounts = await (db.select(
      db.accounts,
    )..where((a) => a.deletedAt.isNull())).get();
    var found = _resolveAccount(accounts, p);
    // "Your credit card payment has been initiated" names the card being paid
    // and no paying account: never put it on some other card of that bank.
    if (notice == MoveNotice.request && p.last4 == null) {
      if (found?.type != 'bank') {
        final banks = [
          for (final a in accounts)
            if (a.type == 'bank' &&
                a.institution != null &&
                p.institution != null &&
                _bankKey(a.institution!) == _bankKey(p.institution!))
              a,
        ];
        found = banks.length == 1 ? banks.single : await _autoCard(p, text);
      }
    }
    // A debit card spend can name the card and the account behind it. It is
    // read as the card's; someone who only has the account here has the same
    // money under the account's digits (#699).
    if (found == null) {
      final account = accountBehindDebitCard(text);
      if (account != null && account != p.last4) {
        found = _resolveAccount(accounts, p.copyWith(last4: account));
      }
    }
    if (found == null && !_couldBeAnswered(accounts, p)) {
      // Nobody could answer "which card is this?" (no card at that bank is
      // waiting for its digits), so parking it would hide a real payment
      // from the person for good. Put it on a card named by its digits; it
      // moves onto the real card when that card is added ([absorbAutoCards]).
      found = await _autoCard(p, text);
    }
    if (found == null) {
      await _markRaw(rawId, 'needs_review', error: 'no_matching_account');
      return const IngestOutcome(
        IngestStatus.needsReview,
        reason: 'no_matching_account',
      );
    }
    final account = found;
    final postedAt = (p.postedAt ?? input.receivedAt ?? _clock()).toUtc();
    final direction = p.direction;
    final channel = input.channel;

    // A real card that now has the digits (a statement filled them in) takes
    // over the "Card ending 1234" placeholder an earlier text made, so that
    // text's payment is found below. Otherwise a Gmail email for a payment a
    // tap and a text already logged was added again (release QA,
    // 2026-12-09).
    if (!isAutoCard(account) && !isUnknownCard(account)) {
      await absorbAutoCards();
    }

    // Is it a purchase we already know?
    final window = postedAt.subtract(const Duration(days: 4));
    final windowEnd = postedAt.add(const Duration(days: 4));
    // A payment that named no card may be this one: a Wallet tap with Card
    // left empty, then the bank text for it. Look across that boundary both
    // ways so the pair stays one payment, on the real card.
    final unknown = isUnknownCard(account) ? account : await _unknownCard();
    final scope = isUnknownCard(account)
        ? null
        : [account.id, if (unknown != null) unknown.id];
    final nearby =
        await (db.select(db.transactions)..where(
              (t) =>
                  (scope == null
                      ? const Constant(true)
                      : t.accountId.isIn(scope)) &
                  // A card bill's debit folded into the card's receipt is
                  // still that payment when another copy of it arrives.
                  (t.deletedAt.isNull() |
                      t.tags.like('%"$mergedIntoTagPrefix%')) &
                  t.postedAt.isBetweenValues(window, windowEnd),
            ))
            .get();
    final told = <String, Set<String>>{};
    for (final r in await (db.select(
      db.rawIngests,
    )..where((x) => x.transactionId.isNotNull())).get()) {
      (told[r.transactionId!] ??= {}).add(r.channel);
    }
    final claimed = told.keys.toSet();
    final stored = [
      for (final t in nearby)
        StoredTxn(
          id: t.id,
          // Rows across the card-not-known boundary count as this account.
          accountId: account.id,
          amountMinor: t.amountMinor,
          currency: t.currency,
          direction: Direction.tryParse(t.direction) ?? Direction.debit,
          postedAt: t.postedAt,
          source: TxnSource.tryParse(t.source) ?? TxnSource.manual,
          // A card's receipt with the bank's debit folded into it carries the
          // debit's channels too; only its own say who told of the receipt.
          sources: [
            if (t.direction == 'credit' &&
                t.tags.contains('"$mergedTagPrefix') &&
                told.containsKey(t.id))
              ...told[t.id]!
            else
              for (final s in (jsonDecode(t.sources) as List)) '$s',
          ],
          merchantRaw: t.merchantRaw,
          merchantNormalized: t.merchantNormalized,
          claimedByMessage: claimed.contains(t.id),
        ),
    ];
    // Pre-authorisation holds: a smaller charge settles an open hold; a round
    // amount at a pre-authorising merchant is itself a hold, not spend.
    var asHold = false;
    if (direction == Direction.debit) {
      final open = [
        for (final t in nearby)
          if (t.deletedAt == null &&
              _hasTag(t, holdTag) &&
              t.direction == 'debit' &&
              sameHoldMerchant(
                p.merchantRaw,
                t.merchantNormalized ?? t.merchantRaw,
              ) &&
              t.amountMinor > p.amountMinor &&
              postedAt.difference(t.postedAt).abs() <= settleWindow)
            t,
      ];
      if (open.isNotEmpty) {
        open.sort((a, b) => b.postedAt.compareTo(a.postedAt));
        await _settle(open.first, p.amountMinor, channel: channel.wire);
        await _markRaw(rawId, 'parsed', txId: open.first.id);
        return IngestOutcome(
          IngestStatus.merged,
          transactionId: open.first.id,
          reason: 'hold_settled',
        );
      }
      // A shop's receipt states the final charge, never a hold.
      if (channel != TxnSource.emailReceipt &&
          looksLikeHold(p.merchantRaw, p.amountMinor, direction)) {
        if (await _holdAlreadyClosed(p.merchantRaw, p.amountMinor)) {
          await _markRaw(rawId, 'parsed');
          return const IngestOutcome(
            IngestStatus.ignored,
            reason: 'hold_already_released',
          );
        }
        asHold = true;
      }
    }
    final dupe =
        findStatementTransaction(
          stored,
          accountId: account.id,
          amountMinor: p.amountMinor,
          currency: p.currency,
          direction: direction,
          merchant: p.merchantRaw,
          postedAt: postedAt,
        ) ??
        findCaptureDuplicate(
          stored,
          accountId: account.id,
          channel: channel,
          amountMinor: p.amountMinor,
          currency: p.currency,
          direction: direction,
          merchant: p.merchantRaw,
          postedAt: postedAt,
          dateOnly: p.dateOnly,
          // An email can be read hours after the text for the same payment
          // (a backfill, a late alert): the same card, amount and merchant
          // within a day, not yet seen by email, is that payment.
          window: channel == TxnSource.email
              ? emailCaptureWindow
              : captureWindow,
        ) ??
        await _sameMoveTold(
          stored,
          told,
          account,
          p,
          text,
          channel,
          (input.receivedAt ?? postedAt).toUtc(),
        ) ??
        await _typedInSameDay(
          channel,
          p.amountMinor,
          p.currency,
          direction,
          postedAt,
          // Live texts and taps also fold into a payment typed in, said or
          // added in chat that day, but only for the same shop and a cash or
          // same-card row (Muse #276). A backfill keeps the looser rule.
          merchant: input.historic ? null : p.merchantRaw,
          accountId: input.historic ? null : account.id,
        ) ??
        await _markedPaidByHand(
          account,
          p.amountMinor,
          p.currency,
          direction,
          postedAt,
        );
    // A payment booked from a shop's receipt alone, before any card charge
    // was seen (an online Apple Pay payment, a card that sent no alert): this
    // text, tap or bank email is that charge, so the two are one payment.
    if (channel != TxnSource.emailReceipt) {
      final asDupe = dupe == null
          ? null
          : nearby.where((t) => t.id == dupe.id).firstOrNull;
      final receiptRow =
          asDupe != null &&
              asDupe.deletedAt == null &&
              asDupe.sources == receiptOnlySourcesJson
          ? asDupe
          : dupe == null
          ? _receiptOnlyRow(nearby, p, postedAt, direction)
          : null;
      if (receiptRow != null) {
        return _confirmReceiptRow(
          rawId,
          receiptRow,
          account,
          channel,
          p,
          postedAt,
          text,
        );
      }
    }
    if (dupe != null) {
      final sources = {
        ...(dupe.sources.isEmpty ? [dupe.source.wire] : dupe.sources),
        channel.wire,
      }.toList();
      final row = await (db.select(
        db.transactions,
      )..where((t) => t.id.equals(dupe.id))).getSingleOrNull();
      final into = row == null ? null : mergedInto(row);
      if (into != null) {
        // Another copy of a card bill's debit: it is the card's payment line.
        final keep = await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(into))).getSingleOrNull();
        if (keep != null) {
          final ks = [for (final s in jsonDecode(keep.sources) as List) '$s'];
          await (db.update(
            db.transactions,
          )..where((t) => t.id.isIn([into, dupe.id]))).write(
            TransactionsCompanion(
              sources: Value(
                jsonEncode(
                  {
                    ...(ks.isEmpty ? [keep.source] : ks),
                    channel.wire,
                  }.toList(),
                ),
              ),
            ),
          );
          await _markRaw(rawId, 'parsed', txId: into);
          return IngestOutcome(IngestStatus.merged, transactionId: into);
        }
      }
      final up = mergeUpgrade(
        existingMerchant: dupe.merchantNormalized ?? dupe.merchantRaw,
        incomingMerchant: p.merchantRaw,
        existingReviewed: row?.reviewed ?? true,
      );
      String? upCat;
      if (up.categorySlug != null) {
        upCat =
            (await (db.select(db.categories)
                      ..where((c) => c.slug.equals(up.categorySlug!)))
                    .getSingleOrNull())
                ?.id;
      }
      var tags = row == null
          ? <Object?>[]
          : (jsonDecode(row.tags) as List).cast<Object?>();
      if (upCat != null)
        tags = [
          for (final t in tags)
            if (t != guessTag) t,
        ];
      // Payment first seen with no card, now named by the bank: it belongs
      // on the real card.
      final moveTo =
          row != null &&
              unknown != null &&
              row.accountId == unknown.id &&
              account.id != unknown.id
          ? account.id
          : null;
      await (db.update(
        db.transactions,
      )..where((t) => t.id.equals(dupe.id))).write(
        TransactionsCompanion(
          accountId: moveTo == null ? const Value.absent() : Value(moveTo),
          sources: Value(jsonEncode(sources)),
          merchantNormalized: up.merchantName == null
              ? const Value.absent()
              : Value(up.merchantName),
          categoryId: upCat == null ? const Value.absent() : Value(upCat),
          tags: upCat == null ? const Value.absent() : Value(jsonEncode(tags)),
        ),
      );
      await _markRaw(rawId, 'parsed', txId: dupe.id);
      // The second message can name the other account where the first did not.
      final told = await (db.select(
        db.transactions,
      )..where((t) => t.id.equals(dupe.id))).getSingleOrNull();
      if (told != null && !told.reviewed) {
        await detectOwnTransfer(db, dupe.id, text: text);
      }
      return IngestOutcome(IngestStatus.merged, transactionId: dupe.id);
    }

    // History must not add a second copy of a stretch the person already
    // brought in: their sheet, or a statement for this card.
    if (input.historic) {
      final covered =
          await _coveredByImport(rawId, channel, p, postedAt) ??
          await _coveredByStatement(rawId, account.id, postedAt);
      if (covered != null) return covered;
    }

    // Categorise: the user's rules first, then what they confirmed before,
    // then the merchant dictionary, then the global merchant map.
    final enrichment = await _resolver().then(
      (r) => r.enrich(
        p.merchantRaw,
        direction,
        accountId: account.id,
        amountMinor: p.amountMinor,
        source: channel,
        notes: null,
      ),
    );
    var categoryId = enrichment.categoryId;
    // A shop's receipt names the shop ("Anthropic"); the maps may know it by
    // its card text ("claude.ai").
    if (categoryId == null && channel == TxnSource.emailReceipt) {
      final resolver = await _resolver();
      for (final alias in descriptorAliasesFor(p.merchantRaw ?? '')) {
        final e = resolver.enrich(
          alias,
          direction,
          accountId: account.id,
          amountMinor: p.amountMinor,
          source: channel,
          notes: null,
        );
        if (e.categoryId != null) {
          categoryId = e.categoryId;
          break;
        }
      }
    }
    final cameBack = direction == Direction.credit && saysCameBack(text);
    final tagList = [
      ...enrichment.tags,
      ...extraTags,
      ?notice?.tag,
      if (asHold) holdTag,
      if (direction == Direction.credit && looksLikeRefund(text)) refundTag,
      if (cameBack) returnedTag,
    ];
    // A payment in another currency: when the alert also says what the bank
    // billed in AED, keep that (exact); otherwise the app converts at the
    // day's rate and marks it approximate until a statement settles it.
    if (p.currency != 'AED') {
      final billed = p.billedAedMinor ?? billedAedMinor(text, p.amountMinor);
      if (billed != null) tagList.add('aed_billed:$billed');
    }
    // A super-app (Noon, Careem...) names no sub-service in a bank text: use
    // an explicit hint, then this person's habit for that size of payment,
    // and otherwise mark the category a guess so the row offers one-tap chips.
    final sa = superAppFor(p.merchantRaw);
    if (sa != null &&
        direction == Direction.debit &&
        enrichment.ruleId == null) {
      final cats = await db.select(db.categories).get();
      String? idFor(String slug) =>
          cats.where((c) => c.slug == slug).firstOrNull?.id;
      final hint = hintFrom(p.merchantRaw);
      final habit = memory?.habits.predict(
        sa.key,
        p.amountMinor,
        dubaiHour(postedAt),
      );
      if (hint != null && idFor(hint.category) != null) {
        categoryId = idFor(hint.category);
      } else if (habit != null && idFor(habit.category) != null) {
        categoryId = idFor(habit.category);
        tagList.add(learnedTag);
        unawaited(memory?.bump(autoApplied: 1) ?? Future<void>.value());
      } else {
        tagList.add(guessTag);
        unawaited(memory?.bump(chipsShown: 1) ?? Future<void>.value());
      }
    }
    final salary = detectSalary(p.merchantRaw, direction, p.amountMinor, text);
    if (salary != null && categoryId == null) categoryId = 'salary';
    if (direction == Direction.credit && salary == null) {
      final cats = {
        for (final c in await db.select(db.categories).get()) c.id: c,
      };
      // A shop giving money back ("from NOON", "at NOON DUBAI") is a refund
      // of that spending, whatever words the bank used (#221).
      if (!tagList.contains(refundTag) && cats[categoryId]?.kind == 'expense') {
        tagList.add(refundTag);
      }
      // Money in that nothing placed is "Other Income", never pay: an
      // uncategorised credit used to show as Salary (#221).
      if (categoryId == null && cats.containsKey('other_income')) {
        categoryId = 'other_income';
      }
    }

    final txId = newId();
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            id: txId,
            accountId: account.id,
            amountMinor: p.amountMinor,
            currency: Value(p.currency),
            direction: direction.name,
            categoryId: Value(categoryId),
            merchantRaw: Value(p.merchantRaw),
            merchantNormalized: Value(enrichment.merchantNormalized),
            postedAt: postedAt,
            source: channel.wire,
            externalHash: const Value.absent(),
            excludeFromBudget: Value(enrichment.excludeFromBudget || asHold),
            tags: Value(jsonEncode(tagList)),
            sources: Value(jsonEncode([channel.wire])),
            appliedRuleId: Value(enrichment.ruleId),
          ),
        );
    if (salary != null) {
      await db
          .into(db.salaryRecords)
          .insertOnConflictUpdate(
            SalaryRecordsCompanion.insert(
              id: newId(),
              accountId: Value(account.id),
              employer: Value(salary.employer),
              amountMinor: p.amountMinor,
              currency: Value(p.currency),
              receivedOn: toDubaiDate(postedAt).toIso(),
              transactionId: Value(txId),
              matchedBy: Value(salary.matchedBy),
            ),
          );
    }
    await _markRaw(rawId, 'parsed', txId: txId);

    // Money between the user's own accounts, or paying one of their cards, is
    // not spending: keep it out of budgets and ask once. A card paid through a
    // wallet (Tabby repaid from SIB) still earns on the paying card.
    // Money sent home to one's own account is both.
    if (!asHold && notice == MoveNotice.request && sendsAbroad(text)) {
      await _tagRemittance(txId, text);
    }
    final transfer = asHold || cameBack
        ? null
        : await detectOwnTransfer(db, txId, text: text);
    if (!asHold) await settleReturned(db, txId);
    // Money sent abroad is tagged for the remittance tracker.
    if (!asHold && transfer == null) await _tagRemittance(txId, text);
    final paysCardBill =
        transfer?.kind == OwnTransferKind.cardBill &&
        direction == Direction.debit &&
        account.type == 'credit_card';

    RewardOutcome? reward;
    if (!asHold &&
        (transfer == null || paysCardBill) &&
        direction == Direction.debit &&
        p.currency == 'AED' &&
        account.type == 'credit_card') {
      try {
        reward = await _reward(
          account,
          txId,
          categoryId,
          enrichment.merchantNormalized ?? p.merchantRaw,
          p.amountMinor,
          postedAt,
        );
      } on Object catch (e) {
        debugPrint('Reward calculation failed: $e');
      }
    }
    return IngestOutcome(
      IngestStatus.stored,
      transactionId: txId,
      reward: reward,
      reason: transfer == null ? null : 'own_transfer',
    );
  }

  Future<void> _tagRemittance(String txId, String text) async {
    try {
      await detectRemittance(db, txId, text: text, now: _clock());
    } on Object catch (e) {
      debugPrint('Remittance detection failed: $e');
    }
  }

  /// A bank account's move told by text and by email at the same moment. The
  /// two word the other side in their own way ("IMPS/6347.../ASIF LAKHANI",
  /// "from ASIF LAKHANI"), so the names need not agree: the account, the
  /// amount, the way it went and the minute do, or the bank's own reference.
  Future<StoredTxn?> _sameMoveTold(
    List<StoredTxn> stored,
    Map<String, Set<String>> told,
    AccountRow account,
    ParsedTransaction p,
    String text,
    TxnSource channel,
    DateTime seen,
  ) async {
    const by = {TxnSource.sms, TxnSource.email, TxnSource.notification};
    if (!by.contains(channel) || account.type != 'bank') return null;
    if (_atAShop.hasMatch(text)) return null;
    final open = [
      for (final t in stored)
        if (t.amountMinor == p.amountMinor &&
            t.currency == p.currency &&
            t.direction == p.direction &&
            by.contains(t.source) &&
            told.containsKey(t.id))
          t,
    ];
    if (open.isEmpty) return null;
    final texts = <String, List<Map<dynamic, dynamic>>>{};
    for (final r
        in await (db.select(
              db.rawIngests,
            )..where((r) => r.transactionId.isIn([for (final t in open) t.id])))
            .get()) {
      (texts[r.transactionId!] ??= []).add(jsonDecode(r.payload) as Map);
    }
    final mine = moveReferences(text);
    StoredTxn? best;
    Duration? near;
    for (final t in open) {
      for (final m in texts[t.id] ?? const <Map<dynamic, dynamic>>[]) {
        final other = '${m['raw_text'] ?? ''}';
        if (_atAShop.hasMatch(other)) continue;
        final refs = moveReferences(other);
        final same = refs.intersection(mine).isNotEmpty;
        // Told twice by one channel only where the bank's reference says so.
        final again = t.sources.contains(channel.wire);
        if (!same && (again || (refs.isNotEmpty && mine.isNotEmpty))) continue;
        final at = DateTime.tryParse('${m['received_at'] ?? ''}');
        final gap = (at ?? t.postedAt).toUtc().difference(seen).abs();
        if (gap > (same && !again ? noticeLag : const Duration(minutes: 20))) {
          continue;
        }
        if (near == null || gap < near) {
          best = t;
          near = gap;
        }
      }
    }
    return best;
  }

  /// One message about both accounts booked the money's arrival before the
  /// receiving account's own alert (or the alert came first): one credit. Each
  /// alert meets one such credit, so two equal transfers stay two.
  Future<IngestOutcome?> _assumedSide(
    String rawId,
    IngestInput input,
    ParsedTransaction p, {
    required bool assumed,
  }) async {
    if (p.last4 == null) return null;
    final accounts = await (db.select(
      db.accounts,
    )..where((a) => a.deletedAt.isNull())).get();
    final mine = _resolveAccount(accounts, p);
    if (mine == null) return null;
    final seen = (input.receivedAt ?? p.postedAt ?? _clock()).toUtc();
    final slack = p.amountMinor ~/ 50;
    final rows =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.accountId.equals(mine.id) &
                  t.direction.equals(p.direction.name) &
                  t.currency.equals(p.currency) &
                  (p.currency == 'AED'
                      ? t.amountMinor.equals(p.amountMinor)
                      : t.amountMinor.isBetweenValues(
                          p.amountMinor - slack,
                          p.amountMinor + slack,
                        )) &
                  t.deletedAt.isNull() &
                  t.source.isNotIn(const ['statement', 'manual']) &
                  t.tags.like('%"$assumedMetTag"%').not() &
                  (assumed
                      ? t.tags.like('%"$assumedSideTag"%').not()
                      : t.tags.like('%"$assumedSideTag"%')) &
                  t.postedAt.isBetweenValues(
                    seen.subtract(assumed ? noticeLag : _onItsWay),
                    seen.add(assumed ? _onItsWay : noticeLag),
                  ),
            ))
            .get();
    if (rows.isEmpty) return null;
    int off(TxRow r) => (r.amountMinor - p.amountMinor).abs();
    Duration gap(TxRow r) => r.postedAt.difference(seen).abs();
    rows.sort(
      (a, b) => off(a) != off(b)
          ? off(a).compareTo(off(b))
          : gap(a).compareTo(gap(b)),
    );
    final row = rows.first;
    // Who told of the arrival itself: a copy of that alert by another channel
    // is then found like any other.
    final alone = assumed ? row.sources : jsonEncode([input.channel.wire]);
    await (db.update(db.transactions)..where((t) => t.id.equals(row.id))).write(
      TransactionsCompanion(
        // What came is what the account says; the rate was a promise.
        amountMinor: assumed ? const Value.absent() : Value(p.amountMinor),
        sources: Value(alone),
        tags: Value(
          jsonEncode([
            for (final t in jsonDecode(row.tags) as List)
              if (t != assumedSideTag) t,
            assumedMetTag,
          ]),
        ),
      ),
    );
    await _markRaw(rawId, 'parsed', txId: row.id);
    return IngestOutcome(
      IngestStatus.merged,
      transactionId: row.id,
      reason: 'told_twice',
    );
  }

  /// The same transfer told a second time by the bank: what was asked for and
  /// the account's debit for it are two messages about one movement, also when
  /// both come by email. Each kind claims a payment once, so two equal
  /// transfers stay two. Null when this is news.
  Future<IngestOutcome?> _toldAlready(
    String rawId,
    IngestInput input,
    ParsedTransaction p,
    String text,
    MoveNotice notice,
  ) async {
    final at = (p.postedAt ?? input.receivedAt ?? _clock()).toUtc();
    final seen = (input.receivedAt ?? at).toUtc();
    final isRequest = notice == MoveNotice.request;
    final accounts = {
      for (final a in await (db.select(
        db.accounts,
      )..where((a) => a.deletedAt.isNull())).get())
        a.id: a,
    };
    final mine = p.last4 == null
        ? null
        : _resolveAccount(accounts.values.toList(), p);
    final rows =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.direction.equals('debit') &
                  t.currency.equals(p.currency) &
                  t.tags.like('%"${notice.other.tag}"%') &
                  t.tags.like('%"${notice.tag}"%').not() &
                  (t.deletedAt.isNull() |
                      t.tags.like('%"$mergedIntoTagPrefix%')) &
                  t.postedAt.isBetweenValues(
                    seen.subtract(isRequest ? noticeEarly : noticeLag),
                    seen.add(isRequest ? noticeLag : noticeEarly),
                  ),
            ))
            .get();
    TxRow? best;
    for (final t in rows) {
      final a = accounts[t.accountId];
      // A request that names no paying account fits any of them; one that
      // does fits its own account only.
      final sameAccount = mine == null
          ? isRequest && p.last4 == null
          : t.accountId == mine.id || (a != null && isUnknownCard(a));
      if (!sameAccount) continue;
      final abroad = sendsAbroad('${t.merchantRaw ?? ''} $text');
      final (asked, left) = isRequest
          ? (p.amountMinor, t.amountMinor)
          : (t.amountMinor, p.amountMinor);
      if (!withTransferFee(asked, left, abroad: abroad)) continue;
      int off(TxRow x) => (x.amountMinor - p.amountMinor).abs();
      Duration gap(TxRow x) => x.postedAt.difference(seen).abs();
      if (best == null ||
          off(t) < off(best) ||
          (off(t) == off(best) && gap(t) < gap(best))) {
        best = t;
      }
    }
    if (best == null) return null;
    final fee = (best.amountMinor - p.amountMinor).abs();
    final into = mergedInto(best);
    var tags = [for (final x in jsonDecode(best.tags) as List) '$x'];
    // "Card payment" alone was a guess at which card. The request names it, so
    // the guess goes unless a receipt or the person already settled it.
    final guessed =
        isRequest &&
        !best.reviewed &&
        tags.contains(cardBillTag) &&
        !tags.any(
          (x) =>
              x.startsWith(linkTagPrefix) ||
              x.startsWith(mergedTagPrefix) ||
              x.startsWith(mergedIntoTagPrefix),
        );
    if (guessed) {
      tags.removeWhere(
        (x) =>
            x == ownTransferTag ||
            x == cardBillTag ||
            x.startsWith(paysCardTagPrefix) ||
            x.startsWith(maybePaysTagPrefix) ||
            x.startsWith(origCategoryTagPrefix),
      );
    }
    tags = [...tags, notice.tag, if (fee > 0) '$moveFeeTagPrefix$fee'];
    final sources = {
      for (final s in jsonDecode(best.sources) as List) '$s',
      input.channel.wire,
    }.toList();
    // The request knows who was paid; the debit only knows how.
    final name = p.merchantRaw?.trim() ?? '';
    final rename = isRequest && name.isNotEmpty && !best.reviewed;
    final onUnknown = switch (accounts[best.accountId]) {
      final a? => isUnknownCard(a),
      null => false,
    };
    // Filed by how it was paid ("Instant Payments") until the payee was known.
    final refile = rename && !tags.contains(ownTransferTag);
    final category = !refile
        ? null
        : (await _resolver())
              .enrich(
                name,
                Direction.debit,
                accountId: mine?.id ?? best.accountId,
                amountMinor: p.amountMinor,
                source: input.channel,
                notes: null,
              )
              .categoryId;
    await (db.update(
      db.transactions,
    )..where((t) => t.id.equals(best!.id))).write(
      TransactionsCompanion(
        categoryId: refile ? Value(category) : const Value.absent(),
        excludeFromBudget: guessed ? const Value(false) : const Value.absent(),
        // What left the account, fee and all.
        amountMinor: isRequest || fee == 0
            ? const Value.absent()
            : Value(p.amountMinor),
        accountId: onUnknown && mine != null
            ? Value(mine.id)
            : const Value.absent(),
        merchantRaw: rename ? Value(name) : const Value.absent(),
        merchantNormalized: rename ? Value(name) : const Value.absent(),
        sources: Value(jsonEncode(sources)),
        tags: Value(jsonEncode(tags)),
      ),
    );
    await _markRaw(rawId, 'parsed', txId: into ?? best.id);
    if (into == null && isRequest) {
      if (sendsAbroad(text)) await _tagRemittance(best.id, text);
      final moved = await detectOwnTransfer(db, best.id, text: text);
      if (moved == null) await _tagRemittance(best.id, text);
    }
    return IngestOutcome(
      IngestStatus.merged,
      transactionId: into ?? best.id,
      reason: 'told_twice',
    );
  }

  /// The payment booked from a shop's receipt alone that this charge is, or
  /// null: the best fit by [receiptRowFit] among such rows in [nearby]
  /// (already this card's, or "Card not known"), the closest in time on a
  /// tie.
  TxRow? _receiptOnlyRow(
    List<TxRow> nearby,
    ParsedTransaction p,
    DateTime postedAt,
    Direction direction,
  ) {
    if (direction != Direction.debit) return null;
    final charge = Charge(
      id: '',
      amountMinor: p.amountMinor,
      postedAt: postedAt,
      merchant: p.merchantRaw ?? '',
      currency: p.currency,
    );
    TxRow? best;
    var bestScore = 0.0;
    var bestGap = 0;
    for (final t in nearby) {
      if (t.deletedAt != null ||
          t.sources != receiptOnlySourcesJson ||
          t.direction != 'debit') {
        continue;
      }
      final s = receiptRowFit(
        merchant: t.merchantNormalized ?? t.merchantRaw ?? '',
        amountMinor: t.amountMinor,
        currency: t.currency,
        at: t.postedAt,
        charge: charge,
      );
      if (s == null) continue;
      final gap = t.postedAt.difference(postedAt).inSeconds.abs();
      if (best == null || s > bestScore || (s == bestScore && gap < bestGap)) {
        best = t;
        bestScore = s;
        bestGap = gap;
      }
    }
    return best;
  }

  /// The card's own record of a payment first booked from the shop's
  /// receipt: the row moves onto this card and takes the bank's amount,
  /// currency and time; it keeps the shop's name, the receipt link and its
  /// category. One payment, now seen by both.
  Future<IngestOutcome> _confirmReceiptRow(
    String rawId,
    TxRow row,
    AccountRow account,
    TxnSource channel,
    ParsedTransaction p,
    DateTime postedAt,
    String text,
  ) async {
    final sources = {
      for (final s in jsonDecode(row.sources) as List) '$s',
      channel.wire,
    }.toList();
    var tags = [
      for (final t in (jsonDecode(row.tags) as List))
        if (!'$t'.startsWith('aed_billed:')) t,
    ];
    if (p.currency != 'AED') {
      final billed = p.billedAedMinor ?? billedAedMinor(text, p.amountMinor);
      if (billed != null) tags = [...tags, 'aed_billed:$billed'];
    }
    await (db.update(db.transactions)..where((t) => t.id.equals(row.id))).write(
      TransactionsCompanion(
        accountId: Value(account.id),
        amountMinor: Value(p.amountMinor),
        currency: Value(p.currency),
        postedAt: Value(postedAt),
        source: Value(channel.wire),
        sources: Value(jsonEncode(sources)),
        merchantRaw: Value(p.merchantRaw ?? row.merchantRaw),
        merchantNormalized: Value(row.merchantNormalized ?? row.merchantRaw),
        tags: Value(jsonEncode(tags)),
      ),
    );
    await _markRaw(rawId, 'parsed', txId: row.id);
    RewardOutcome? reward;
    if (p.currency == 'AED' && account.type == 'credit_card') {
      try {
        reward = await _reward(
          account,
          row.id,
          row.categoryId,
          row.merchantNormalized ?? p.merchantRaw,
          p.amountMinor,
          postedAt,
        );
      } on Object catch (e) {
        debugPrint('Reward calculation failed: $e');
      }
    }
    return IngestOutcome(
      IngestStatus.merged,
      transactionId: row.id,
      reward: reward,
      reason: 'confirms_receipt',
    );
  }

  /// The shared "Card not known" placeholder, when there is one.
  Future<AccountRow?> unknownCard() => _unknownCard();

  /// The categoriser (rules, memory, dictionary), for importers that store
  /// transactions of their own, like a statement.
  Future<CategoryResolver> categoryResolver() => _resolver();

  Future<CategoryResolver> _resolver() async {
    final rows = await (db.select(
      db.merchantRules,
    )..where((r) => r.isActive.equals(true))).get();
    final compiled = <CompiledRule>[];
    for (final r in rows) {
      try {
        compiled.add(compileStoredRule(r));
      } on Object {
        continue; // A rule that no longer compiles must not block capture.
      }
    }
    final cats = await db.select(db.categories).get();
    final system = {
      for (final c in cats)
        if (c.slug != null) c.slug!: c.id,
    };
    return CategoryResolver(
      compiled,
      system,
      globalMap: globalMap,
      memory: memory,
    );
  }

  Future<RewardOutcome?> _reward(
    AccountRow account,
    String txId,
    String? categoryId,
    String? merchant,
    int amountMinor,
    DateTime postedAt,
  ) async {
    final cards = await loadOwnedCards(db);
    final card = cards.where((c) => c.account.id == account.id).firstOrNull;
    if (card == null) return null;
    final today = toDubaiDate(postedAt);
    final slug = rewardSlug(categoryId);
    final key = merchantKey(merchant);
    final before = await cycleState(db, card, today, excludeTxId: txId);
    final q = quote(card.spec, before, Spend(amountMinor, slug, key));
    final after = await cycleState(db, card, today);
    final all = await rankables(db, cards, today);
    final self = all.firstWhere((r) => r.id == card.account.id);
    final nudge = nudgeFor(
      card: self,
      all: all,
      cycleEnd: cycleBounds(today, account.statementDay).$2,
      category: slug,
      merchantKey: key,
    );
    final rule = selectRule(card.spec, slug, key);
    double? capLimit, capUsed;
    if (rule?.capUnits != null) {
      capLimit = rule!.capUnits! * card.spec.pointValueAed;
      capUsed =
          (after.usage[rule.name]?.usedUnits ?? 0) * card.spec.pointValueAed;
    }
    return RewardOutcome(
      accountId: account.id,
      cardTitle: card.title,
      earnedValueMinor: q.valueMinor,
      ratePct: amountMinor == 0 ? 0 : q.valueMinor / amountMinor * 100,
      rule: q.rule,
      capLimitAed: capLimit,
      capUsedAed: capUsed,
      nudge: nudge?.message,
      suggestedAccountId: nudge?.suggestedCardId,
      check: checkCard(
        paidCardId: account.id,
        before: await rankablesFor(db, cards, today, excludeTxId: txId),
        spend: Spend(amountMinor, slug, key),
        unverifiedCardIds: {
          for (final c in cards)
            if (c.catalog.verifiedOn == null) c.account.id,
        },
      ),
    );
  }
}

/// Compiles a stored rule row for the engine.
CompiledRule compileStoredRule(RuleRow r) {
  final conditions = [
    for (final c in (jsonDecode(r.conditions) as List))
      Map<String, Object?>.from(c as Map),
  ];
  return compileRule(
    conditions,
    id: r.id,
    priority: r.priority,
    categoryId: r.categoryId,
    renameMerchant: r.renameMerchant,
    markTransfer: r.markTransfer,
    excludeFromBudget: r.excludeFromBudget,
    tags: [for (final t in (jsonDecode(r.tags) as List)) '$t'],
  );
}
