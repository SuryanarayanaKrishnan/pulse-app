import '../core/engine/dates.dart';
import '../core/engine/investing.dart';
import '../core/engine/prices.dart';
import '../core/engine/valuation.dart';
import 'local/attachments.dart';
import 'local/investing_store.dart';
import 'local/price_service.dart';
import 'local/reminders.dart';
import 'local/wealth_store.dart';
import 'models.dart';
import 'stock_assets.dart';
import '../core/utils/money.dart';
import 'wealth_models.dart';
import '../core/utils/app_clock.dart';

class JewelleryView {
  const JewelleryView(this.item, this.value);
  final JewelleryItem item;
  final JewelleryValue value;
}

class FundView {
  const FundView(this.holding, this.value);
  final FundHolding holding;
  final FundValue value;
}

/// What an Upcoming line is about. Deposits, bonds and policies come from
/// their own services and are merged in on the Wealth tab (#549).
enum UpcomingKind { document, sip, buy, deposit, bond, policy }

/// One line in the Wealth "upcoming" list.
class UpcomingItem {
  const UpcomingItem({
    required this.kind,
    required this.refId,
    required this.title,
    required this.detail,
    required this.date,
    required this.status,
  });
  final UpcomingKind kind;
  final String refId, title, detail;
  final CalDate date;
  final DueStatus status;
}

/// Everything Wealth does with jewellery, documents and funds, on the phone:
/// storage, local valuation from the cached price book, photos in
/// app-private storage and scheduled reminders. Only price and NAV lookups
/// ever leave the phone (through [PriceService] and [FundLookup]), and they
/// carry no personal data.
class WealthService {
  WealthService({
    required this.store,
    required this.prices,
    required this.fundLookup,
    Reminders? reminders,
    AttachmentStorage? storage,
    this.investing,
    this.discardSources,
    DateTime Function()? clock,
  }) : reminders = reminders ?? const NoopReminders(),
       storage = storage ?? MemoryAttachmentStorage(),
       _clock = clock ?? AppClock.now;

  final WealthStore store;
  final PriceService prices;
  final FundLookup fundLookup;
  final Reminders reminders;
  final AttachmentStorage storage;

  /// Where stock/ETF positions live, so they count in net worth.
  final InvestingStore? investing;

  /// Deletes the picker's temporary copies once they are in [storage]
  /// (usually `deleteTemporaryCopies`, which touches nothing outside the
  /// app's temporary folders).
  final Future<void> Function(Iterable<String> paths)? discardSources;
  final DateTime Function() _clock;

  CalDate get today {
    final n = _clock();
    return toDubaiDate(n);
  }

  Future<PriceBook> book() => prices.current();

  /// [i] valued in [home] (#582): the AED gold quote converted to [home]
  /// per gram, and the purchase price and making charges (kept in AED, as
  /// entered) converted the same way. AED is exactly as before.
  JewelleryValue valueOfJewellery(
    JewelleryItem i,
    PriceBook book, {
    String home = 'AED',
  }) => valueJewelleryItem(
    i,
    book.gold24 ?? 0,
    toHome: home.toUpperCase() == 'AED' ? 1 : book.fxTo('AED', home) ?? 0,
  );

  Future<void> _discard(List<String> sources) async {
    final d = discardSources;
    if (d == null || sources.isEmpty) return;
    try {
      await d(sources);
    } on Object {
      // A temporary copy left behind is cleared by the system later.
    }
  }

  /// [f] valued in [home] (#582). [FundValue.valueAedMinor] and its cost are
  /// then home-currency minor units (AED by default, as before); null when
  /// there is no rate between the fund's currency and [home].
  FundValue valueOfFund(FundHolding f, PriceBook book, {String home = 'AED'}) =>
      valueFund(
        units: f.units,
        nav: f.nav,
        avgCostNav: f.avgCostNav,
        fxToAed: book.fxTo(f.currency, home),
      );

  // ---- jewellery -------------------------------------------------------------

  /// Every piece, valued in [home] (the home currency, #582).
  Future<List<JewelleryView>> jewelleryViews({String home = 'AED'}) async {
    final b = await book();
    return [
      for (final i in await store.jewellery())
        JewelleryView(i, valueOfJewellery(i, b, home: home)),
    ];
  }

