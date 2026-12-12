import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../data/api/dto.dart';
import '../data/api/ingest_api.dart';
import 'ingest_queue.dart';
import 'kv_store.dart';

/// A transaction handed over by the iOS Shortcuts Wallet automation via
/// `pulse://ingest?amount=..&merchant=..&card=..[&currency=..&ts=..&direction=..]`.
@immutable
class ShortcutTransaction {
  const ShortcutTransaction({
    required this.amountMinor,
    required this.merchant,
    required this.currency,
    required this.timestamp,
    this.card,
    this.last4,
    this.direction = 'debit',
    this.viaScreenshot = false,
    this.viaNudge = false,
  });

  final int amountMinor;
  final String merchant;
  final String currency;
  final DateTime timestamp;
  final String? card;
  final String? last4;
  final String direction;

  /// Read from a screenshot: the app shows a light Undo/Edit confirmation.
  final bool viaScreenshot;

  /// Read from a screenshot that the "ask then capture" nudge took after a
  /// shopping app closed. Always also [viaScreenshot].
  final bool viaNudge;

  ShortcutTransaction asScreenshot({bool nudge = false}) => ShortcutTransaction(
    amountMinor: amountMinor,
    merchant: merchant,
    currency: currency,
    timestamp: timestamp,
    card: card,
    last4: last4,
    direction: direction,
    viaScreenshot: true,
    viaNudge: nudge,
  );

  /// Parses a deep link. Returns null when it is not an ingest link or has no
  /// usable positive amount.
  /// Currency codes a wallet tap may legitimately carry. Anything else in
  /// the currency slot is a mapping mistake, not money.
  static const knownCurrencies = {
    'AED',
    'USD',
    'EUR',
    'GBP',
    'SAR',
    'QAR',
    'KWD',
    'BHD',
    'OMR',
    'INR',
    'PKR',
    'PHP',
    'AUD',
    'CAD',
    'CHF',
    'JPY',
    'CNY',
    'SGD',
    'HKD',
    'NZD',
    'ZAR',
    'EGP',
    'JOD',
    'LBP',
    'TRY',
    'THB',
    'MYR',
    'IDR',
    'KRW',
    'RUB',
  };

  static const _creditWords = {
    'credit',
    'cr',
    'refund',
    'refunded',
    'reversal',
    'reversed',
    'return',
    'returned',
    'income',
  };

  /// 'dirhams'/'dhs' -> AED, a known code -> itself, empty -> null (absent),
  /// anything else -> '' (present but not a currency: reject the payload).
  static String? normaliseCurrency(String? raw) {
    final c = (raw ?? '').trim().toUpperCase();
    if (c.isEmpty) return null;
    if (c == 'DIRHAM' || c == 'DIRHAMS' || c == 'DHS' || c == 'DH') {
      return 'AED';
    }
    if (c == 'DOLLAR' || c == 'DOLLARS') return 'USD';
    if (c == 'EURO' || c == 'EUROS') return 'EUR';
    if (c == 'POUND' || c == 'POUNDS') return 'GBP';
    return knownCurrencies.contains(c) ? c : '';
  }

  static ShortcutTransaction? tryParse(Uri uri, {DateTime? now}) {
    final isIngest =
        uri.host == 'ingest' || (uri.host.isEmpty && uri.path == '/ingest');
    if (!isIngest) return null;
    final q = uri.queryParameters;
    final amountRaw = (q['amount'] ?? '').trim();
    // A negative amount is money back, never a positive spend.
    final negative = amountRaw.startsWith('-');
    final parsed = parseAmount(negative ? amountRaw.substring(1) : amountRaw);
    if (parsed == null) return null;
    final currency = normaliseCurrency(q['currency']) ?? parsed.$2 ?? 'AED';
    if (currency.isEmpty) return null;
    final card = q['card']?.trim();
    final merchant = q['merchant']?.trim();
    final dir = (q['direction'] ?? '').trim().toLowerCase();
    return ShortcutTransaction(
      amountMinor: toMinor(parsed.$1),
      merchant: (merchant == null || merchant.isEmpty) ? 'Apple Pay' : merchant,
      currency: currency,
      timestamp: _parseTs(q['ts']) ?? now ?? DateTime.now(),
      card: (card == null || card.isEmpty) ? null : card,
      last4: card == null ? null : last4Of(card),
      direction: (negative || _creditWords.contains(dir)) ? 'credit' : 'debit',
    );
  }

