import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  const PlusOffer(this.id, this.title, this.priceAed, this.period, {this.note});
  final String id;
  final String title;
  final int priceAed;
  final String period;
  final String? note;
}

/// Placeholder pricing for the friends-and-family beta. Nobody is charged.
const plusOffers = [
  PlusOffer('plus-monthly', 'Monthly', 19, 'month'),
  PlusOffer('plus-yearly', 'Yearly', 149, 'year'),
];

/// What a year of [yearly] saves over twelve months of [monthly], in whole
/// dirhams. Always worked out from the prices, never typed in: "Two months
/// free" was wrong (#730). Null when there is no saving.
int? yearlySavingAed(PlusOffer yearly, PlusOffer monthly) {
  final saving = 12 * monthly.priceAed - yearly.priceAed;
  return saving > 0 ? saving : null;
}

class Entitlement {
  const Entitlement(this.plan, {this.offerId, this.since, this.mock = true});
  const Entitlement.free() : this(Plan.free);

  final Plan plan;
  final String? offerId;
  final DateTime? since;

  /// True while billing is the beta stand-in. Real billing returns false.
  final bool mock;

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

  /// Ends Plus (cancel or refund).
  Future<Entitlement> cancel();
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
}

final entitlementServiceProvider = Provider<EntitlementService>(
  (ref) => MockEntitlementService(),
);

class EntitlementController extends Notifier<Entitlement> {
  @override
  Entitlement build() {
    // Code outside the widget tree (the emailed statement pull) reads the
    // plan from [MailGate]; every change of plan reaches it here.
    listenSelf((_, next) => MailGate.current = MailAccess.of(next));
    MailGate.current = MailAccess.free;
    _hasLoaded = false;
    _loaded = _load();
    return const Entitlement.free();
  }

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
    if (ref.mounted) state = e;
    _hasLoaded = true;
  }

  Future<void> purchase(PlusOffer offer) async {
    state = await ref.read(entitlementServiceProvider).purchase(offer);
  }

  Future<void> cancel() async {
    state = await ref.read(entitlementServiceProvider).cancel();
  }
}

final entitlementProvider =
    NotifierProvider<EntitlementController, Entitlement>(
      EntitlementController.new,
    );

/// `ref.watch(canUseProvider(PlusFeature.aiSummaries))` gates a feature.
/// LLM calls must check this before they run, not only before they render.
final canUseProvider = Provider.family<bool, PlusFeature>(
  (ref, f) => ref.watch(entitlementProvider).allows(f),
);
