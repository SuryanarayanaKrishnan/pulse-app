import '../entitlement/entitlement.dart';
import 'billing_contracts.dart';
import 'products.dart';

/// Where a Plus subscription stands (#654).
///
/// Every state is derived from store data (a [VerifiedPurchase], or the
/// [Entitlement] built from one) and the clock; nothing is guessed. Only the
/// plan changes between states: billing never deletes or hides data the
/// person already imported, categorised or read (#576's downgrade path keeps
/// it; Pro-only reading just stops).
enum SubscriptionState {
  /// Inside the introductory free trial, renewing at its end.
  trial,

  /// Paid and renewing.
  active,

  /// The person cancelled (in a trial or a paid period). Plus stays on until
  /// [SubscriptionStatus.endsAt].
  cancelledButActive,

  /// The store couldn't take the renewal payment and is retrying. Plus stays
  /// on; Settings shows one calm "Update payment" line.
  gracePeriod,

  /// The paid period (and any store grace) ended. Free.
  expired,

  /// Refunded or revoked by the store. Free immediately.
  revoked;

  /// Whether this state includes Plus.
  bool get isPlus => switch (this) {
    trial || active || cancelledButActive || gracePeriod => true,
    expired || revoked => false,
  };
}

/// A [SubscriptionState] with the date the paywall and Settings show.
class SubscriptionStatus {
  const SubscriptionStatus(
    this.state, {
    this.productId,
    this.endsAt,
    this.inTrial = false,
  });

  /// Free with no subscription behind it.
  static const none = SubscriptionStatus(SubscriptionState.expired);

  final SubscriptionState state;

  /// The store product (monthly or yearly), when known.
  final String? productId;

  /// When the current period (or the trial) ends, when the store said.
  final DateTime? endsAt;

  /// Inside the introductory trial (also when cancelled during it).
  final bool inTrial;

  bool get isPlus => state.isPlus;

  @override
  String toString() =>
      'SubscriptionStatus(${state.name}, $productId, ends $endsAt, '
      'trial: $inTrial)';
}

/// How long one period of [productId] lasts, rounded up (a year can have
/// 366 days, a month 31) so a boundary never cuts a paid day short.
Duration planLength(String? productId) => productId == PlusProducts.monthly
    ? const Duration(days: 31)
    : const Duration(days: 366);

/// The state of a purchase the verifier checked, at [now].
///
/// Order matters: a refund beats everything; a period that ended without a
/// store grace period is expired even if the store still says it renews; a
/// cancelled trial reads as cancelled (with [SubscriptionStatus.inTrial]) so
/// Settings can say when Plus ends (the trial end date).
SubscriptionStatus statusOfPurchase(VerifiedPurchase p, DateTime now) {
  SubscriptionState state;
  if (p.revoked) {
    state = SubscriptionState.revoked;
  } else if (p.inGracePeriod) {
    state = SubscriptionState.gracePeriod;
  } else if (p.expiresAt case final end? when !now.isBefore(end)) {
    state = SubscriptionState.expired;
  } else if (!p.willRenew) {
    state = SubscriptionState.cancelledButActive;
  } else if (p.inTrial) {
    state = SubscriptionState.trial;
  } else {
    state = SubscriptionState.active;
  }
  return SubscriptionStatus(
    state,
    productId: p.productId,
    endsAt: p.expiresAt,
    inTrial: p.inTrial,
  );
}

/// The state behind an [Entitlement] the app holds (from the cache or the
/// store). A free entitlement is [SubscriptionState.expired]; the service
/// keeps the last store-derived status when it needs to tell a refund apart.
///
/// A Plus entitlement is never reported expired here: once it is past its
/// date it is either inside the short offline grace (the store hasn't been
/// reached yet, and a renewal is likely) or already switched to free by the
/// service.
SubscriptionStatus statusOfEntitlement(Entitlement e) {
  if (!e.isPlus) return SubscriptionStatus.none;
  final SubscriptionState state;
  if (e.inGracePeriod) {
    state = SubscriptionState.gracePeriod;
  } else if (!e.willRenew && !e.mock) {
    state = SubscriptionState.cancelledButActive;
  } else if (e.inTrial) {
    state = SubscriptionState.trial;
  } else {
    state = SubscriptionState.active;
  }
  return SubscriptionStatus(
    state,
    productId: e.offerId,
    endsAt: e.expiresAt,
    inTrial: e.inTrial,
  );
}

/// The entitlement a checked purchase gives at [now]: Plus for trial,
/// active, cancelled-but-active and grace; free for expired and revoked.
Entitlement entitlementOfPurchase(VerifiedPurchase p, DateTime now) {
  if (!statusOfPurchase(p, now).isPlus) return const Entitlement.free();
  return Entitlement(
    Plan.plus,
    offerId: p.productId,
    since: p.purchasedAt,
    mock: false,
    source: p.source,
    expiresAt: p.expiresAt,
    willRenew: p.willRenew,
    inTrial: p.inTrial,
    inGracePeriod: p.inGracePeriod,
  );
}

/// How long a cached Plus keeps working without reaching the store, past
/// the end of the paid period (#651): a renewal usually happened, the phone
/// just hasn't been online.
const offlineGrace = Duration(days: 3);

/// The entitlement a cached store answer still gives at [now], or null when
/// the cache can't be trusted any more (expired past [offlineGrace], or the
/// clock was set back by more than one plan length).
///
/// A cache with no end date (a verifier that can't read one on the phone)
/// is treated as ending one plan length after it was last verified.
Entitlement? entitlementOfCache(CachedEntitlement c, DateTime now) {
  final length = planLength(c.productId);
  // The phone's clock reads far earlier than when the store last answered:
  // it was set back. Small differences (time zones, a wrong clock fixed)
  // are tolerated; the store refresh that follows settles it anyway.
  if (c.lastVerifiedAt.isAfter(now.add(length))) return null;
  final end = c.expiresAt ?? c.lastVerifiedAt.add(length);
  if (!now.isBefore(end.add(offlineGrace))) return null;
  return Entitlement(
    Plan.plus,
    offerId: c.productId,
    mock: false,
    source: c.source,
    expiresAt: c.expiresAt,
    willRenew: c.willRenew,
    inTrial: c.inTrial,
    inGracePeriod: c.inGracePeriod,
  );
}
