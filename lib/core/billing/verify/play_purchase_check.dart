import 'dart:convert';

import '../../entitlement/entitlement.dart';
import '../billing_contracts.dart';
import '../products.dart';
import 'rsa_pkcs1.dart';
import 'verify_outcome.dart';

/// `purchaseState` values inside Google Play's purchase JSON.
///
/// The JSON keeps the old wire values: 0 is purchased and 4 is pending. The
/// Billing Library maps them to its own `Purchase.PurchaseState` constants
/// (PURCHASED = 1, PENDING = 2), which reach Dart as
/// `PurchaseStateWrapper`; the verifier checks that too. A missing field is
/// read as purchased, as the Billing Library does.
const playJsonPurchased = 0;
const playJsonPending = 4;

/// Checks a Google Play purchase on the phone. Pure: no store calls.
///
/// [originalJson] must be the exact string Play signed (the plugin's
/// `localVerificationData`); [signature] is its base64 signature; [key] the
/// app's Play licence key (null when none was compiled in).
///
/// [productId] and [purchaseToken], when given, are what the plugin reported
/// and must match the signed JSON. Play's JSON has no expiry, so `expiresAt`
/// is [estimatePlayExpiry]: an estimate refreshed on every store query.
VerifyOutcome checkPlayPurchase({
  required String originalJson,
  required String signature,
  required RsaPublicKey? key,
  required String packageName,
  required DateTime now,
  String? productId,
  String? purchaseToken,
}) {
  if (key == null) {
    return const VerifyOutcome.rejected(VerifyRejection.noPublicKey);
  }
  if (originalJson.isEmpty || signature.trim().isEmpty) {
    return const VerifyOutcome.rejected(VerifyRejection.malformed);
  }
  final List<int> sig;
  try {
    sig = base64.decode(signature.trim());
  } on FormatException {
    return const VerifyOutcome.rejected(VerifyRejection.badSignature);
  }
  // Signature first: nothing in the JSON is read until it is proven.
  if (!verifyPkcs1Sha1(key, utf8.encode(originalJson), sig)) {
    return const VerifyOutcome.rejected(VerifyRejection.badSignature);
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(originalJson);
  } on FormatException {
    return const VerifyOutcome.rejected(VerifyRejection.malformed);
  }
  if (decoded is! Map<String, Object?>) {
    return const VerifyOutcome.rejected(VerifyRejection.malformed);
  }
  final json = decoded;

  if (json['packageName'] != packageName) {
    return const VerifyOutcome.rejected(VerifyRejection.wrongApp);
  }

  // Billing Library 5+ may write `productIds`; older JSON has `productId`.
  final ids = <String>[
    if (json['productIds'] case final List<Object?> list)
      for (final v in list)
        if (v is String) v,
    if (json['productId'] case final String one) one,
  ];
  if (ids.isEmpty) {
    return const VerifyOutcome.rejected(VerifyRejection.malformed);
  }
  final id = productId ?? ids.first;
  if (!ids.contains(id)) {
    return const VerifyOutcome.rejected(VerifyRejection.mismatch);
  }
  if (!PlusProducts.all.contains(id)) {
    return const VerifyOutcome.rejected(VerifyRejection.unknownProduct);
  }

  final token = json['purchaseToken'];
  if (token is! String || token.isEmpty) {
    return const VerifyOutcome.rejected(VerifyRejection.malformed);
  }
  if (purchaseToken != null && purchaseToken != token) {
    return const VerifyOutcome.rejected(VerifyRejection.mismatch);
  }

  final state = json['purchaseState'] ?? playJsonPurchased;
  if (state == playJsonPending) {
    return const VerifyOutcome.rejected(VerifyRejection.pending);
  }
  if (state != playJsonPurchased) {
    return const VerifyOutcome.rejected(VerifyRejection.notPurchased);
  }

  final timeMs = json['purchaseTime'];
  if (timeMs is! num) {
    return const VerifyOutcome.rejected(VerifyRejection.malformed);
  }
  final purchasedAt = DateTime.fromMillisecondsSinceEpoch(
    timeMs.toInt(),
    isUtc: true,
  );

  return VerifyOutcome.verified(
    VerifiedPurchase(
      productId: id,
      source: EntitlementSource.play,
      purchasedAt: purchasedAt,
      expiresAt: estimatePlayExpiry(purchasedAt, id, now),
      willRenew: json['autoRenewing'] == true,
    ),
  );
}

/// The first renewal boundary after [now]: [purchasedAt] plus a whole
/// number of plan periods ([PlusProducts.period]), counted in UTC calendar
/// months from the original purchase day (a 31st falls back to the month's
/// last day, as Play does).
///
/// An estimate. Play's on-phone purchase has no expiry; it lists a
/// subscription only while it is active, so the app reads the store again
/// on every launch and restore and this value is refreshed each time. It
/// can be off around a free trial (the trial shifts the renewal day), a
/// grace period, an account hold, a pause or a plan change. The exact date
/// needs the Google Play Developer API (`docs/billing/VERIFICATION.md`).
DateTime estimatePlayExpiry(
  DateTime purchasedAt,
  String productId,
  DateTime now,
) {
  final start = purchasedAt.toUtc();
  final step = PlusProducts.period(productId) == 'month' ? 1 : 12;
  final current = now.toUtc();
  final elapsed =
      (current.year - start.year) * 12 + (current.month - start.month);
  var k = elapsed ~/ step;
  if (k < 1) k = 1;
  while (k > 1 && _addMonths(start, (k - 1) * step).isAfter(current)) {
    k--;
  }
  var end = _addMonths(start, k * step);
  while (!end.isAfter(current)) {
    k++;
    end = _addMonths(start, k * step);
  }
  return end;
}

DateTime _addMonths(DateTime d, int months) {
  final total = d.month - 1 + months;
  final year = d.year + total ~/ 12;
  final month = total % 12 + 1;
  final lastDay = DateTime.utc(year, month + 1, 0).day;
  final day = d.day > lastDay ? lastDay : d.day;
  return DateTime.utc(
    year,
    month,
    day,
    d.hour,
    d.minute,
    d.second,
    d.millisecond,
    d.microsecond,
  );
}
