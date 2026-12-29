import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../core/engine/institutions.dart';
import '../data/api/dto.dart';
import '../data/api/ingest_api.dart';
import 'ingest_link.dart';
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
    this.currencyStated = true,
  });

  final int amountMinor;
  final String merchant;

  /// ISO code. When the Shortcut named none ([currencyStated] false) this is
  /// the fallback the parser was given (the home currency, AED by default),
  /// and the pipeline books the payment in the home currency (#580).
  final String currency;

  /// False when the payload carried no currency at all, only an amount.
  final bool currencyStated;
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
    currencyStated: currencyStated,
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

  /// 'dirhams'/'dhs' -> AED, 'rupees'/'rs'/'₹' -> INR, a known code ->
  /// itself, empty -> null (absent), anything else -> '' (present but not a
  /// currency: reject the payload).
  static String? normaliseCurrency(String? raw) {
    final c = (raw ?? '').trim().toUpperCase();
    if (c.isEmpty) return null;
    if (c == 'DIRHAM' || c == 'DIRHAMS' || c == 'DHS' || c == 'DH') {
      return 'AED';
    }
    if (c == 'RUPEE' || c == 'RUPEES' || c == 'RS' || c == 'RS.' || c == '₹') {
      return 'INR';
    }
    if (c == 'DOLLAR' || c == 'DOLLARS') return 'USD';
    if (c == 'EURO' || c == 'EUROS') return 'EUR';
    if (c == 'POUND' || c == 'POUNDS') return 'GBP';
    return knownCurrencies.contains(c) ? c : '';
  }

  /// An amount with no currency books in [fallbackCurrency] (the home
  /// currency; AED when the caller does not say).
  static ShortcutTransaction? tryParse(
    Uri uri, {
    DateTime? now,
    String fallbackCurrency = 'AED',
  }) {
    final isIngest =
        uri.host == 'ingest' || (uri.host.isEmpty && uri.path == '/ingest');
    if (!isIngest) return null;
    final q = uri.queryParameters;
    final amountRaw = (q['amount'] ?? '').trim();
    // A negative amount is money back, never a positive spend.
    final negative = amountRaw.startsWith('-');
    final parsed = parseAmount(negative ? amountRaw.substring(1) : amountRaw);
    if (parsed == null) return null;
    final stated = normaliseCurrency(q['currency']) ?? parsed.$2;
    if (stated != null && stated.isEmpty) return null;
    final currency = stated ?? fallbackCurrency.toUpperCase();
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
      currencyStated: stated != null,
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
    String fallbackCurrency = 'AED',
  }) {
    // "H&amp;M" from a Shortcut that passed the text on as HTML.
    final raw = _asciiDigits(rawInput)
        .replaceAll('&amp;', '&')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'");
    // The Pulse Shortcut's own labelled output ("Merchant: Carrefour").
    final labelled = _fromLabels(raw, now, fallbackCurrency);
    if (labelled != null) return labelled;
    // A card or pass name on its own line ("Emirates NBD Visa Platinum"),
    // often first (the notification's title, then the shop, then the
    // amount): it names the card, never the shop.
    final cardLine = raw
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && looksLikeCardName(l))
        .firstOrNull;
    // "AED 45.50" and "45.50 AED". A number right before a currency that is
    // itself followed by an amount ("ENOC 1043 AED 45.00") is part of the
    // name, never the amount.
    final matches =
        [
            ...RegExp(r'\b([A-Za-z]{3})\s?(\d[\d.,]*)').allMatches(raw),
            ...RegExp(r'(?<![\d.,])(\d[\d.,]*)\s?([A-Za-z]{3})\b(?!\s?\d)')
                .allMatches(raw)
                .map(_Swapped.new),
          ]
          ..retainWhere(
            (m) => knownCurrencies.contains(m.group(1)!.toUpperCase()),
          )
          ..sort((a, b) => a.start.compareTo(b.start));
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
    Match? chosen;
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
    final amountText = m.group(2)!;
    final cur = m.group(1)!;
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
    // A line with no digits that is not the wallet's own label ("Apple
    // Pay", "Wallet").
    merchant ??= raw
        .split('\n')
        .map((l) => l.trim())
        .where(
          (l) =>
              l.isNotEmpty &&
              !RegExp(r'\d').hasMatch(l) &&
              !_walletLabel.hasMatch(l) &&
              l != cardLine,
        )
        .firstOrNull;
    // Then a line that names a shop with a number in it ("ENOC 1043"), not
    // the amount, the card or a date.
    merchant ??= raw
        .split('\n')
        .map((l) => l.trim())
        .where(
          (l) =>
              _twoLetters.hasMatch(l) &&
              !l.contains(m.group(0)!) &&
              !_walletLabel.hasMatch(l) &&
              l != cardLine &&
              !RegExp(
                r'[•*]{2,}|\bending\b|\d{1,2}[/:.\-]\d{1,2}',
                caseSensitive: false,
              ).hasMatch(l),
        )
        .firstOrNull;
    // One line like "Test Shop AED 5.00" or "ENOC 1043 AED 45.00": the
    // words around the amount, a station or branch number included.
    if (merchant == null) {
      final line = raw
          .split('\n')
          .firstWhere(
            (l) => l.contains(m.group(0)!),
            orElse: () => raw.split('\n').first,
          );
      final rest = line
          .replaceFirst(m.group(0)!, ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (_twoLetters.hasMatch(rest) &&
          !_walletLabel.hasMatch(rest) &&
          !RegExp(
            r'[•*]{2,}|\bending\b',
            caseSensitive: false,
          ).hasMatch(rest)) {
        merchant = rest;
      }
    }
    final last4 =
        RegExp(
          r'(?:ending|[•*]{2,})\s*(\d{4})',
          caseSensitive: false,
        ).firstMatch(raw)?.group(1) ??
        (cardLine == null ? null : last4Of(cardLine));
    return ShortcutTransaction(
      amountMinor: toMinor(parsed.$1),
      merchant: (merchant == null || merchant.isEmpty) ? 'Apple Pay' : merchant,
      currency: parsed.$2 ?? fallbackCurrency.toUpperCase(),
      timestamp: now,
      card: cardLine,
      last4: last4,
      direction: isRefund ? 'credit' : 'debit',
    );
  }

  static final _cardWords = RegExp(
    r'\b(?:card|visa|mastercard|master card|amex|american express|'
    r'credit|debit|platinum|signature|infinite|titanium|world elite|'
    r'world|cashback|rewards|touchpoints|skywards|etihad guest|'
    r'covered card|prepaid)\b',
    caseSensitive: false,
  );

  /// A card or pass's own name ("ADCB TouchPoints Platinum", "Mashreq
  /// Cashback Card", "Visa •••• 1234"), not a shop: a card word or a known
  /// bank's name, and no amount.
  static bool looksLikeCardName(String line) {
    final l = line.trim();
    if (l.isEmpty || l.length > 60) return false;
    if (RegExp(r'\b[A-Za-z]{3}\s?\d|\d[\d,]*\.\d{2}').hasMatch(l)) {
      return false;
    }
    if (RegExp(r'^(?:at|@)\s', caseSensitive: false).hasMatch(l)) {
      return false;
    }
    if (_cardWords.hasMatch(l)) return true;
    // "Emirates NBD", "ADCB 1234": the bank's own name.
    final key = institutions.resolveKey(l);
    if (key == null) return false;
    final inst = institutions.get(key)!;
    final n = normName(l.replaceAll(RegExp(r'[\d•*]'), ''));
    // "Emirates Islamic Switch": the bank's name, then a short card name.
    return inst.allNames.any((a) {
          final b = normName(a);
          return b.length >= 3 &&
              (n == b ||
                  (n.startsWith(b) &&
                      l.trim().split(RegExp(r'\s+')).length <= 5));
        }) ||
        RegExp(r'[•*]{2,}|\d{4}\s*$').hasMatch(l);
  }

  /// "Merchant: Carrefour / Amount: AED 45.50 / Card: ENBD Visa 1234", the
  /// labelled lines the Pulse Wallet Shortcut writes ("Transaction",
  /// "Card or Pass" and "Name" are read too). Null when the text has no
  /// labelled amount.
  static ShortcutTransaction? _fromLabels(
    String raw,
    DateTime now,
    String fallbackCurrency,
  ) {
    final fields = <String, String>{};
    for (final line in raw.split(RegExp(r'[\n;|]'))) {
      final m = RegExp(
        r'^\s*(merchant|transaction|shop|name|amount|card or pass|card|pass|'
        r'currency|direction|type)\s*[:=]\s*(.+?)\s*$',
        caseSensitive: false,
      ).firstMatch(line);
      if (m == null) continue;
      fields.putIfAbsent(m.group(1)!.toLowerCase(), () => m.group(2)!);
    }
    final amountRaw = fields['amount'];
    if (amountRaw == null) return null;
    final negative = amountRaw.trim().startsWith('-');
    final parsed = parseAmount(
      negative ? amountRaw.trim().substring(1) : amountRaw,
    );
    if (parsed == null) return null;
    final stated = normaliseCurrency(fields['currency']) ?? parsed.$2;
    if (stated != null && stated.isEmpty) return null;
    final currency = stated ?? fallbackCurrency.toUpperCase();
    final merchant =
        fields['merchant'] ??
        fields['transaction'] ??
        fields['shop'] ??
        fields['name'];
    final card = fields['card or pass'] ?? fields['card'] ?? fields['pass'];
    final dir = (fields['direction'] ?? fields['type'] ?? '').toLowerCase();
    return ShortcutTransaction(
      amountMinor: toMinor(parsed.$1),
      merchant: (merchant == null || merchant.trim().isEmpty)
          ? 'Apple Pay'
          : merchant.trim(),
      currency: currency,
      timestamp: now,
      card: card,
      last4: card == null ? null : last4Of(card),
      direction: (negative || _creditWords.contains(dir.trim()))
          ? 'credit'
          : 'debit',
      currencyStated: stated != null,
    );
  }

  /// At least two letters, not necessarily side by side ("H&M", "A.R.").
  static final _twoLetters = RegExp(r'[A-Za-z].*[A-Za-z]');

  /// The wallet's own heading, never a shop name.
  static final _walletLabel = RegExp(
    r'^(?:apple pay|apple wallet|wallet|google pay|google wallet|samsung pay|'
    r'samsung wallet|payment|purchase|transaction|card)$',
    caseSensitive: false,
  );

  /// Arabic-Indic and Eastern Arabic numerals as ASCII digits, the Arabic
  /// decimal and thousands marks as "." and ",", and the dirham sign as AED:
  /// an iPhone set to Arabic shows "3,551.44 د.إ." or "٣٬٥٥١٫٤٤ د.إ.".
  static String _asciiDigits(String s) => s
      .replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (m) {
        final c = m.group(0)!.codeUnitAt(0);
        return '${c - (c >= 0x6F0 ? 0x6F0 : 0x660)}';
      })
      .replaceAll('\u066B', '.')
      .replaceAll('\u066C', ',')
      // An iPhone set to India shows "₹500.00" or "Rs. 500".
      .replaceAll(RegExp(r'₹\s?'), 'INR ')
      .replaceAllMapped(RegExp(r'\b(?:Rs|RS|rs)\.?\s?(?=\d)'), (_) => 'INR ')
      .replaceAll(
        RegExp('\u062F\\.?\\s?\u0625\\.?|\u062F\u0631\u0647\u0645'),
        'AED',
      );

  /// Parses Shortcuts amount text such as `45.50`, `AED 1,234.50`, `45,50`.
  /// Returns (value, currency?) or null if no positive number is found.
  static (double, String?)? parseAmount(String rawText) {
    final raw = _asciiDigits(rawText);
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
    // No currency named: the id stays what it always was (AED), whatever
    // the home currency, so a re-opened link still maps to one payment.
    final cur = currencyStated ? currency : 'AED';
    final basis =
        '$merchant|$amountMinor|$cur|${last4 ?? card ?? ''}'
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
    final payload = dto.toJson();
    // No currency named: the pipeline books it in the home currency (#580).
    final fields = payload['fields'];
    if (!currencyStated && fields is Map<String, Object?>) {
      fields.remove('currency');
    }
    return PendingIngest(
      id: externalId,
      channel: IngestChannel.appleShortcut,
      payload: payload,
      createdAt: now,
    );
  }
}

