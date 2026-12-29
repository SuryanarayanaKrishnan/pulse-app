/// Messy, extreme and bulk data for every new Wealth and insurance kind
/// (cars, fixed deposits, bonds, retirement, gratuity, policies, claims,
/// mail suggestions). Every name, number and amount here is made up.
///
/// It is written through the same services and stores the screens use, the
/// way a restored backup, a mail import or an old version of the app could
/// leave it: the sheets' own checks are not in the way, so the screens must
/// cope with whatever is stored.
library;

import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/data/insurance_models.dart';
import 'package:pulse/data/local/mail_suggestions.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/insurance/insurance_providers.dart';
import 'package:pulse/features/wealth/bond_providers.dart';
import 'package:pulse/features/wealth/deposit_providers.dart';
import 'package:pulse/features/wealth/gratuity_providers.dart';
import 'package:pulse/features/wealth/mail_wealth.dart';

import '../journeys/journey_kit.dart';

/// AED 9,999,999,999.99 in fils.
const hugeAedMinor = 999999999999;

/// ₹ 99,99,99,999 in paise.
const hugeInrMinor = 99999999900;

/// 120 characters of plain Latin text.
final long120 = () {
  const base = 'Example Very Long Insurance And Finance Company Name ';
  final s = (base * 4).substring(0, 120);
  return s;
}();

const arabicName =
    'شركة المثال للتأمين الصحي والتكافل العائلي الشامل في دولة الإمارات العربية المتحدة للخدمات المالية';
const hindiName =
    'उदाहरण जीवन बीमा निगम की बहुत लंबी योजना का नाम जो कभी समाप्त नहीं होता और चलता रहता है';
const emojiName =
    '🚗💨 Example Motors 🏎️🔥✨ Super Long Emoji Name 🎉🎉🎉 With More Words 🧾💰';

/// The four awkward names every kind gets one of.
final messyNames = [long120, arabicName, hindiName, emojiName];

/// Ids of the items the sweep opens a page and a sheet for.
class MessyIds {
  final vehicles = <String>[];
  final deposits = <String>[];
  final bonds = <String>[];
  final retirement = <String>[];
  String? gratuity;
  final policies = <String>[];
  String? healthWithClaims;
  final claims = <String>[];
}

