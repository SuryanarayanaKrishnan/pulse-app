import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../billing/billing_config.dart';
import '../billing/store_entitlement_service.dart';

import 'mail_access.dart';

/// What the user is on. Two plans only; everything else derives from this.
enum Plan { free, plus }

/// Things behind Plus. Add a value here and gate with [PlusFeatureAccess].
enum PlusFeature {
  /// Niche card intel: rare combos, time-bound caveats, offer changes.
  nicheIntel('Niche card intel'),

  /// Every LLM-powered feature (summaries, explanations). Core budgeting and
  /// card advice run on rules and on-device logic and never need this.
  aiSummaries('AI summaries'),

  /// The on-device assistant that can act in the app (move a transaction,
  /// add a category, teach a bank message format). Always asks first.
  assistant('Assistant'),

  /// Gmail older than the free first scan's 30 days, and the one-time
  /// back-fill after upgrading (#576).
  mailFullHistory('Your full email history'),

  /// Receipts and invoices from any shop, not only bank and card alerts.
  mailAnySender('Reading receipts from any shop'),

  /// Statement PDFs from email, opened with the saved passwords.
  mailStatements('Importing statements from email'),

  /// Reading more than one Gmail.
  secondMailbox('A second Gmail'),

  /// Renewal and policy reminders read from email.
  mailReminders('Reading renewals and policies from email');

  const PlusFeature(this.label);
  final String label;
}

class PlusOffer {
  const PlusOffer(
    this.id,
    this.title,
    this.priceAed,
    this.period, {
    this.note,
    this.priceLabel,
    this.rawPrice,
    this.currencyCode,
  });
  final String id;
  final String title;

  /// The beta's placeholder price. Null for store offers, which show
  /// [priceLabel], the store's own localised price, so no screen can ever
  /// print a made-up "AED 0" for one.
  final int? priceAed;
  final String period;
  final String? note;

  /// The price exactly as the store formats it ("AED 149.00", "₹999").
  /// Null for the beta's placeholder offers.
  final String? priceLabel;

  /// The store's numeric price, for per-month lines. Never typed in.
  final double? rawPrice;
  final String? currencyCode;

  /// True when this offer came from the App Store or Google Play.
  bool get fromStore => priceLabel != null;
}

/// Placeholder pricing for the friends-and-family beta. Nobody is charged.
const plusOffers = [
  PlusOffer('plus-monthly', 'Monthly', 19, 'month'),
  PlusOffer('plus-yearly', 'Yearly', 149, 'year', note: 'Two months free'),
];

/// Where an [Entitlement] came from.
enum EntitlementSource { mock, appStore, play }

class Entitlement {
  const Entitlement(
    this.plan, {
    this.offerId,
    this.since,
    this.mock = true,
    this.source = EntitlementSource.mock,
    this.expiresAt,
    this.willRenew = false,
    this.inTrial = false,
    this.inGracePeriod = false,
  });
  const Entitlement.free() : this(Plan.free);

  final Plan plan;

  /// The offer (beta) or store product id the plan was bought with.
  final String? offerId;
  final DateTime? since;

  /// True while billing is the beta stand-in. Real billing returns false.
  final bool mock;

  final EntitlementSource source;

  /// When the current paid period ends. Null for the beta and for free.
  final DateTime? expiresAt;

  /// The store will renew at [expiresAt] (false once the person cancels).
  final bool willRenew;

  /// Inside an introductory free trial.
  final bool inTrial;

  /// The store could not take the renewal payment and is retrying; Plus
  /// stays on meanwhile.
  final bool inGracePeriod;

  bool get isPlus => plan == Plan.plus;
  bool allows(PlusFeature f) => isPlus;
}

/// The one seam between the app and billing. The beta uses
/// [MockEntitlementService]; real billing implements this interface (store
/// purchase, receipt check, restore) and is swapped in via
/// [entitlementServiceProvider]. Nothing else in the app talks to billing.
abstract class EntitlementService {
  Future<Entitlement> load();

  /// Completes a purchase of [offer]. Throws on failure or cancellation.
  Future<Entitlement> purchase(PlusOffer offer);

  /// Ends Plus (cancel or refund). Store billing can't cancel from inside
  /// the app (the person does that in the store), so it just reloads.
  Future<Entitlement> cancel();

  /// Asks the store again for what this account owns (the Restore
  /// purchases button, a reinstall, a new phone).
  Future<Entitlement> restore();

  /// The offers to show on the paywall, in display order.
  Future<List<PlusOffer>> offers();

  /// Plan changes that happen outside a call: a purchase that finishes
  /// later, a renewal, an expiry.
  Stream<Entitlement> get changes;
}

/// Beta billing: no payment, no SDK. A purchase just stores a flag on the phone.
class MockEntitlementService implements EntitlementService {
  MockEntitlementService({this.delay = const Duration(milliseconds: 1400)});
  final Duration delay;

  static const _plan = 'entitlement_plan';
  static const _offer = 'entitlement_offer';
  static const _since = 'entitlement_since';