/// Per-install link key for `pulse://ingest` links.
///
/// A link that carries it (`&t=<key>`) was made for this phone, so the
/// payment saves without asking. A link without it, or with another key,
/// shows "Add this payment?" first and saves only when the person taps Add.
/// The Wallet, Bank SMS and screenshot Shortcuts use Pulse's own actions
/// (Record Payment and friends), which write to the on-phone inbox and need
/// no key. The key stays on this phone; the server never sees it.
class IngestTokenStore {
  IngestTokenStore(this._kv, {Random? random})
    : _random = random ?? Random.secure();
  final KvStore _kv;
  final Random _random;
  static const _key = 'ingest_token';

  /// This install's key, made on first use.
  Future<String> token() async {
    final existing = await _kv.read(_key);
    if (existing != null && existing.isNotEmpty) return existing;
    final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
    final t = 'pls_${base64Url.encode(bytes).replaceAll('=', '')}';
    await _kv.write(_key, t);
    return t;
  }

  /// How [presented] (a link's `t`) compares with this install's key,
  /// compared in constant time. Never makes a key: with none stored yet,
  /// no link can carry it.
  Future<IngestLinkKey> check(String? presented) async {
    final p = presented?.trim() ?? '';
    if (p.isEmpty) return IngestLinkKey.missing;
    final existing = await _kv.read(_key);
    if (existing == null || existing.isEmpty) return IngestLinkKey.other;
    return constantTimeEquals(p, existing)
        ? IngestLinkKey.matches
        : IngestLinkKey.other;
  }

  Future<String> rotate() async {
    await _kv.remove(_key);
    return token();
  }
}

/// A "45.50 AED" match read as currency first: group 1 the currency, group 2
/// the amount, like "AED 45.50".
class _Swapped implements Match {
  _Swapped(this._m);
  final Match _m;
  @override
  String? group(int g) => switch (g) {
    0 => _m.group(0),
    1 => _m.group(2),
    2 => _m.group(1),
    _ => null,
  };
  @override
  String? operator [](int g) => group(g);
  @override
  List<String?> groups(List<int> gs) => [for (final g in gs) group(g)];
  @override
  int get groupCount => 2;
  @override
  int get start => _m.start;
  @override
  int get end => _m.end;
  @override
  String get input => _m.input;
  @override
  Pattern get pattern => _m.pattern;
}