/// The base messy set: a handful of each kind with the extremes
/// (huge AED and INR values, zero, missing optional dates, start dates in
/// the future, maturity in the past, 0% and 99% rates, a bond paying about
/// a thousand coupons, the four awkward names) and claims on one policy.
Future<MessyIds> seedMessy(Journey j, {bool mail = false}) async {
  final ids = MessyIds();
  final c = j.app.container;
  await j.app.real(() async {
    final store = c.read(holdingStoreProvider);
    // Cars.
    final cars = <(String, String, VehicleMeta)>[
      (
        long120,
        'AED',
        VehicleMeta(
          make: long120,
          model: emojiName,
          year: 2026,
          purchasePriceMinor: hugeAedMinor,
          purchasedOn: const CalDate(2025, 1, 1),
          registration: 'X 99999',
        ),
      ),
      (
        arabicName,
        'INR',
        VehicleMeta(
          purchasePriceMinor: hugeInrMinor,
          purchasedOn: const CalDate(2020, 1, 1),
          yearlyRatePct: 99,
        ),
      ),
      (
        hindiName,
        'AED',
        VehicleMeta(
          purchasePriceMinor: 0,
          purchasedOn: const CalDate(2026, 1, 1),
          yearlyRatePct: 0,
        ),
      ),
      (
        emojiName,
        'AED',
        // Bought in the future.
        VehicleMeta(
          purchasePriceMinor: 15000000,
          purchasedOn: const CalDate(2028, 6, 1),
        ),
      ),
      (
        'Manual value car',
        'AED',
        VehicleMeta(
          purchasePriceMinor: 9000000,
          purchasedOn: const CalDate(2023, 3, 1),
          depreciation: DepreciationModel.manual,
          anchorValueMinor: hugeAedMinor,
          anchorOn: const CalDate(2027, 1, 1),
        ),
      ),
    ];
    for (final (name, cur, meta) in cars) {
      final h = await store.saveHolding(
        ManualHolding(
          id: '',
          kind: VehicleMeta.kind,
          name: name,
          currency: cur,
          meta: meta.toJson(),
        ),
      );
      ids.vehicles.add(h.id);
    }

    // Fixed deposits.
    final fds = c.read(depositServiceProvider);
    for (final (cur, meta) in <(String, DepositMeta)>[
      (
        'AED',
        DepositMeta(
          bank: long120,
          principalMinor: hugeAedMinor,
          rateBps: 9900,
          startOn: const CalDate(2024, 1, 1),
          maturesOn: const CalDate(2034, 1, 1),
          compounding: Compounding.monthly,
        ),
      ),
      (
        'INR',
        const DepositMeta(
          bank: hindiName,
          principalMinor: hugeInrMinor,
          rateBps: 0,
          startOn: CalDate(2025, 4, 1),
          maturesOn: CalDate(2027, 1, 10),
        ),
      ),
      (
        'AED',
        // Matured last year and never closed.
        const DepositMeta(
          bank: arabicName,
          principalMinor: 0,
          rateBps: 425,
          startOn: CalDate(2024, 6, 1),
          maturesOn: CalDate(2025, 6, 1),
          payout: DepositPayout.periodic,
        ),
      ),
      (
        'INR',
        // Starts in the future.
        DepositMeta(
          bank: emojiName,
          principalMinor: 10000000,
          rateBps: 725,
          startOn: const CalDate(2027, 3, 1),
          maturesOn: const CalDate(2028, 3, 1),
          autoRenew: true,
        ),
      ),
    ]) {
      final h = await fds.save(currency: cur, meta: meta);
      ids.deposits.add(h.id);
    }

    // Bonds.
    final bonds = c.read(bondServiceProvider);
    for (final (name, cur, meta) in <(String, String, BondMeta)>[
      (
        long120,
        'AED',
        BondMeta(
          issuer: long120,
          isin: 'XS0000000001',
          faceValueMinor: hugeAedMinor,
          units: 1000,
          couponRateBps: 9900,
          couponsPerYear: 12,
          // Monthly to 2110: about a thousand coupons left.
          maturesOn: const CalDate(2110, 12, 1),
          marketPriceMinor: hugeAedMinor,
        ),
      ),
      (
        hindiName,
        'INR',
        const BondMeta(
          type: BondType.government,
          faceValueMinor: hugeInrMinor,
          units: 1,
          couponRateBps: 0,
          maturesOn: CalDate(2030, 1, 1),
        ),
      ),
      (
        arabicName,
        'AED',
        // Matured two years ago.
        const BondMeta(
          type: BondType.sukuk,
          faceValueMinor: 100000,
          units: 0,
          couponRateBps: 550,
          couponsPerYear: 2,
          maturesOn: CalDate(2024, 12, 1),
        ),
      ),
      (
        emojiName,
        'INR',
        BondMeta(
          type: BondType.goldLinked,
          faceValueMinor: 600000,
          units: 25,
          couponRateBps: 250,
          couponsPerYear: 2,
          issuedOn: const CalDate(2027, 1, 1),
          maturesOn: const CalDate(2035, 1, 1),
          gramsPerUnit: 1,
        ),
      ),
    ]) {
      final h = await bonds.save(name: name, currency: cur, meta: meta);
      ids.bonds.add(h.id);
    }

    // Retirement accounts.
    for (final (name, cur, meta) in <(String, String, RetirementMeta)>[
      (
        long120,
        'INR',
        RetirementMeta(
          scheme: RetirementScheme.ppf,
          provider: long120,
          balanceMinor: hugeInrMinor,
          balanceOn: const CalDate(2026, 4, 1),
          yearlyContributionMinor: hugeInrMinor,
          rateBps: 9900,
        ),
      ),
      (
        hindiName,
        'INR',
        const RetirementMeta(
          scheme: RetirementScheme.epf,
          balanceMinor: 0,
          balanceOn: CalDate(2027, 6, 1),
          rateBps: 0,
        ),
      ),
      (
        emojiName,
        'INR',
        // Matured in the past, balance from long ago.
        const RetirementMeta(
          scheme: RetirementScheme.ssy,
          balanceMinor: 25000000,
          balanceOn: CalDate(2015, 1, 1),
          openedOn: CalDate(2004, 1, 1),
          maturesOn: CalDate(2025, 1, 1),
        ),
      ),
      (
        arabicName,
        'AED',
        const RetirementMeta(
          scheme: RetirementScheme.other,
          balanceMinor: hugeAedMinor,
          balanceOn: CalDate(2026, 12, 1),
        ),
      ),
    ]) {
      final h = await store.saveHolding(
        ManualHolding(
          id: '',
          kind: RetirementMeta.kind,
          name: name,
          currency: cur,
          meta: meta.toJson(),
        ),
      );
      ids.retirement.add(h.id);
    }

    // Gratuity: a huge basic salary, joined long ago.
    final g = await store.saveHolding(
      gratuityHolding(
        GratuityInput(
          joinedOn: const CalDate(1990, 1, 1),
          basicMonthlyMinor: hugeAedMinor,
          unpaidLeaveDays: 9999,
          employer: long120,
        ),
        journeyToday,
      ),
    );
    ids.gratuity = g.id;

    // Policies.
    final ins = c.read(insuranceServiceProvider);
    final policies = <InsurancePolicy>[
      InsurancePolicy(
        id: '',
        kind: PolicyKind.health,
        insurer: long120,
        planName: long120,
        holder: arabicName,
        members: [hindiName, emojiName, 'Member three', 'Member four'],
        sumInsuredMinor: hugeAedMinor,
        premiumMinor: hugeAedMinor,
        premiumFrequency: PremiumFrequency.monthly,
        startOn: const CalDate(2026, 1, 1),
        renewsOn: const CalDate(2027, 1, 1),
        nominee: hindiName,
        notes: long120 * 3,
      ),
      const InsurancePolicy(
        id: '',
        kind: PolicyKind.lifeSavings,
        insurer: hindiName,
        planName: hindiName,
        currency: 'INR',
        sumInsuredMinor: hugeInrMinor,
        premiumMinor: hugeInrMinor,
        cashValueMinor: hugeInrMinor,
        // Matured in the past.
        maturesOn: CalDate(2024, 3, 1),
      ),
      const InsurancePolicy(
        id: '',
        kind: PolicyKind.motor,
        insurer: arabicName,
        premiumMinor: 0,
        sumInsuredMinor: 0,
        // Renewal date long gone.
        renewsOn: CalDate(2025, 2, 1),
      ),
      const InsurancePolicy(
        id: '',
        kind: PolicyKind.lifeTerm,
        insurer: emojiName,
        planName: emojiName,
        // No dates, no amounts at all.
      ),
      InsurancePolicy(
        id: '',
        kind: PolicyKind.home,
        insurer: 'Example Home Cover',
        premiumMinor: 120000,
        premiumFrequency: PremiumFrequency.quarterly,
        // Starts in the future.
        startOn: const CalDate(2027, 6, 1),
        renewsOn: const CalDate(2028, 6, 1),
      ),
      const InsurancePolicy(
        id: '',
        kind: PolicyKind.travel,
        insurer: 'Example Travel',
        currency: 'INR',
        premiumMinor: 999999,
        premiumFrequency: PremiumFrequency.single,
        renewsOn: CalDate(2026, 12, 23),
      ),
    ];
    for (final p in policies) {
      final saved = await ins.savePolicy(p);
      ids.policies.add(saved.id);
    }
    ids.healthWithClaims = ids.policies.first;
    for (var i = 0; i < 12; i++) {
      final claim = await ins.saveClaim(
        InsuranceClaim(
          id: '',
          policyId: ids.healthWithClaims!,
          member: i.isEven ? hindiName : emojiName,
          claimedOn: CalDate(2026, 1 + i % 12, 1 + i),
          amountClaimedMinor: i == 0 ? hugeAedMinor : 10000 * (i + 1),
          amountApprovedMinor: i == 0 ? hugeAedMinor : (i.isEven ? 0 : null),
          amountPaidMinor: i == 1 ? 5000 : null,
          status: ClaimStatus.values[i % ClaimStatus.values.length],
          notes: i == 0 ? long120 : '',
        ),
      );
      ids.claims.add(claim.id);
    }

    if (mail) {
      final mails = c.read(mailSuggestionStoreProvider);
      var n = 0;
      for (final k in MailSuggestionKind.values) {
        for (final name in messyNames) {
          await mails.add(
            MailSuggestion(
              id: 'messy-${k.name}-${n++}',
              kind: k,
              title: 'Add your policy from $name?',
              // Amounts first, as the mail reader writes them; the long
              // name last.
              detail:
                  'AED 9,999,999,999.99 a year · ₹99,99,99,999 cover · Renews 1 Jan 2027 · $name',
              date: const CalDate(2027, 1, 1),
              seenOn: journeyToday,
              refId: k == MailSuggestionKind.depositRenewed
                  ? ids.deposits.first
                  : ids.policies.first,
              data: const {},
            ),
          );
        }
      }
    }
  });
  refreshAll(j);
  await j.settle();
  return ids;
}