  @override
  Future<Entitlement> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getString(_plan) != Plan.plus.name) return const Entitlement.free();
      return Entitlement(
        Plan.plus,
        offerId: p.getString(_offer),
        since: DateTime.tryParse(p.getString(_since) ?? ''),
      );
    } catch (_) {
      return const Entitlement.free();
    }
  }

  @override
  Future<Entitlement> purchase(PlusOffer offer) async {
    await Future<void>.delayed(delay); // feels like a real checkout
    final now = DateTime.now();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_plan, Plan.plus.name);
      await p.setString(_offer, offer.id);
      await p.setString(_since, now.toIso8601String());
    } catch (_) {}
    return Entitlement(Plan.plus, offerId: offer.id, since: now);
  }

  @override
  Future<Entitlement> cancel() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_plan);
      await p.remove(_offer);
      await p.remove(_since);
    } catch (_) {}
    return const Entitlement.free();
  }

  @override
  Future<Entitlement> restore() => load();

  @override
  Future<List<PlusOffer>> offers() async => plusOffers;

  @override
  Stream<Entitlement> get changes => const Stream.empty();
}

/// Billing for this build. Off (the default) is [MockEntitlementService],
/// exactly as the friends-and-family beta behaves; a build made with
/// `--dart-define=PULSE_BILLING=store` sells Plus through the App Store and
/// Google Play (#648). The store plugin is never touched in the beta.
final entitlementServiceProvider = Provider<EntitlementService>((ref) {
  switch (ref.watch(billingModeProvider)) {
    case BillingMode.mock:
      return MockEntitlementService();
    case BillingMode.store:
      final s = StoreEntitlementService(
        platform: ref.watch(storePlatformProvider),
        verifier: ref.watch(purchaseVerifierProvider),
        cache: ref.watch(entitlementCacheProvider),
        now: ref.watch(billingClockProvider),
      );
      ref.onDispose(s.dispose);
      return s;
  }
});

class EntitlementController extends Notifier<Entitlement> {
  @override
  Entitlement build() {
    // Code outside the widget tree (the emailed statement pull) reads the
    // plan from [MailGate]; every change of plan reaches it here.
    listenSelf((_, next) => MailGate.current = MailAccess.of(next));
    MailGate.current = MailAccess.free;
    _hasLoaded = false;
    final service = ref.watch(entitlementServiceProvider);
    // A purchase that finishes later, a renewal or an expiry (store
    // billing). The beta's stream is empty.
    final sub = service.changes.listen((e) {
      _changedWhileLoading = true;
      if (ref.mounted) state = e;
    });
    ref.onDispose(sub.cancel);
    _changedWhileLoading = false;
    if (service is StoreEntitlementService) _watchResume(service);
    _loaded = _load();
    return const Entitlement.free();
  }

  /// Store billing asks the store again when the app comes back after more
  /// than 12 hours (#654). Start-up and every purchase-stream event are
  /// covered by the service itself; there is no background polling.
  void _watchResume(StoreEntitlementService service) {
    final AppLifecycleListener listener;
    try {
      listener = AppLifecycleListener(
        onResume: () => unawaited(service.refreshIfStale()),
      );
    } on FlutterError {
      return; // No widgets binding (a plain Dart test): nothing resumes.
    }
    ref.onDispose(listener.dispose);
  }

  /// A store answer arrived while the saved plan was loading; it is newer
  /// than what [EntitlementService.load] read.
  bool _changedWhileLoading = false;

  Future<void> _loaded = Future.value();

  /// The saved plan, once it has loaded. Work that must not read less than
  /// the person paid for (a background mail read) awaits this first.
  Future<Entitlement> loaded() async {
    await _loaded;
    return state;
  }

  /// True once the saved plan has loaded: a change of plan after this is
  /// the person's own (a purchase or a cancel), not the app starting up.
  bool get hasLoaded => _hasLoaded;
  bool _hasLoaded = false;

  Future<void> _load() async {
    final e = await ref.read(entitlementServiceProvider).load();
    if (ref.mounted && !_changedWhileLoading) state = e;
    _hasLoaded = true;
  }

  /// Buys [offer]. Store billing throws `PurchaseCancelled`,
  /// `PurchasePending` or `PurchaseFailed` (`billing_contracts.dart`) and
  /// leaves the plan as it was, so the paywall can show the right state; a
  /// pending purchase that goes through later arrives through `changes`.
  /// The beta's checkout never throws these.
  Future<void> purchase(PlusOffer offer) async {
    state = await ref.read(entitlementServiceProvider).purchase(offer);
  }

  Future<void> cancel() async {
    state = await ref.read(entitlementServiceProvider).cancel();
  }

  /// The Restore purchases button: asks the store what this account owns.
  Future<void> restore() async {
    state = await ref.read(entitlementServiceProvider).restore();
  }
}

/// The paywall's offers: the beta's placeholders, or the store's products
/// with the store's own prices when store billing is on.
final plusOffersProvider = FutureProvider<List<PlusOffer>>(
  (ref) => ref.watch(entitlementServiceProvider).offers(),
);

final entitlementProvider =
    NotifierProvider<EntitlementController, Entitlement>(
      EntitlementController.new,
    );

/// `ref.watch(canUseProvider(PlusFeature.aiSummaries))` gates a feature.
/// LLM calls must check this before they run, not only before they render.
final canUseProvider = Provider.family<bool, PlusFeature>(
  (ref, f) => ref.watch(entitlementProvider).allows(f),
);
