import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/prices.dart';
import 'package:pulse/data/local/holding_store.dart';
import 'package:pulse/data/local/reminders.dart';
import 'package:pulse/features/wealth/bond_providers.dart';

const d = CalDate.new;

BondMeta meta({
  BondType type = BondType.corporate,
  int perYear = 2,
  CalDate matures = const CalDate(2031, 1, 15),
  double? grams,
}) => BondMeta(
  type: type,
  issuer: 'Example Finance',
  faceValueMinor: 100000,
  units: 10,
  couponRateBps: 800,
  couponsPerYear: perYear,
  issuedOn: d(2026, 1, 15),
  maturesOn: matures,
  gramsPerUnit: grams,
);

BondView view(BondMeta m, {String id = 'b1', String currency = 'AED'}) =>
    BondView(
      ManualHolding(
        id: id,
        kind: 'bond',
        name: 'Example Finance',
        currency: currency,
        meta: m.toJson(),
      ),
      m,
      d(2026, 12, 22),
    );

void main() {
  group('gold price for a bond', () {
    final book = PriceBook([
      PriceQuote(
        symbol: 'XAU_AED_G_24K',
        price: 470,
        fetchedAt: DateTime(2026),
      ),
      PriceQuote(symbol: 'FX_INR_AED', price: 0.044, fetchedAt: DateTime(2026)),
    ]);

    test('AED per gram for AED, converted for INR', () {
      expect(bondGoldPerGram(book, 'AED'), 470);
      expect(bondGoldPerGram(book, 'INR'), closeTo(10681.82, 0.01));
    });

    test('null without a gold or FX price', () {
      expect(bondGoldPerGram(null, 'AED'), isNull);
      expect(bondGoldPerGram(PriceBook(const []), 'AED'), isNull);
      final noFx = PriceBook([
        PriceQuote(
          symbol: 'XAU_AED_G_24K',
          price: 470,
          fetchedAt: DateTime(2026),
        ),
      ]);
      expect(bondGoldPerGram(noFx, 'INR'), isNull);
    });
  });

  group('upcoming', () {
    test('coupons within the window, soonest first', () {
      // Half-yearly on 15 Jan and 15 Jul.
      final items = bondUpcoming([view(meta())], d(2026, 12, 22));
      expect(items, hasLength(1));
      expect(items.single.kind, BondEventKind.coupon);
      expect(items.single.date, d(2027, 1, 15));
      expect(items.single.amountMinor, 40000);
      expect(items.single.detail, 'Coupon of AED 400');
      expect(bondUpcoming([view(meta())], d(2027, 1, 16)), isEmpty);
    });

    test('a maturity is listed with what is paid back', () {
      final m = meta(matures: d(2027, 1, 15));
      final items = bondUpcoming([
        view(m),
        view(meta(), id: 'b2'),
      ], d(2026, 12, 22));
      final kinds = [for (final i in items) i.kind];
      expect(kinds, contains(BondEventKind.maturity));
      final mat = items.firstWhere((i) => i.kind == BondEventKind.maturity);
      expect(mat.amountMinor, 1000000);
      expect(mat.detail, 'Matures, AED 10,000 paid back');
      expect(mat.refId, 'b1');
    });

    test('zero-coupon bonds list only their maturity', () {
      final z = BondMeta(
        faceValueMinor: 100000,
        units: 1,
        couponRateBps: 0,
        couponsPerYear: 0,
        maturesOn: d(2027, 1, 10),
      );
      final items = bondUpcoming([view(z)], d(2026, 12, 22));
      expect(items.single.kind, BondEventKind.maturity);
    });
  });

  group('service', () {
    test('saving writes today\'s value and a maturity reminder', () async {
      final store = MemoryHoldingStore();
      final rec = RecordingReminders();
      final svc = BondService(
        store: store,
        reminders: rec,
        clock: () => DateTime(2026, 4, 15, 10),
      );
      final saved = await svc.save(
        name: ' Example Finance ',
        currency: 'AED',
        meta: meta(),
      );
      expect(saved.kind, 'bond');
      expect(saved.name, 'Example Finance');
      // Face 10,000 plus half a coupon of 400.
      expect(saved.valueMinor, 1000000 + 20000);
      expect(saved.bond!.couponsPerYear, 2);
      final r = rec.scheduled[bondReminderId(saved.id)]!;
      expect(r.$1, 'Example Finance matures in a week');
      expect(r.$3, DateTime(2031, 1, 8, 9));
    });

    test('turning the reminder off, and deleting, cancel it', () async {
      final store = MemoryHoldingStore();
      final rec = RecordingReminders();
      final svc = BondService(
        store: store,
        reminders: rec,
        clock: () => DateTime(2026, 4, 15),
      );
      final a = await svc.save(name: 'A', currency: 'AED', meta: meta());
      expect(rec.scheduled, hasLength(1));
      await svc.save(
        id: a.id,
        name: 'A',
        currency: 'AED',
        meta: meta(),
        remindMaturity: false,
      );
      expect(rec.scheduled, isEmpty);
      expect((await store.holdings()).single.meta[bondRemindKey], false);

      final b = await svc.save(name: 'B', currency: 'AED', meta: meta());
      expect(rec.scheduled, hasLength(1));
      await svc.delete(b.id);
      expect(rec.scheduled, isEmpty);
      expect((await store.holdings()).map((h) => h.id), [a.id]);
    });

    test('no reminder once the week before maturity has passed', () async {
      final rec = RecordingReminders();
      final svc = BondService(
        store: MemoryHoldingStore(),
        reminders: rec,
        clock: () => DateTime(2027, 1, 12),
      );
      await svc.save(
        name: 'Soon',
        currency: 'AED',
        meta: meta(matures: d(2027, 1, 15)),
      );
      expect(rec.scheduled, isEmpty);
    });

    test('a gold bond is saved at the gold price', () async {
      final svc = BondService(
        store: MemoryHoldingStore(),
        clock: () => DateTime(2026, 1, 15, 12),
      );
      final saved = await svc.save(
        name: 'Gold',
        currency: 'INR',
        meta: meta(type: BondType.goldLinked, grams: 1),
        goldPerGram: 7000,
      );
      expect(saved.valueMinor, 10 * 7000 * 100);
    });
  });
}