  /// Saves the piece. [newPhotoSources] are temporary picker files that get
  /// copied into app-private storage; [removedPhotos] are deleted from it.
  Future<JewelleryItem> saveJewellery(
    JewelleryItem item, {
    List<String> newPhotoSources = const [],
    List<String> removedPhotos = const [],
  }) async {
    final copied = [for (final s in newPhotoSources) await storage.import(s)];
    final kept = [
      for (final p in item.photoPaths)
        if (!removedPhotos.contains(p)) p,
    ];
    final saved = await store.saveJewellery(
      item.copyWith(photoPaths: [...kept, ...copied]),
    );
    await storage.delete(removedPhotos);
    await _discard(newPhotoSources);
    final b = await book();
    final v = valueOfJewellery(saved, b);
    await store.recordValuation(
      'jewellery',
      saved.id,
      today,
      v.valueMinor,
      unitPrice: v.pricePerGram,
    );
    return saved;
  }

  Future<void> deleteJewellery(String id) async {
    final item = (await store.jewellery()).where((e) => e.id == id).firstOrNull;
    await store.deleteJewellery(id);
    if (item != null) await storage.delete(item.photoPaths);
  }

  Future<List<ValuationPoint>> jewelleryHistory(String id) =>
      store.valuationHistory('jewellery', id);

  /// Writes today's valuation of every piece and fund from the current book.
  Future<void> recordValuations() async {
    final b = await book();
    for (final i in await store.jewellery()) {
      final v = valueOfJewellery(i, b);
      await store.recordValuation(
        'jewellery',
        i.id,
        today,
        v.valueMinor,
        unitPrice: v.pricePerGram,
      );
    }
    for (final f in await store.funds()) {
      final v = valueOfFund(f, b);
      if (v.valueAedMinor != null)
        await store.recordValuation(
          'fund',
          f.id,
          today,
          v.valueAedMinor!,
          unitPrice: f.nav,
        );
    }
  }

  // ---- documents -------------------------------------------------------------

  Future<List<WealthDocument>> documents() => store.documents();

  Future<WealthDocument> saveDocument(
    WealthDocument doc, {
    List<String> newFileSources = const [],
    List<String> removedFiles = const [],
  }) async {
    final copied = [for (final s in newFileSources) await storage.import(s)];
    final kept = [
      for (final p in doc.filePaths)
        if (!removedFiles.contains(p)) p,
    ];
    final nid = doc.notificationId ?? notificationIdFor(doc.id);
    final withFiles = WealthDocument(
      id: doc.id,
      title: doc.title,
      category: doc.category,
      notes: doc.notes,
      filePaths: [...kept, ...copied],
      dueOn: doc.dueOn,
      dueKind: doc.dueKind,
      remindDaysBefore: doc.remindDaysBefore,
      notificationId: nid,
      createdAt: doc.createdAt,
    );
    final saved = await store.saveDocument(withFiles);
    await storage.delete(removedFiles);
    await _discard(newFileSources);
    await _schedule(saved);
    return saved;
  }

  Future<void> deleteDocument(String id) async {
    final doc = (await store.documents()).where((e) => e.id == id).firstOrNull;
    await store.deleteDocument(id);
    if (doc != null) {
      await reminders.cancel(doc.notificationId ?? notificationIdFor(doc.id));
      await storage.delete(doc.filePaths);
    }
  }

  Future<void> _schedule(WealthDocument d) async {
    final id = d.notificationId ?? notificationIdFor(d.id);
    await reminders.cancel(id);
    final due = d.dueOn, days = d.remindDaysBefore;
    if (due == null || days == null) return;
    final at = reminderTime(due, days, _clock());
    if (at == null) return;
    final when = days == 0 ? 'today' : 'in $days ${days == 1 ? 'day' : 'days'}';
    await reminders.schedule(
      id: id,
      title: d.title,
      body: '${d.dueLabel} $when (${d.category.label})',
      at: at,
    );
  }

  /// Re-registers every reminder; safe to call on each app open (after a
  /// reboot, a restore or a clock change).
  Future<void> rescheduleReminders() async {
    for (final d in await store.documents()) {
      await _schedule(d);
    }
  }