  /// A Wallet tap iOS gave no amount for. Counts as a working automation but
  /// is never stored as a payment.
  factory ShortcutTransaction.walletTap(DateTime at) => ShortcutTransaction(
    amountMinor: 0,
    merchant: 'Wallet tap',
    currency: 'AED',
    timestamp: at,
  );

  bool get isPlaceholder => amountMinor == 0;

  /// Reads a payment out of the whole Wallet Shortcut Input as text, for an
  /// action nobody mapped by hand. All it needs is a currency and an amount
  /// ("AED 45.50", "45.50 AED"); merchant comes from "at X" or a line with no
  /// digits, card from "ending 1234" or "•••• 1234".
  static ShortcutTransaction? fromWalletText(
    String rawInput, {
    required DateTime now,
  }) {
    final raw = _asciiDigits(rawInput);
    final matches =
        RegExp(r'\b([A-Za-z]{3})\s?(\d[\d.,]*)|(\d[\d.,]*)\s?([A-Za-z]{3})\b')
            .allMatches(raw)
            .where((m) {
              final cur = (m.group(1) ?? m.group(4))!.toUpperCase();
              return knownCurrencies.contains(cur);
            })
            .toList();
    if (matches.isEmpty) return null;
    // An amount tied to a balance, limit or offer is not a payment; only
    // amounts the text presents as paid/charged/refunded (or plain, with no
    // such wording around them) may book. Ads must never book as spend.
    final notPayment = RegExp(
      r'\b(balance|available|limit|win|won|offer|save|earn|bonus|loan|'
      r'pre[- ]?approved|emi|discount|cashback offer|up to)\b',
      caseSensitive: false,
    );
    final paymentWord = RegExp(
      r'\b(paid|pay|purchase|spent|charged|refund|refunded|credited|debit|'
      r'credit|at)\b',
      caseSensitive: false,
    );
    RegExpMatch? chosen;
    for (final m in matches) {
      final before = raw.substring(m.start > 40 ? m.start - 40 : 0, m.start);
      final after = raw.substring(
        m.end,
        m.end + 24 <= raw.length ? m.end + 24 : raw.length,
      );
      final tainted =
          notPayment.hasMatch(before) &&
          !RegExp(
            r'\b(paid|purchase|spent|charged|refund)',
            caseSensitive: false,
          ).hasMatch(before);
      if (tainted) continue;
      if (paymentWord.hasMatch(before) || paymentWord.hasMatch(after)) {
        chosen = m;
        break;
      }
      chosen ??= m;
    }
    if (chosen == null) return null;
    final m = chosen;
    final amountText = m.group(2) ?? m.group(3)!;
    final cur = (m.group(1) ?? m.group(4))!;
    final parsed = parseAmount('$cur $amountText');
    if (parsed == null) return null;
    final isRefund = RegExp(
      r'\b(refund|refunded|credited|reversal|reversed|returned)\b',
      caseSensitive: false,
    ).hasMatch(raw);
    var merchant = RegExp(
      r'(?:\bat|@)\s+([^\n,]+?)(?=\s+(?:ending|using|with|on)\b|[\n,]|$)',
      caseSensitive: false,
    ).firstMatch(raw)?.group(1)?.trim();
    merchant ??= raw
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !RegExp(r'\d').hasMatch(l))
        .firstOrNull;
    // One line like "Test Shop AED 5.00": the words around the amount.
    if (merchant == null) {
      final rest = raw
          .split('\n')
          .first
          .replaceFirst(m.group(0)!, ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (RegExp(r'[A-Za-z]{2}').hasMatch(rest) &&
          !RegExp(r'\d').hasMatch(rest)) {
        merchant = rest;
      }
    }
    final last4 = RegExp(
      r'(?:ending|[•*]{2,})\s*(\d{4})',
      caseSensitive: false,
    ).firstMatch(raw)?.group(1);
    return ShortcutTransaction(
      amountMinor: toMinor(parsed.$1),
      merchant: (merchant == null || merchant.isEmpty) ? 'Apple Pay' : merchant,
      currency: parsed.$2 ?? 'AED',
      timestamp: now,
      last4: last4,
      direction: isRefund ? 'credit' : 'debit',
    );
  }

