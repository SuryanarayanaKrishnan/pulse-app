import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart'
    show ReplacementMode, SubscriptionOfferDetailsWrapper;
import 'package:in_app_purchase_android/in_app_purchase_android.dart'
    show
        ChangeSubscriptionParam,
        GooglePlayProductDetails,
        GooglePlayPurchaseDetails,
        GooglePlayPurchaseParam;
import 'package:in_app_purchase_platform_interface/in_app_purchase_platform_interface.dart';

import '../entitlement/entitlement.dart';
import 'billing_contracts.dart';
import 'products.dart';
import 'purchase_verifier_impl.dart';
import 'secure_entitlement_cache.dart';
import 'subscription_state.dart';

/// The platform the store plugin talks to. Creating [InAppPurchase.instance]
/// registers the App Store or Google Play implementation (on Android this
/// also opens the billing connection), so it only runs in a store build, on
/// first use.
///
/// iOS: `in_app_purchase_storekit` 0.4.x uses StoreKit 2 by default on every
/// device that supports it (iOS 15+) and StoreKit 1 below that. Its old
/// `enableStoreKit2()` switch is deprecated and only sets that default, so
/// it isn't called here.
InAppPurchasePlatform defaultStorePlatform() {
  InAppPurchase.instance;
  return InAppPurchasePlatform.instance;
}

/// Tests replace the store with a fake here.
final storePlatformProvider = Provider<InAppPurchasePlatform Function()>(
  (ref) => defaultStorePlatform,
);

/// Checks purchases before they unlock Plus (#653): App Store purchases
/// only when StoreKit verified them, Google Play purchases by their
/// signature against the Play licence key.
final purchaseVerifierProvider = Provider<PurchaseVerifier>(
  (ref) => StorePurchaseVerifier(),
);

/// Where the last verified store answer is kept (#651): Keychain /
/// Keystore, this device only, never in a backup.
final entitlementCacheProvider = Provider<EntitlementCache>(
  (ref) => SecureEntitlementCache(),
);

/// The clock billing reads (expiry, offline grace, the 12-hour check).
/// Tests move it.
final billingClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// A stand-in verifier for debug and profile builds until #653 lands.
///
/// It accepts any purchase of a Plus product without checking it, so it must
/// never decide anything in a release build: there it returns null for
/// everything (fails closed), which unlocks nothing and acknowledges nothing.
/// A release store build therefore needs #653's verifier in
/// [purchaseVerifierProvider] before it can sell anything.
class DebugPassThroughVerifier implements PurchaseVerifier {
  const DebugPassThroughVerifier({this.releaseMode = kReleaseMode});

  /// Only tests change this, to prove the release behaviour.
  final bool releaseMode;

  @override
  Future<VerifiedPurchase?> verify(PurchaseDetails purchase) async {
    if (releaseMode) return null;
    if (!PlusProducts.all.contains(purchase.productID)) return null;
    final millis = int.tryParse(purchase.transactionDate ?? '');
    return VerifiedPurchase(
      productId: purchase.productID,
      source: purchase.verificationData.source == 'google_play'
          ? EntitlementSource.play
          : EntitlementSource.appStore,
      purchasedAt: millis == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(millis),
    );
  }
}

/// Builds what the plugin needs for a purchase, per store.
///
/// Google Play lists one [GooglePlayProductDetails] per offer of a
/// subscription and needs the chosen offer's token, plus a
/// [ChangeSubscriptionParam] when the person switches between monthly and
/// yearly (without it Play would sell a second subscription next to the
/// first). The App Store needs neither: StoreKit applies the introductory
/// offer when the person is eligible and handles monthly/yearly switching
/// inside the subscription group.
///
/// Anything that isn't a Google Play type (the App Store, the test fake) gets
/// a plain [PurchaseParam], so this needs no platform check. Not testable
/// without Play itself: that Play accepts the offer token and replacement
/// mode, and how it reports the replaced purchase. The parameters built here
/// are unit tested with real Play types.
class StorePurchaseAdapter {
  const StorePurchaseAdapter();

  /// The entry to show on the paywall: on Play the base plan (the entry with
  /// no offer id), so the price is never a trial's "Free" first phase.
  ProductDetails forDisplay(List<ProductDetails> entries) {
    for (final p in entries) {
      if (p is GooglePlayProductDetails) {
        final offer = _offer(p);
        if (offer != null && offer.offerId == null) return p;
      }
    }
    return entries.first;
  }

