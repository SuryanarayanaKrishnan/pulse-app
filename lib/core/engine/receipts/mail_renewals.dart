/// Upcoming renewals read from email (#511): "Your plan will renew on
/// 15 January, you will be charged USD 20". Pure Dart.
///
/// A reminder is a charge that has NOT happened: it feeds Subscriptions
/// (and the renewal notifications built from it), never spending. Only the
/// extracted fields are kept, in `app_settings`, which never syncs.
library;

import 'dart:convert';

import '../dates.dart';
import '../mail_detector.dart' show descriptorAliasesFor;
import '../subscriptions.dart';
import '../types.dart' show stableSorted;
import 'receipt_matcher.dart' show approxAedPerUnit;

class MailRenewal {
  const MailRenewal({
    required this.merchant,
    required this.dueOn,
    required this.messageId,
    required this.seenOn,
    this.amountMinor,
    this.currency,
  });

  final String merchant;
  final DateTime dueOn;
  final String messageId;

  /// When the reminder email arrived.
  final DateTime seenOn;
  final int? amountMinor;
  final String? currency;

  /// The amount in AED fils, at the approximate rate when the email bills in
  /// another currency; null when there is no amount or no known rate.
  int? get aedMinor {
    final a = amountMinor;
    if (a == null) return null;
    final c = (currency ?? 'AED').toUpperCase();
    final rate = approxAedPerUnit[c]?.rate;
    return rate == null ? null : (a * rate).round();
  }

  String get key => merchant.trim().toLowerCase();

  Map<String, Object?> toJson() => {
    'm': merchant,
    'd': dueOn.toIso8601String(),
    'id': messageId,
    's': seenOn.toIso8601String(),
    'a': amountMinor,
    'c': currency,
  };

  static MailRenewal? fromJson(Map<String, Object?> j) {
    final d = DateTime.tryParse('${j['d']}');
    final m = j['m'] as String?;
    if (d == null || m == null || m.isEmpty) return null;
    return MailRenewal(
      merchant: m,
      dueOn: d,
      messageId: '${j['id'] ?? ''}',
      seenOn: DateTime.tryParse('${j['s']}') ?? d,
      amountMinor: (j['a'] as num?)?.toInt(),
      currency: j['c'] as String?,
    );
  }
}

/// One renewal per shop: a newer reminder replaces an older one, and dates
/// more than [keepPastDays] gone are dropped.
List<MailRenewal> upsertRenewal(
  List<MailRenewal> list,
  MailRenewal r, {
  required DateTime today,
}) {
  final out = [
    for (final x in list)
      if (x.key != r.key) x,
    r,
  ];
  return pruneRenewals(out, today: today);
}

const keepPastDays = 2;

List<MailRenewal> pruneRenewals(
  List<MailRenewal> list, {
  required DateTime today,
}) {
  final cut = DateTime(
    today.year,
    today.month,
    today.day,
  ).subtract(const Duration(days: keepPastDays));
  return [
    for (final x in list)
      if (!x.dueOn.isBefore(cut)) x,
  ]..sort((a, b) => a.dueOn.compareTo(b.dueOn));
}

String encodeRenewals(List<MailRenewal> list) =>
    jsonEncode([for (final r in list) r.toJson()]);

List<MailRenewal> decodeRenewals(String? raw) {
  if (raw == null || raw.isEmpty) return [];
  try {
    return [
      for (final j in jsonDecode(raw) as List)
        ?MailRenewal.fromJson(Map<String, Object?>.from(j as Map)),
    ];
  } on Object {
    return [];
  }
}

bool _sameShop(String itemMerchant, String itemKey, MailRenewal r) {
  final names = {
    r.key,
    ...descriptorAliasesFor(r.merchant),
  }.where((n) => n.length >= 2);
  final hay = '${itemMerchant.toLowerCase()} ${subMerchantKey(itemKey)}'
      .replaceAll(RegExp(r'[^a-z0-9&+ ]'), ' ');
  return names.any(
    (n) => RegExp(
      '(^| )${RegExp.escape(n.replaceAll(RegExp(r'[^a-z0-9&+ ]'), ' ').trim())}( |\$)',
    ).hasMatch(hay),
  );
}

/// Whether renewal email [r] is about the subscription shown as
/// [merchant] (series [key]): the same test the Subscriptions list uses, so
/// Ask Pulse names the same email as the source (#502).
bool renewalIsFor(String merchant, String key, MailRenewal r) =>
    _sameShop(merchant, key, r);

/// Subscriptions with what the emails say is coming (#511): a known
/// subscription takes the emailed renewal date (and amount, when it is in
/// AED or a known rate); a shop the card history has not shown yet is added
/// as a new, unconfirmed subscription. Past dates are ignored.
///
/// [ignoredKeys] are the subscriptions the person hid: an email never
/// brings one back.
SubRadar withMailRenewals(
  SubRadar radar,
  List<MailRenewal> renewals, {
  required CalDate today,
  Set<String> ignoredKeys = const {},
}) {
  if (renewals.isEmpty) return radar;
  final items = [...radar.items];
  for (final r in renewals) {
    final due = CalDate(r.dueOn.year, r.dueOn.month, r.dueOn.day);
    if (due.daysSince(today) < 0) continue;
    if (ignoredKeys.any((k) => _sameShop(k, k, r))) continue;
    final soon = due.daysSince(today) <= renewsSoonDays;
    final i = items.indexWhere((x) => _sameShop(x.merchant, x.key, r));
    if (i >= 0) {
      final x = items[i];
      // The amount the email names against the last charge: only in AED,
      // where no exchange rate can make a false change.
      final last =
          x.series?.lastAmountMinor ??
          x.candidate?.amountMinor ??
          x.amountMinor;
      final aed = (r.currency ?? 'AED').toUpperCase() == 'AED';
      final changed =
          aed && r.amountMinor != null && priceChanged(last, r.amountMinor!);
      items[i] = x.copyWith(
        amountMinor: r.aedMinor ?? x.amountMinor,
        nextOn: due,
        flags: [
          for (final f in x.flags)
            if (f != SubFlag.renewsSoon &&
                !(changed && f == SubFlag.priceChange))
              f,
          if (changed) SubFlag.priceChange,
          if (soon) SubFlag.renewsSoon,
        ],
        priceWasMinor: changed ? last : null,
      );
    } else {
      final seen = CalDate(r.seenOn.year, r.seenOn.month, r.seenOn.day);
      final amount = r.aedMinor ?? 0;
      items.add(
        SubItem(
          key: r.key,
          merchant: r.merchant,
          cadence: 'monthly',
          amountMinor: amount,
          nextOn: due,
          flags: [SubFlag.newSub, if (soon) SubFlag.renewsSoon],
          confirmed: false,
          // Keep or hide it like any first charge.
          candidate: SubCandidate(
            key: r.key,
            merchant: r.merchant,
            lastOn: seen,
            amountMinor: amount,
            nextOn: due,
            cadence: 'monthly',
            trialEnded: false,
          ),
        ),
      );
    }
  }
  return SubRadar(
    stableSorted(items, (a, b) {
      if (a.needsLook != b.needsLook) return a.needsLook ? -1 : 1;
      final c = a.nextOn.compareTo(b.nextOn);
      return c != 0 ? c : a.merchant.compareTo(b.merchant);
    }),
  );
}