/// [count] policies with distinct names (half INR), renewals spread over
/// the coming weeks so Upcoming has plenty.
Future<List<String>> seedManyPolicies(Journey j, int count) async {
  final out = <String>[];
  final ins = j.app.container.read(insuranceServiceProvider);
  await j.app.real(() async {
    for (var i = 0; i < count; i++) {
      final p = await ins.savePolicy(
        InsurancePolicy(
          id: '',
          kind: PolicyKind.values[i % PolicyKind.values.length],
          insurer:
              '${messyNames[i % messyNames.length].substring(0, 30)} Insurer $i',
          planName: 'Plan $i',
          currency: i.isEven ? 'AED' : 'INR',
          sumInsuredMinor: 100000000 + i * 1000000,
          premiumMinor: 100000 + i * 1000,
          premiumFrequency: PremiumFrequency.values[i % 4],
          startOn: const CalDate(2026, 1, 1),
          renewsOn: journeyToday.addDays(1 + i % 28),
          maturesOn: i % 5 == 0 ? CalDate(2030 + i, 1, 1) : null,
          cashValueMinor: i % 5 == 0 ? 5000000 + i : null,
        ),
      );
      out.add(p.id);
    }
  });
  return out;
}

/// [count] holdings spread evenly over cars, deposits, bonds and retirement
/// accounts, in both currencies, many maturing within the month.
Future<void> seedManyHoldings(Journey j, int count) async {
  final c = j.app.container;
  final store = c.read(holdingStoreProvider);
  final fds = c.read(depositServiceProvider);
  final bonds = c.read(bondServiceProvider);
  await j.app.real(() async {
    for (var i = 0; i < count; i++) {
      final cur = i.isEven ? 'AED' : 'INR';
      final name = '${messyNames[i % 4].substring(0, 24)} holding $i';
      switch (i % 4) {
        case 0:
          await store.saveHolding(
            ManualHolding(
              id: '',
              kind: VehicleMeta.kind,
              name: name,
              currency: cur,
              meta: VehicleMeta(
                purchasePriceMinor: 5000000 + i * 100000,
                purchasedOn: CalDate(2015 + i % 11, 1 + i % 12, 1),
                yearlyRatePct: (i % 30).toDouble(),
              ).toJson(),
            ),
          );
        case 1:
          await fds.save(
            currency: cur,
            meta: DepositMeta(
              bank: name,
              principalMinor: 10000000 + i * 1000,
              rateBps: 100 + i * 7,
              startOn: const CalDate(2026, 1, 1),
              maturesOn: journeyToday.addDays(2 + i % 27),
            ),
          );
        case 2:
          await bonds.save(
            name: name,
            currency: cur,
            meta: BondMeta(
              faceValueMinor: 100000,
              units: 10 + i.toDouble(),
              couponRateBps: 300 + i * 3,
              couponsPerYear: const [1, 2, 4, 12][i % 4],
              maturesOn: CalDate(2027 + i % 10, 1 + i % 12, 15),
            ),
          );
        default:
          await store.saveHolding(
            ManualHolding(
              id: '',
              kind: RetirementMeta.kind,
              name: name,
              currency: cur,
              meta: RetirementMeta(
                scheme: const [
                  RetirementScheme.ppf,
                  RetirementScheme.epf,
                  RetirementScheme.nps,
                  RetirementScheme.other,
                ][i % 4],
                balanceMinor: 20000000 + i * 1000,
                balanceOn: const CalDate(2026, 4, 1),
                rateBps: 710,
              ).toJson(),
            ),
          );
      }
    }
  });
}

/// What a screen does after a save: everything reading the stores reloads.
void refreshAll(Journey j) {
  final c = j.app.container;
  for (final p in [
    repositoryProvider,
    holdingStoreProvider,
    insuranceStoreProvider,
    wealthServiceProvider,
  ]) {
    c.invalidate(p);
  }
  c.invalidate(mailSuggestionsProvider);
}