  /// Asks the OS for notification permission, once the user opts in to a reminder.
  Future<bool> requestReminderPermission() => reminders.requestPermission();

  // ---- funds -------------------------------------------------------------------

  /// Every fund, valued in [home] (the home currency, #582).
  Future<List<FundView>> fundViews({String home = 'AED'}) async {
    final b = await book();
    return [
      for (final f in await store.funds())
        FundView(f, valueOfFund(f, b, home: home)),
    ];
  }

  Future<FundHolding> saveFund(FundHolding f) async {
    final saved = await store.saveFund(f);
    final b = await book();
    final v = valueOfFund(saved, b);
    if (v.valueAedMinor != null)
      await store.recordValuation(
        'fund',
        saved.id,
        today,
        v.valueAedMinor!,
        unitPrice: saved.nav,
      );
    return saved;
  }

  Future<void> deleteFund(String id) => store.deleteFund(id);

  Future<List<FundScheme>> searchFunds(String q) => fundLookup.search(q);

  /// Updates the NAV of every searched (Indian) holding from the backend.
  /// Manual holdings are left alone. Returns how many were updated.
  Future<int> refreshNavs() async {
    if (!fundLookup.available) return 0;
    var n = 0;
    for (final f in await store.funds()) {
      final code = f.schemeCode;
      if (!f.isIndian || code == null) continue;
      try {
        final nav = await fundLookup.latest(code);
        if (nav == null) continue;
        await store.saveFund(
          f.copyWith(
            nav: nav.nav,
            navDate: nav.navDate,
            navSource: 'market',
            navFetchedAt: _clock().toUtc(),
          ),
        );
        n++;
      } on Object {
        // Offline or the source is down: keep the last NAV.
      }
    }
    return n;
  }

  // ---- upcoming ----------------------------------------------------------------