  /// Arabic-Indic and Eastern Arabic numerals as ASCII digits.
  static String _asciiDigits(String s) =>
      s.replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (m) {
        final c = m.group(0)!.codeUnitAt(0);
        return '${c - (c >= 0x6F0 ? 0x6F0 : 0x660)}';
      });

  /// Parses Shortcuts amount text such as `45.50`, `AED 1,234.50`, `45,50`.
  /// Returns (value, currency?) or null if no positive number is found.
  static (double, String?)? parseAmount(String raw) {
    if (raw.trim().startsWith('-')) return null;
    String? currency;
    for (final w in RegExp(r'[A-Za-z]+').allMatches(raw)) {
      final c = normaliseCurrency(w.group(0));
      if (c != null && c.isNotEmpty) {
        currency = c;
        break;
      }
    }
    var n = raw.replaceAll(RegExp(r'[^0-9.,]'), '');
    if (n.isEmpty) return null;
    if (n.contains(',') && n.contains('.')) {
      // Whichever separator comes last is the decimal point.
      n = n.lastIndexOf(',') > n.lastIndexOf('.')
          ? n.replaceAll('.', '').replaceAll(',', '.')
          : n.replaceAll(',', '');
    } else if (n.contains(',')) {
      n = RegExp(r',\d{1,2}$').hasMatch(n)
          ? n.replaceAll(',', '.')
          : n.replaceAll(',', '');
    }
    final v = double.tryParse(n);
    if (v == null || v <= 0) return null;
    return (v, currency);
  }

  /// Trailing four digits of a card label like `Emirates NBD •••• 4821`.
  static String? last4Of(String card) =>
      RegExp(r'(\d{4})\D*$').firstMatch(card)?.group(1);

  static DateTime? _parseTs(String? ts) {
    if (ts == null || ts.isEmpty) return null;
    final secs = int.tryParse(ts);
    if (secs != null) {
      return DateTime.fromMillisecondsSinceEpoch(
        secs > 100000000000 ? secs : secs * 1000,
      );
    }
    return DateTime.tryParse(ts);
  }

  /// Stable per-transaction id so a re-opened link does not double-count.
  String get externalId {
    // Direction and the exact second: a same-minute refund is not the
    // purchase, and two genuine taps seconds apart are two payments. A
    // re-opened link carries the same ts, so it still maps to one id.
    final second = timestamp.toUtc().millisecondsSinceEpoch ~/ 1000;
    final basis =
        '$merchant|$amountMinor|$currency|${last4 ?? card ?? ''}'
        '|$direction|$second';
    return 'shortcut:${sha1.convert(utf8.encode(basis)).toString().substring(0, 24)}';
  }

  PendingIngest toPending(DateTime now) {
    final amount = (amountMinor / 100).toStringAsFixed(2);
    final dto = IngestRequestDto(
      rawText:
          '${viaScreenshot ? 'Screenshot' : 'Apple Pay'} $merchant $currency $amount${card == null ? '' : ' $card'}',
      institution: null,
      receivedAt: timestamp,
      externalId: externalId,
      fields: IngestFieldsDto(
        amountMinor: amountMinor,
        currency: currency,
        direction: direction,
        merchant: merchant,
        last4: last4,
        postedAt: timestamp,
      ),
    );
    return PendingIngest(
      id: externalId,
      channel: IngestChannel.appleShortcut,
      payload: dto.toJson(),
      createdAt: now,
    );
  }
}

/// Per-install ingest token shown in the guided setup screen.
///
/// NOTE: the backend currently authenticates ingest with the user's Supabase
/// JWT only and has no ingest-token endpoint, so this token is generated and
/// stored locally and is not yet accepted server-side. The `pulse://` Open-URL
/// flow (which posts through the signed-in app) does not need it.
class IngestTokenStore {
  IngestTokenStore(this._kv, {Random? random})
    : _random = random ?? Random.secure();
  final KvStore _kv;
  final Random _random;
  static const _key = 'ingest_token';

  Future<String> token() async {
    final existing = await _kv.read(_key);
    if (existing != null && existing.isNotEmpty) return existing;
    final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
    final t = 'pls_${base64Url.encode(bytes).replaceAll('=', '')}';
    await _kv.write(_key, t);
    return t;
  }

  Future<String> rotate() async {
    await _kv.remove(_key);
    return token();
  }
}