  /// The entry to buy: on Play the free-trial offer when the store lists one
  /// (Play only lists offers the person is eligible for), otherwise the base
  /// plan. Elsewhere there is only one entry.
  ProductDetails forPurchase(List<ProductDetails> entries) {
    for (final p in entries) {
      if (p is! GooglePlayProductDetails) continue;
      final phases = _offer(p)?.pricingPhases ?? const [];
      if (phases.any((ph) => ph.priceAmountMicros == 0)) return p;
    }
    return forDisplay(entries);
  }

  /// The purchase parameters for [product]. [current] is the store's record
  /// of the plan the person holds now, if any.
  PurchaseParam param(ProductDetails product, {PurchaseDetails? current}) {
    if (product is! GooglePlayProductDetails) {
      return PurchaseParam(productDetails: product);
    }
    ChangeSubscriptionParam? change;
    if (current is GooglePlayPurchaseDetails &&
        current.productID != product.id &&
        PlusProducts.all.contains(current.productID)) {
      change = ChangeSubscriptionParam(
        oldPurchaseDetails: current,
        // Monthly to yearly starts now and credits the unused part of the
        // month; yearly to monthly waits for the paid year to end, so
        // nobody loses time they paid for.
        replacementMode: product.id == PlusProducts.yearly
            ? ReplacementMode.withTimeProration
            : ReplacementMode.deferred,
      );
    }
    return GooglePlayPurchaseParam(
      productDetails: product,
      offerToken: product.offerToken,
      changeSubscriptionParam: change,
    );
  }

  static SubscriptionOfferDetailsWrapper? _offer(GooglePlayProductDetails p) {
    final i = p.subscriptionIndex;
    final offers = p.productDetails.subscriptionOfferDetails;
    if (i == null || offers == null || i >= offers.length) return null;
    return offers[i];
  }
}

/// Plus sold through the App Store and Google Play (#648, #650, #654).
///
/// Only built when the build was made with `PULSE_BILLING=store`
/// ([entitlementServiceProvider]). Nothing touches the store until the first
/// call (load, offers, purchase, restore), so constructing this has no side
/// effects.
///
/// Purchases reach the app on the store's purchase stream, not as the return
/// value of a buy call. The stream also re-delivers purchases that finished
/// while the app was closed (Ask to Buy, a slow card, a Play pending payment,
/// an app killed mid-purchase). Each purchase is verified before it unlocks
/// anything, and each verified purchase the store marks as pending
/// completion is completed exactly once (Android: acknowledged, which Google
/// requires within 3 days or it refunds; iOS: the transaction is finished).
///
/// Billing never touches app data: this service has no access to the
/// database, and an expiry or a refund only changes the plan.
class StoreEntitlementService implements EntitlementService {
  StoreEntitlementService({
    InAppPurchasePlatform Function()? platform,
    PurchaseVerifier? verifier,
    EntitlementCache? cache,
    DateTime Function()? now,
    this.adapter = const StorePurchaseAdapter(),
    this.purchaseTimeout = const Duration(minutes: 10),
    this.restoreQuietPeriod = const Duration(seconds: 3),
    this.staleAfter = const Duration(hours: 12),
  }) : _platformOf = platform ?? defaultStorePlatform,
       verifier = verifier ?? const DebugPassThroughVerifier(),
       cache = cache ?? MemoryEntitlementCache(),
       _now = now ?? DateTime.now;

  final InAppPurchasePlatform Function() _platformOf;
  InAppPurchasePlatform? _platform;
  InAppPurchasePlatform get _store => _platform ??= _platformOf();

  final PurchaseVerifier verifier;
  final EntitlementCache cache;
  final StorePurchaseAdapter adapter;
  final DateTime Function() _now;

  /// How long [purchase] waits for the store's answer before reporting
  /// [PurchasePending]; the result still arrives later through [changes].
  final Duration purchaseTimeout;

  /// After a restore call returns, how long to wait for the restored
  /// purchases to arrive on the stream.
  final Duration restoreQuietPeriod;

  /// [refreshIfStale] asks the store again only after this long.
  final Duration staleAfter;

  final _changes = StreamController<Entitlement>.broadcast();
  StreamSubscription<List<PurchaseDetails>>? _sub;
  bool _disposed = false;