  Future<List<UpcomingItem>> upcoming({int sipWithinDays = 31}) async {
    final t = today;
    final out = <UpcomingItem>[];
    for (final d in await store.documents()) {
      final due = d.dueOn;
      if (due == null) continue;
      out.add(
        UpcomingItem(
          kind: UpcomingKind.document,
          refId: d.id,
          title: d.title,
          detail: '${d.dueLabel} ${dueText(due, t)}',
          date: due,
          status: dueStatus(due, t),
        ),
      );
    }
    for (final f in await store.funds()) {
      if (!f.hasSip) continue;
      final next = nextSipDate(f.sipDay!, t);
      if (next.daysSince(t) > sipWithinDays) continue;
      out.add(
        UpcomingItem(
          kind: UpcomingKind.sip,
          refId: f.id,
          title: f.name,
          detail:
              'SIP ${dueText(next, t)} · ${f.currency} ${_money(f.sipAmountMinor! / 100)}',
          date: next,
          // A regular debit, not something to worry about.
          status: DueStatus.upcoming,
        ),
      );
    }
    // Stock and ETF buys planned by an investing rule. Fund SIPs are already
    // listed above through the fund's own SIP fields.
    for (final r in await investing?.rules() ?? const <InvestRule>[]) {
      if (r.isFund) continue;
      final next = nextDue(r, t);
      if (next == null || next.daysSince(t) > sipWithinDays) continue;
      final amount = '${r.currency} ${_money(r.amountMinor / 100)}';
      out.add(
        UpcomingItem(
          kind: UpcomingKind.buy,
          refId: r.id,
          title: 'Buy ${r.symbol}',
          detail: '$amount ${dueText(next, t)}',
          date: next,
          status: DueStatus.upcoming,
        ),
      );
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  // ---- net worth -----------------------------------------------------------------

  /// Jewellery and funds as net-worth assets, revalued from [book] and
  /// valued in [home] (the home currency, #582). A fund in a currency with no
  /// FX rate is left out and its absence is explained in the note of the
  /// funds' remaining rows rather than guessed.
  Future<List<Asset>> assets({
    PriceBook? priceBook,
    String home = 'AED',
  }) async {
    final b = priceBook ?? await book();
    final code = home.toUpperCase();
    final out = <Asset>[];
    for (final i in await store.jewellery()) {
      final v = valueOfJewellery(i, b, home: code);
      out.add(
        Asset(
          id: 'jewel:${i.id}',
          name: i.name,
          kind: AssetKind.gold,
          value: v.valueMinor / 100,
          addedAt: i.createdAt,
          note:
              '${i.weightGrams.toStringAsFixed(i.weightGrams == i.weightGrams.roundToDouble() ? 0 : 1)} g · ${i.purityLabel}',
        ),
      );
    }
    for (final f in await store.funds()) {
      final v = valueOfFund(f, b, home: code);
      if (v.valueAedMinor == null) continue;
      out.add(
        Asset(
          id: 'fund:${f.id}',
          name: f.name,
          kind: AssetKind.funds,
          value: v.valueAedMinor! / 100,
          addedAt: f.createdAt,
          note:
              '${_units(f.units)} units · NAV ${f.currency} ${f.nav.toStringAsFixed(2)}',
        ),
      );
    }
    if (investing != null) {
      final stocks = stockAssets(await investing!.holdings(), b);
      final toHome = code == 'AED' ? 1.0 : b.fxTo('AED', code);
      for (final a in stocks) {
        // Valued in AED by the stock engine; shown in the home currency.
        if (toHome == null) continue;
        out.add(
          toHome == 1.0
              ? a
              : Asset(
                  id: a.id,
                  name: a.name,
                  kind: a.kind,
                  value: (a.value * 100 * toHome).round() / 100,
                  note: a.note,
                  addedAt: a.addedAt,
                ),
        );
      }
    }
    return out;
  }

  static String _money(double v) => v
      .toStringAsFixed(0)
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

  static String _units(double u) =>
      u == u.roundToDouble() ? u.toStringAsFixed(0) : u.toStringAsFixed(3);
}

/// A piece valued at a 24k price in AED per gram, shown in the home
/// currency at [toHome] home units per AED (1 for AED: exactly as before).
/// The purchase price and making charges are kept in AED and converted too.
JewelleryValue valueJewelleryItem(
  JewelleryItem i,
  double aedPerGram24, {
  double toHome = 1,
}) {
  int? home(int? aed) =>
      aed == null || toHome == 1 ? aed : (aed * toHome).round();
  return valueJewellery(
    weightGrams: i.weightGrams,
    aedPerGram24: toHome == 1 ? aedPerGram24 : aedPerGram24 * toHome,
    karat: i.karat,
    purity: i.purityOverride,
    purchasePriceMinor: home(i.purchasePriceMinor),
    makingChargesMinor: home(i.makingChargesMinor),
  );
}

/// The "Live values" rows for the Wealth screen from a price book. Gold is
/// priced per gram in [home] (the AED quote converted, #582); with an INR
/// home the rate row reads as rupees per dirham.
List<PriceInput> priceInputs(PriceBook b, {String home = 'AED'}) {
  String src(PriceQuote q) =>
      b.origin == PriceOrigin.bundled || q.source == null
      ? 'Demo value'
      : q.source!;
  final code = home.toUpperCase();
  final toHome = code == 'AED' ? 1.0 : b.fxTo('AED', code);
  final out = <PriceInput>[];
  for (final k in const [24, 22]) {
    final q = b.quote('XAU_AED_G_${k}K');
    if (q != null && toHome != null) {
      out.add(
        PriceInput(
          name: 'Gold ${k}K',
          value: code == 'AED'
              ? 'AED ${q.price.toStringAsFixed(2)} / g'
              : '${Money.fmt(q.price * toHome, code)} / g',
          source: src(q),
          updatedAt: q.fetchedAt,
        ),
      );
    }
  }
  if (code != 'AED') {
    // The rate that turns AED holdings into the home currency.
    final q = b.quote('FX_${code}_AED');
    if (q != null && toHome != null) {
      out.add(
        PriceInput(
          name: 'AED / $code',
          value: toHome.toStringAsFixed(2),
          source: src(q),
          updatedAt: q.fetchedAt,
        ),
      );
    }
    return out;
  }
  for (final c in const ['INR']) {
    final q = b.quote('FX_${c}_AED');
    if (q != null) {
      out.add(
        PriceInput(
          name: '$c / AED',
          value: q.price.toStringAsFixed(c == 'INR' ? 4 : 4),
          source: src(q),
          updatedAt: q.fetchedAt,
        ),
      );
    }
  }
  return out;
}
