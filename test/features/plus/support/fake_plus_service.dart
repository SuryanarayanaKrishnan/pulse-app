import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/billing/billing_config.dart';
import 'package:pulse/core/billing/billing_links.dart';
import 'package:pulse/core/billing/products.dart';
import 'package:pulse/core/entitlement/entitlement.dart';

import '../../../qa/harness.dart';

/// Shared fakes for the Plus paywall tests and goldens (#652).
// ---------------------------------------------------------------------------
// Fakes. Synthetic prices only; nothing here is a real decided price.

PlusOffer storeOffer(
  String id, {
  required String label,
  required double raw,
  required String currency,
  String? note,
}) => PlusOffer(
  id,
  PlusProducts.title(id),
  null,
  PlusProducts.period(id),
  note: note,
  priceLabel: label,
  rawPrice: raw,
  currencyCode: currency,
);

final aedOffers = [
  storeOffer(
    PlusProducts.monthly,
    label: 'AED 19.99',
    raw: 19.99,
    currency: 'AED',
  ),
  storeOffer(
    PlusProducts.yearly,
    label: 'AED 149.00',
    raw: 149,
    currency: 'AED',
  ),
];

final inrOffers = [
  storeOffer(PlusProducts.yearly, label: '₹999.00', raw: 999, currency: 'INR'),
  storeOffer(PlusProducts.monthly, label: '₹129.00', raw: 129, currency: 'INR'),
];

/// A small scriptable [EntitlementService] for the paywall.
class FakePlusService implements EntitlementService {
  FakePlusService({
    List<PlusOffer>? offers,
    this.current = const Entitlement.free(),
  }) : offerList = offers ?? aedOffers;

  Entitlement current;
  List<PlusOffer> offerList;

  /// Thrown by [offers] when set.
  Object? offersError;

  /// When set, [offers] waits on it (the loading state).
  Completer<void>? offersGate;
  int offerCalls = 0;

  /// What [purchase] does: return the new plan or throw an outcome.
  Future<Entitlement> Function(PlusOffer offer)? onPurchase;
  final List<PlusOffer> bought = [];

  /// What [restore] finds (null: the current plan). Thrown when an error.
  Object? restoreResult;
  int restores = 0;

  final _changes = StreamController<Entitlement>.broadcast();

  /// A purchase that finished later, a renewal or an expiry.
  void push(Entitlement e) {
    current = e;
    _changes.add(e);
  }

  @override
  Stream<Entitlement> get changes => _changes.stream;

  @override
  Future<Entitlement> load() async => current;

  @override
  Future<List<PlusOffer>> offers() async {
    offerCalls++;
    final gate = offersGate;
    if (gate != null) await gate.future;
    if (offersError case final e?) throw e;
    return offerList;
  }

  @override
  Future<Entitlement> purchase(PlusOffer offer) async {
    bought.add(offer);
    final f = onPurchase;
    if (f != null) return current = await f(offer);
    return current = plusFrom(offer.id);
  }

  @override
  Future<Entitlement> restore() async {
    restores++;
    final r = restoreResult;
    if (r is Entitlement) return current = r;
    if (r != null) throw r;
    return current;
  }

  @override
  Future<Entitlement> cancel() async => current;
}

Entitlement plusFrom(
  String productId, {
  DateTime? expiresAt,
  bool willRenew = true,
  bool inTrial = false,
  bool inGracePeriod = false,
}) => Entitlement(
  Plan.plus,
  offerId: productId,
  mock: false,
  source: EntitlementSource.appStore,
  expiresAt: expiresAt ?? DateTime(2027, 1, 3, 12),
  willRenew: willRenew,
  inTrial: inTrial,
  inGracePeriod: inGracePeriod,
);

const testLinks = BillingLinks(
  privacy: 'https://example.com/privacy',
  terms: 'https://example.com/terms',
);

class Harness {
  Harness(this.app, this.service, this.opened);
  final QaApp app;
  final FakePlusService service;
  final List<Uri> opened;
  WidgetTester get tester => app.tester;

  Future<void> settle([int frames = 4]) => app.settle(frames);

  /// Every framework error (overflow, layout) since the last call.
  List<String> errors() => app.errors.drain();

  Future<void> tapKey(String key) async {
    final f = find.byKey(Key(key));
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await settle();
  }
}

Future<Harness> launchStore(
  WidgetTester tester, {
  FakePlusService? service,
  String location = '/plus',
  bool dark = false,
  double textScale = 1,
  Size size = const Size(393, 2200),
  BillingLinks links = testLinks,
  BillingMode mode = BillingMode.store,
  List<Override> extra = const [],
}) async {
  final s = service ?? FakePlusService();
  final opened = <Uri>[];
  final app = await launchApp(
    tester,
    data: QaData.empty,
    location: location,
    dark: dark,
    size: size,
    dpr: 1,
    textScale: textScale,
    overrides: [
      billingModeProvider.overrideWithValue(mode),
      entitlementServiceProvider.overrideWithValue(s),
      billingLinksProvider.overrideWithValue(links),
      appPackageNameProvider.overrideWith((ref) async => 'com.example.app'),
      billingLinkOpenerProvider.overrideWithValue((uri) async {
        opened.add(uri);
        return true;
      }),
      ...extra,
    ],
  );
  await app.settle(4);
  return Harness(app, s, opened);
}

/// Runs [body] with the app, and always unmounts and restores the error hook.
Future<void> withStore(
  WidgetTester tester,
  Future<void> Function(Harness h) body, {
  FakePlusService? service,
  String location = '/plus',
  bool dark = false,
  double textScale = 1,
  Size size = const Size(393, 2200),
  BillingLinks links = testLinks,
  BillingMode mode = BillingMode.store,
  List<Override> extra = const [],
}) async {
  final h = await launchStore(
    tester,
    service: service,
    location: location,
    dark: dark,
    textScale: textScale,
    size: size,
    links: links,
    mode: mode,
    extra: extra,
  );
  try {
    await body(h);
    expect(h.errors(), isEmpty, reason: 'framework errors on the paywall');
  } finally {
    h.app.errors.uninstall();
    await shutDown(tester);
  }
}