  /// Store products to show, and to buy, by id (from the last [offers]).
  final Map<String, ProductDetails> _display = {};
  final Map<String, ProductDetails> _buyable = {};

  Entitlement _current = const Entitlement.free();
  SubscriptionStatus _status = SubscriptionStatus.none;

  /// The store's own record of the plan held now (for Play plan switches).
  PurchaseDetails? _currentRaw;

  _InFlight? _inFlight;
  _RestoreRound? _round;
  Future<void> _queue = Future.value();
  DateTime? _lastCheckAt;
  final Set<String> _completed = {};
  final Set<String> _completing = {};
  final Set<String> _pending = {};

  @override
  Stream<Entitlement> get changes => _changes.stream;

  /// The plan as this service last worked it out.
  Entitlement get current => _current;

  /// Where the subscription stands (#654), for the paywall and Settings.
  SubscriptionStatus get status => _status;

  /// A purchase is waiting for approval or payment (Ask to Buy, a Play
  /// pending payment). Nothing is unlocked until the store confirms it.
  bool get hasPendingPurchase => _pending.isNotEmpty;

  /// When the store last answered (a stream event or a restore round).
  DateTime? get lastCheckAt => _lastCheckAt;

  // ---------------------------------------------------------------------
  // EntitlementService

  /// The cached plan, at once; then the store is asked again in the
  /// background ([refresh]) so a reinstall, a new phone, a renewal or an
  /// expiry is picked up.
  @override
  Future<Entitlement> load() async {
    _listen();
    final cached = await cache.read();
    var e = const Entitlement.free();
    if (cached != null) {
      final fromCache = entitlementOfCache(cached, _now());
      if (fromCache != null) {
        e = fromCache;
      } else {
        _cacheOp(cache.clear);
        await _cacheQueue;
      }
    }
    // A store event may have settled the plan while the cache was read;
    // that answer is newer than the cache.
    if (_lastCheckAt == null) _set(e, emit: false);
    unawaited(refresh());
    return _current;
  }

  @override
  Future<List<PlusOffer>> offers() async {
    _listen();
    if (!await _store.isAvailable()) return const [];
    final res = await _store.queryProductDetails(PlusProducts.all);
    final byId = <String, List<ProductDetails>>{};
    for (final p in res.productDetails) {
      (byId[p.id] ??= []).add(p);
    }
    _display.clear();
    _buyable.clear();
    for (final MapEntry(:key, :value) in byId.entries) {
      _display[key] = adapter.forDisplay(value);
      _buyable[key] = adapter.forPurchase(value);
    }
    return [
      for (final id in PlusProducts.ordered)
        if (_display[id] case final p?)
          PlusOffer(
            id,
            PlusProducts.title(id),
            null,
            PlusProducts.period(id),
            priceLabel: p.price,
            rawPrice: p.rawPrice,
            currencyCode: p.currencyCode,
          ),
    ];
  }

  /// Buys [offer] and returns once the store reports the outcome.
  ///
  /// Throws [PurchaseCancelled] (the person closed the sheet),
  /// [PurchasePending] (waiting for approval or payment; Plus unlocks later
  /// through [changes]) or [PurchaseFailed] (plain words). One purchase at a
  /// time: a second call for the same plan while one runs joins it instead
  /// of opening the store again; a call for the other plan is refused.
  @override
  Future<Entitlement> purchase(PlusOffer offer) {
    final running = _inFlight;
    if (running != null) {
      if (running.productId == offer.id) return running.result;
      return Future.error(
        const PurchaseFailed('A purchase is already in progress.'),
      );
    }
    late final _InFlight flight;
    flight = _InFlight(offer.id, purchaseTimeout, () {
      if (identical(_inFlight, flight)) _inFlight = null;
    });
    _inFlight = flight;
    unawaited(_startPurchase(flight));
    return flight.result;
  }

  Future<void> _startPurchase(_InFlight flight) async {
    const couldNotStart = PurchaseFailed(
      "The store couldn't start the purchase. Please try again.",
    );
    try {
      _listen();
      if (!_buyable.containsKey(flight.productId)) await offers();
      final product = _buyable[flight.productId];
      if (product == null) {
        _finish(
          flight,
          error: const PurchaseFailed("This plan isn't available right now."),
        );
        return;
      }
      final started = await _store.buyNonConsumable(
        purchaseParam: adapter.param(product, current: _currentRaw),
      );
      if (started || flight.done) return;
      // Play refuses to start when the account already owns the plan
      // (ITEM_ALREADY_OWNED): treat it as a restore.
      final e = await _restoreRound();
      if (e.isPlus) {
        _finish(flight, value: e);
      } else {
        _finish(flight, error: couldNotStart);
      }
    } catch (e) {
      debugPrint('Billing: purchase could not start: $e');
      _finish(flight, error: couldNotStart);
    }
  }

  /// The Restore purchases button: asks the store what this account owns.
  /// When the store can't be reached the plan stays as it is (the cache is
  /// kept); when it answers with nothing active the plan is free.
  @override
  Future<Entitlement> restore() => _restoreRound();

  /// The store owns cancelling (the person cancels in App Store or Google
  /// Play settings); this only reads the plan again.
  @override
  Future<Entitlement> cancel() => refresh();

  /// Asks the store again what this account owns. Runs on start (from
  /// [load]), on resume after [staleAfter] ([refreshIfStale]) and from
  /// [cancel]. Awaitable, so tests can wait for it.
  Future<Entitlement> refresh() => _restoreRound();

  /// [refresh] when the store hasn't answered for more than [staleAfter]
  /// (the app came back after a long time). There is no background polling.
  Future<Entitlement> refreshIfStale() async {
    final last = _lastCheckAt;
    if (last != null && _now().difference(last) <= staleAfter) return _current;
    return refresh();
  }

  /// Waits for any running refresh and queued store events (tests).
  Future<void> settled() async {
    while (true) {
      final round = _round;
      final queue = _queue;
      if (round != null) await round.done.future;
      await queue;
      await _cacheQueue;
      if (_round == null && identical(queue, _queue)) return;
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    final flight = _inFlight;
    if (flight != null) _finish(flight, error: const PurchasePending());
    await _sub?.cancel();
    _sub = null;
    await _changes.close();
  }

  // ---------------------------------------------------------------------
  // Store stream

  void _listen() {
    if (_sub != null || _disposed) return;
    _sub = _store.purchaseStream.listen(
      (batch) {
        _round?.sawBatch();
        _queue = _queue.then((_) => _handle(batch)).catchError((Object e) {
          debugPrint('Billing: purchase update failed: $e');
        });
      },
      onError: (Object e) => debugPrint('Billing: purchase stream error: $e'),
      onDone: () => _sub = null,
    );
  }

  Future<void> _handle(List<PurchaseDetails> batch) async {
    _lastCheckAt = _now();
    for (final p in batch) {
      if (!PlusProducts.all.contains(p.productID)) continue;
      switch (p.status) {
        case PurchaseStatus.pending:
          _pending.add(p.productID);
          _finishFor(p.productID, error: const PurchasePending());
        case PurchaseStatus.canceled:
          _pending.remove(p.productID);
          await _complete(p);
          _finishFor(p.productID, error: const PurchaseCancelled());
        case PurchaseStatus.error:
          _pending.remove(p.productID);
          await _complete(p);
          final flight = _inFlight;
          if (_alreadyOwned(p) && flight?.productId == p.productID) {
            // Settled by the restore that follows. Not awaited here: the
            // restore's own events come through this same queue.
            unawaited(
              _restoreRound().then((e) {
                if (e.isPlus) {
                  _finish(flight!, value: e);
                } else {
                  _finish(flight!, error: PurchaseFailed(_errorText(p)));
                }
              }),
            );
          } else {
            _finishFor(p.productID, error: PurchaseFailed(_errorText(p)));
          }
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _verified(p);
      }
    }
  }

  Future<void> _verified(PurchaseDetails p) async {
    VerifiedPurchase? v;
    try {
      v = await verifier.verify(p);
    } catch (e) {
      debugPrint('Billing: verification failed: $e');
    }
    if (v == null) {
      // Can't be trusted: nothing unlocks and the purchase is left
      // unfinished, so the store refunds it rather than Pulse keeping money
      // for something it didn't deliver.
      _finishFor(
        p.productID,
        error: const PurchaseFailed(
          "We couldn't confirm this purchase with the store. If you were "
          'charged, tap Restore purchases.',
        ),
      );
      return;
    }
    _pending.remove(p.productID);
    final round = _round;
    final fresh = p.status == PurchaseStatus.purchased;
    if (round != null && !fresh) {
      // A restore round settles the plan from the whole answer at its end.
      round.verified.add((v, p));
    } else {
      _apply(v, p, fresh: fresh);
      round?.verified.add((v, p));
    }
    await _complete(p);
    if (_inFlight?.productId == p.productID) {
      final e = entitlementOfPurchase(v, _now());
      if (e.isPlus) {
        _finishFor(p.productID, value: _current.isPlus ? _current : e);
      } else {
        _finishFor(
          p.productID,
          error: const PurchaseFailed(
            'The store says this plan is no longer active.',
          ),
        );
      }
    }
  }

  /// Follows one checked purchase outside a restore round.
  ///
  /// A new purchase always wins (it is the person's latest choice, a
  /// monthly/yearly switch included). A re-delivered or renewed one wins
  /// when there's no Plus now, it is the same plan, or it runs longer. An
  /// ended or refunded one only takes Plus away when it is the plan held
  /// now, so a refund of an old plan after a switch changes nothing.
  void _apply(VerifiedPurchase v, PurchaseDetails raw, {required bool fresh}) {
    final now = _now();
    final status = statusOfPurchase(v, now);
    final samePlan = _current.offerId == v.productId;
    if (status.isPlus) {
      if (fresh || !_current.isPlus || samePlan || _runsLonger(v)) {
        _adopt(v, raw, status, entitlementOfPurchase(v, now));
      }
    } else if (!_current.isPlus || samePlan) {
      _dropToFree(status);
    }
  }

  bool _runsLonger(VerifiedPurchase v) {
    final mine = _current.expiresAt;
    final theirs = v.expiresAt;
    if (theirs == null) return false;
    return mine == null || theirs.isAfter(mine);
  }

  void _adopt(
    VerifiedPurchase v,
    PurchaseDetails raw,
    SubscriptionStatus status,
    Entitlement e,
  ) {
    _currentRaw = raw;
    _status = status;
    final value = CachedEntitlement(
      productId: v.productId,
      source: v.source,
      lastVerifiedAt: _now(),
      expiresAt: v.expiresAt,
      willRenew: v.willRenew,
      inTrial: v.inTrial,
      inGracePeriod: v.inGracePeriod,
    );
    _cacheOp(() => cache.write(value));
    _set(e);
  }

  /// Back to free. Only the plan changes: nothing the person imported,
  /// categorised or read is touched (billing can't reach the database).
  void _dropToFree(SubscriptionStatus status) {
    _currentRaw = null;
    _status = status.isPlus ? SubscriptionStatus.none : status;
    _cacheOp(cache.clear);
    _set(const Entitlement.free());
  }

  /// Cache writes and clears run one after another, in order, so a quick
  /// "Plus then free" can never land as "free then Plus".
  void _cacheOp(Future<void> Function() op) {
    _cacheQueue = _cacheQueue.then((_) => op()).catchError((Object e) {
      debugPrint('Billing: entitlement cache failed: $e');
    });
  }

  Future<void> _cacheQueue = Future.value();

  /// Completes [p] once, when the store marks it pending completion. A
  /// failed completion is retried when the store delivers it again.
  Future<void> _complete(PurchaseDetails p) async {
    if (!p.pendingCompletePurchase) return;
    final key = _key(p);
    if (_completed.contains(key) || !_completing.add(key)) return;
    try {
      await _store.completePurchase(p);
      _completed.add(key);
    } catch (e) {
      debugPrint('Billing: completing a purchase failed: $e');
    } finally {
      _completing.remove(key);
    }
  }

  static String _key(PurchaseDetails p) =>
      p.purchaseID ??
      '${p.productID}@${p.transactionDate}@'
          '${p.verificationData.serverVerificationData}';

  static bool _alreadyOwned(PurchaseDetails p) {
    final text = '${p.error?.code} ${p.error?.message} ${p.error?.details}'
        .toLowerCase();
    return text.contains('itemalreadyowned') ||
        text.contains('item_already_owned') ||
        text.contains('already owned');
  }

  static String _errorText(PurchaseDetails p) {
    final text = '${p.error?.message} ${p.error?.details}'.toLowerCase();
    if (text.contains('network') || text.contains('serviceunavailable')) {
      return "Couldn't reach the store. Check your connection and try again.";
    }
    return "The purchase didn't go through. You can try again.";
  }

  // ---------------------------------------------------------------------
  // Restore rounds

  /// Asks the store for everything this account owns and settles the plan
  /// from the answer. Concurrent calls join the running round.
  Future<Entitlement> _restoreRound() {
    final running = _round;
    if (running != null) return running.done.future;
    final round = _RestoreRound();
    _round = round;
    unawaited(_runRound(round));
    return round.done.future;
  }

  Future<void> _runRound(_RestoreRound round) async {
    var answered = false;
    try {
      _listen();
      await _store.restorePurchases();
      answered = true;
    } catch (e) {
      debugPrint('Billing: restore failed: $e');
    }
    try {
      if (answered && !round.gotBatch.isCompleted) {
        // Both plugins send the restored list on the stream (Play sends an
        // empty list when nothing is owned); give it a moment to arrive.
        await round.gotBatch.future.timeout(
          restoreQuietPeriod,
          onTimeout: () {},
        );
      }
      // Let every queued event (and its verification) finish.
      Future<void> q;
      do {
        q = _queue;
        await q;
      } while (!identical(q, _queue));
      if (answered) _finishRound(round);
    } finally {
      _round = null;
      if (!round.done.isCompleted) round.done.complete(_current);
    }
  }

  /// The store answered, so its list is the truth. The longest-running
  /// active plan wins (even a different one: the person may have switched
  /// on another phone); nothing active means free.
  void _finishRound(_RestoreRound round) {
    final now = _now();
    _lastCheckAt = now;
    (VerifiedPurchase, PurchaseDetails)? best;
    SubscriptionStatus? ended;
    for (final item in round.verified) {
      final status = statusOfPurchase(item.$1, now);
      if (!status.isPlus) {
        ended = status;
      } else if (best == null || _longer(item.$1, best.$1)) {
        best = item;
      }
    }
    if (best case (final v, final raw)) {
      _adopt(v, raw, statusOfPurchase(v, now), entitlementOfPurchase(v, now));
    } else {
      _dropToFree(ended ?? SubscriptionStatus.none);
    }
  }

  /// [a] runs longer than [b]. No end date (a verifier that can't read one)
  /// counts as the longest.
  static bool _longer(VerifiedPurchase a, VerifiedPurchase b) {
    final ae = a.expiresAt, be = b.expiresAt;
    if (ae == null) return be != null;
    if (be == null) return false;
    return ae.isAfter(be);
  }

  // ---------------------------------------------------------------------

  void _set(Entitlement e, {bool emit = true}) {
    if (!emit) {
      _current = e;
      _status = statusOfEntitlement(e);
      return;
    }
    if (_same(_current, e)) return;
    _current = e;
    if (!_changes.isClosed) _changes.add(e);
  }

  static bool _same(Entitlement a, Entitlement b) =>
      a.plan == b.plan &&
      a.offerId == b.offerId &&
      a.source == b.source &&
      a.expiresAt == b.expiresAt &&
      a.willRenew == b.willRenew &&
      a.inTrial == b.inTrial &&
      a.inGracePeriod == b.inGracePeriod &&
      a.mock == b.mock;

  void _finishFor(String productId, {Entitlement? value, Object? error}) {
    final flight = _inFlight;
    if (flight == null || flight.productId != productId) return;
    _finish(flight, value: value, error: error);
  }

  void _finish(_InFlight flight, {Entitlement? value, Object? error}) {
    if (identical(_inFlight, flight)) _inFlight = null;
    flight.finish(value: value, error: error);
  }
}

/// The one purchase that may run at a time.
class _InFlight {
  _InFlight(this.productId, Duration timeout, void Function() onTimeout) {
    result = _completer.future.timeout(
      timeout,
      onTimeout: () {
        onTimeout();
        throw const PurchasePending();
      },
    );
  }

  final String productId;
  final _completer = Completer<Entitlement>();
  late final Future<Entitlement> result;

  bool get done => _completer.isCompleted;

  void finish({Entitlement? value, Object? error}) {
    if (_completer.isCompleted) return;
    if (error != null) {
      _completer.completeError(error);
    } else {
      _completer.complete(value ?? const Entitlement.free());
    }
  }
}

/// One "what does this account own?" question to the store.
class _RestoreRound {
  final done = Completer<Entitlement>();
  final gotBatch = Completer<void>();
  final List<(VerifiedPurchase, PurchaseDetails)> verified = [];

  void sawBatch() {
    if (!gotBatch.isCompleted) gotBatch.complete();
  }
}
