/// India tax view (#553): what the person entered in Pulse that may count
/// under 80C, 80D and 80CCD(1B) in one Indian financial year (1 April to
/// 31 March). Pure logic, no storage.
///
/// This is a summary of what was entered, never tax advice and never a
/// filing. These deductions only apply under the old tax regime. Limits live
/// in ONE dated table, [indiaTaxLimitTable]; a year that table does not
/// cover shows its totals without a limit rather than a guessed one.
library;

import '../../data/insurance_models.dart';
import 'dates.dart';
import 'holdings/holding_meta.dart';

// ---- Financial year ---------------------------------------------------------

/// One Indian financial year, 1 April [startYear] to 31 March the year after.
class IndiaFy implements Comparable<IndiaFy> {
  const IndiaFy(this.startYear);

  final int startYear;

  /// The year [d] falls in.
  factory IndiaFy.of(CalDate d) => IndiaFy(d.month >= 4 ? d.year : d.year - 1);

  CalDate get start => CalDate(startYear, 4, 1);
  CalDate get end => CalDate(startYear + 1, 3, 31);

  /// "FY 2026-27".
  String get label =>
      'FY $startYear-${((startYear + 1) % 100).toString().padLeft(2, '0')}';

  bool contains(CalDate d) => d >= start && d <= end;

  IndiaFy get previous => IndiaFy(startYear - 1);
  IndiaFy get next => IndiaFy(startYear + 1);

  @override
  int compareTo(IndiaFy other) => startYear.compareTo(other.startYear);

  @override
  bool operator ==(Object other) =>
      other is IndiaFy && other.startYear == startYear;

  @override
  int get hashCode => startYear.hashCode;

  @override
  String toString() => label;
}

// ---- Limits -----------------------------------------------------------------

/// The deduction limits for a run of financial years, in paise.
class IndiaTaxLimits {
  const IndiaTaxLimits({
    required this.fromYear,
    required this.toYear,
    required this.act,
    required this.c80Section,
    required this.ccd1bSection,
    required this.d80Section,
    required this.c80Minor,
    required this.ccd1bMinor,
    required this.d80Minor,
    required this.d80SeniorMinor,
    required this.checkupMinor,
    required this.lifeCapPercent,
    required this.lifeCapOldPercent,
    required this.lifeCapOldBefore,
    required this.sources,
    required this.checkedOn,
  });

  /// First and last financial year (start years) these limits were checked
  /// for.
  final int fromYear, toYear;

  /// The law the section numbers come from.
  final String act;

  /// Section names in that law ("80C", or "Section 123").
  final String c80Section, ccd1bSection, d80Section;

  /// 80C (with 80CCC and 80CCD(1)) combined limit.
  final int c80Minor;

  /// 80CCD(1B): own NPS contribution, over and above 80C.
  final int ccd1bMinor;

  /// 80D for one group (you and family, or parents), and when anyone insured
  /// in that group is a senior citizen.
  final int d80Minor, d80SeniorMinor;

  /// Preventive health check-up, within the 80D limits, for self, family and
  /// parents together.
  final int checkupMinor;

  /// A life premium counts only up to this share of the sum assured (the
  /// older share for policies issued before [lifeCapOldBefore]).
  final int lifeCapPercent, lifeCapOldPercent;
  final CalDate lifeCapOldBefore;

  /// Official pages the numbers were read from, and the day they were read.
  final List<String> sources;
  final CalDate checkedOn;

  bool covers(IndiaFy fy) => fy.startYear >= fromYear && fy.startYear <= toYear;
}

/// THE one table of limits. Update it, with its source and date, when a
/// Finance Act changes a limit. Amounts in paise.
///
/// FY 2025-26: Income-tax Act 1961. Read 22 Dec 2026 from
/// https://www.incometax.gov.in/iec/foportal/help/individual/return-applicable-1
/// ("Salaried Individuals for AY 2026-27": 80C combined ₹1,50,000; 80CCD(1B)
/// ₹50,000; 80D ₹25,000, or ₹50,000 if a covered person is a senior citizen,
/// for self/family and the same for parents; preventive check-up up to
/// ₹5,000 within those limits; all listed under the old tax regime only).
/// The 10% / 20% of sum assured rule for life premiums is from
/// https://www.incometaxindia.gov.in/w/tax-benefits-due-to-life-insurance-policy-health-insurance-policy-and-expenditure-on-medical-treatment
/// (also read 22 Dec 2026), which also says the check-up ₹5,000 is for
/// self, family and parents together.
///
/// FY 2026-27 onwards ("tax year"): Income-tax Act 2025. Read 22 Dec 2026
/// from https://www.incometaxindia.gov.in/w/section-123-96 (₹1,50,000),
/// https://www.incometaxindia.gov.in/w/section-124-98 (own pension scheme
/// contribution, sub-section 3, ₹50,000) and
/// https://www.incometaxindia.gov.in/w/section-126-96 (health insurance
/// ₹25,000 each for self/family and parents, ₹50,000 for a senior citizen,
/// check-up within those limits capped at ₹5,000).
const indiaTaxLimitTable = <IndiaTaxLimits>[
  IndiaTaxLimits(
    fromYear: 2025,
    toYear: 2025,
    act: 'Income-tax Act 1961',
    c80Section: '80C',
    ccd1bSection: '80CCD(1B)',
    d80Section: '80D',
    c80Minor: 15000000,
    ccd1bMinor: 5000000,
    d80Minor: 2500000,
    d80SeniorMinor: 5000000,
    checkupMinor: 500000,
    lifeCapPercent: 10,
    lifeCapOldPercent: 20,
    lifeCapOldBefore: CalDate(2012, 4, 1),
    sources: [
      'https://www.incometax.gov.in/iec/foportal/help/individual/return-applicable-1',
      'https://www.incometaxindia.gov.in/w/tax-benefits-due-to-life-insurance-policy-health-insurance-policy-and-expenditure-on-medical-treatment',
    ],
    checkedOn: CalDate(2026, 12, 22),
  ),
  IndiaTaxLimits(
    fromYear: 2026,
    toYear: 2026,
    act: 'Income-tax Act 2025',
    c80Section: 'Section 123',
    ccd1bSection: 'Section 124(3)',
    d80Section: 'Section 126',
    c80Minor: 15000000,
    ccd1bMinor: 5000000,
    d80Minor: 2500000,
    d80SeniorMinor: 5000000,
    checkupMinor: 500000,
    lifeCapPercent: 10,
    lifeCapOldPercent: 20,
    lifeCapOldBefore: CalDate(2012, 4, 1),
    sources: [
      'https://www.incometaxindia.gov.in/w/section-123-96',
      'https://www.incometaxindia.gov.in/w/section-124-98',
      'https://www.incometaxindia.gov.in/w/section-126-96',
    ],
    checkedOn: CalDate(2026, 12, 22),
  ),
];

/// The limits to use for [fy] and whether they were checked for that year.
/// A year before the table has none (totals show without a limit); a year
/// after it uses the latest row, marked as not checked.
({IndiaTaxLimits? limits, bool checked}) indiaTaxLimitsFor(
  IndiaFy fy, {
  List<IndiaTaxLimits> table = indiaTaxLimitTable,
}) {
  for (final row in table) {
    if (row.covers(fy)) return (limits: row, checked: true);
  }
  if (table.isEmpty || fy.startYear < table.first.fromYear) {
    return (limits: null, checked: false);
  }
  return (limits: table.last, checked: false);
}

// ---- Inputs -----------------------------------------------------------------

/// A ledger payment linked to a policy as its premium, in rupees.
class TaxPayment {
  const TaxPayment({required this.date, required this.amountMinor});
  final CalDate date;

  /// In paise; null when the payment could not be put in rupees.
  final int? amountMinor;
}

/// Who a health policy's premium is for under 80D.
enum HealthFor {
  selfFamily('self', 'You and family'),
  parents('parents', 'Parents');

  const HealthFor(this.wire, this.label);
  final String wire, label;

  static HealthFor fromWire(Object? w) =>
      values.where((v) => v.wire == w).firstOrNull ?? selfFamily;
}

/// Items the person adds by hand.
enum ManualTaxKind {
  c80('c80', 'Other 80C item'),
  healthSelf('health_self', 'Health premium, you and family'),
  healthParents('health_parents', 'Health premium, parents'),
  checkupSelf('checkup_self', 'Health check-up, you and family'),
  checkupParents('checkup_parents', 'Health check-up, parents'),
  nps('nps', 'Own NPS contribution');

  const ManualTaxKind(this.wire, this.label);
  final String wire, label;

  static ManualTaxKind? fromWire(Object? w) =>
      values.where((v) => v.wire == w).firstOrNull;

  TaxSection get section => switch (this) {
    c80 => TaxSection.c80,
    healthSelf || checkupSelf => TaxSection.d80Self,
    healthParents || checkupParents => TaxSection.d80Parents,
    nps => TaxSection.ccd1b,
  };

  bool get isCheckup => this == checkupSelf || this == checkupParents;
}

class ManualTaxItem {
  const ManualTaxItem({
    required this.id,
    required this.fyStartYear,
    required this.kind,
    required this.label,
    required this.amountMinor,
  });

  final String id;
  final int fyStartYear;
  final ManualTaxKind kind;
  final String label;

  /// In paise.
  final int amountMinor;

  Map<String, Object?> toJson() => {
    'id': id,
    'fy': fyStartYear,
    'kind': kind.wire,
    'label': label,
    'amount': amountMinor,
  };

  static ManualTaxItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], fy = raw['fy'], amount = raw['amount'];
    final kind = ManualTaxKind.fromWire(raw['kind']);
    if (id is! String || fy is! int || amount is! int || kind == null) {
      return null;
    }
    if (amount <= 0) return null;
    final label = raw['label'];
    return ManualTaxItem(
      id: id,
      fyStartYear: fy,
      kind: kind,
      label: label is String ? label : '',
      amountMinor: amount,
    );
  }
}

/// The person's answers on the tax page, kept on the phone.
class IndiaTaxPrefs {
  const IndiaTaxPrefs({
    this.selfSenior = false,
    this.parentsSenior = false,
    this.healthFor = const {},
    this.leftOut = const {},
    this.manual = const [],
  });

  /// You (or anyone in your family cover) are 60 or older.
  final bool selfSenior;

  /// A parent covered is 60 or older.
  final bool parentsSenior;

  /// Health policy id to who it is for. Missing means you and family.
  final Map<String, HealthFor> healthFor;

  /// Keys of lines the person left out of the summary (see [TaxLine.key]).
  final Set<String> leftOut;
  final List<ManualTaxItem> manual;

  IndiaTaxPrefs copyWith({
    bool? selfSenior,
    bool? parentsSenior,
    Map<String, HealthFor>? healthFor,
    Set<String>? leftOut,
    List<ManualTaxItem>? manual,
  }) => IndiaTaxPrefs(
    selfSenior: selfSenior ?? this.selfSenior,
    parentsSenior: parentsSenior ?? this.parentsSenior,
    healthFor: healthFor ?? this.healthFor,
    leftOut: leftOut ?? this.leftOut,
    manual: manual ?? this.manual,
  );

  Map<String, Object?> toJson() => {
    'v': 1,
    'selfSenior': selfSenior,
    'parentsSenior': parentsSenior,
    'healthFor': {for (final e in healthFor.entries) e.key: e.value.wire},
    'leftOut': leftOut.toList()..sort(),
    'manual': [for (final m in manual) m.toJson()],
  };

  /// Reads what [toJson] wrote; anything unreadable is dropped, never thrown.
  factory IndiaTaxPrefs.fromJson(Object? raw) {
    if (raw is! Map) return const IndiaTaxPrefs();
    final hf = raw['healthFor'];
    final lo = raw['leftOut'];
    final mm = raw['manual'];
    return IndiaTaxPrefs(
      selfSenior: raw['selfSenior'] == true,
      parentsSenior: raw['parentsSenior'] == true,
      healthFor: {
        if (hf is Map)
          for (final e in hf.entries)
            if (e.key is String) e.key as String: HealthFor.fromWire(e.value),
      },
      leftOut: {
        if (lo is List)
          for (final k in lo)
            if (k is String) k,
      },
      manual: [
        if (mm is List)
          for (final m in mm) ?ManualTaxItem.fromJson(m),
      ],
    );
  }
}

// ---- Output -----------------------------------------------------------------

enum TaxSection {
  c80,
  ccd1b,
  d80Self,
  d80Parents;

  bool get isHealth => this == d80Self || this == d80Parents;
}

/// Where a line's amount comes from.
enum TaxSource {
  /// Ledger payments linked to the policy.
  paid('Paid'),

  /// The policy's premium schedule in the year; no payment linked yet.
  expected('Expected'),

  /// Some paid, the rest still expected.
  paidAndExpected('Paid and expected'),

  /// The yearly contribution typed on a retirement account.
  yearly('Yearly amount you entered'),

  /// Added by hand on the tax page.
  entered('Added by you');

  const TaxSource(this.label);
  final String label;
}

/// One thing that may count in a section.
class TaxLine {
  const TaxLine({
    required this.key,
    required this.section,
    required this.title,
    required this.source,
    required this.amountMinor,
    this.enteredMinor,
    this.paidMinor = 0,
    this.expectedMinor = 0,
    this.detail = '',
    this.checkup = false,
    this.leftOut = false,
    this.policyId,
    this.holdingId,
    this.manualId,
  });

  /// Stable key for "leave out": `policy:<id>`, `holding:<id>` or
  /// `manual:<id>`.
  final String key;
  final TaxSection section;
  final String title, detail;
  final TaxSource source;

  /// What this line adds to its section, after any cap on the line itself
  /// (the share of sum assured for life premiums). In paise.
  final int amountMinor;

  /// The full amount before a line cap, when one applied.
  final int? enteredMinor;
  final int paidMinor, expectedMinor;
  final bool checkup;
  final bool leftOut;
  final String? policyId, holdingId, manualId;
}

class TaxSectionSummary {
  const TaxSectionSummary({
    required this.section,
    required this.lines,
    required this.totalMinor,
    required this.capMinor,
    required this.countedMinor,
    this.checkupCountedMinor = 0,
  });

  final TaxSection section;
  final List<TaxLine> lines;

  /// Everything in the section that is not left out, before the limit.
  final int totalMinor;

  /// The section limit, or null when the year has none in the table.
  final int? capMinor;

  /// What may count: the total held to the limit.
  final int countedMinor;

  /// Of the check-ups, what fits the shared check-up limit.
  final int checkupCountedMinor;

  bool get overCap => capMinor != null && totalMinor > capMinor!;
}

class IndiaTaxSummary {
  const IndiaTaxSummary({
    required this.fy,
    required this.limits,
    required this.limitsChecked,
    required this.sections,
    required this.notes,
    required this.selfSenior,
    required this.parentsSenior,
  });

  final IndiaFy fy;
  final IndiaTaxLimits? limits;

  /// False when [limits] are borrowed from a later or earlier year.
  final bool limitsChecked;
  final Map<TaxSection, TaxSectionSummary> sections;

  /// Plain lines about what could not be counted.
  final List<String> notes;
  final bool selfSenior, parentsSenior;

  TaxSectionSummary section(TaxSection s) => sections[s]!;

  bool get isEmpty => sections.values.every((s) => s.lines.isEmpty);
}

// ---- Who sees it ------------------------------------------------------------

const _indianSchemes = {
  RetirementScheme.ppf,
  RetirementScheme.epf,
  RetirementScheme.nps,
  RetirementScheme.ssy,
};

/// True for people with something Indian in Pulse: rupees as the home
/// currency, a policy in rupees, or a PPF, EPF, NPS or Sukanya account (or
/// any retirement account in rupees). Everyone else never sees the tax view.
bool indiaTaxRelevant({
  required String homeCurrency,
  required Iterable<InsurancePolicy> policies,
  required Iterable<ManualHolding> holdings,
}) {
  if (homeCurrency.toUpperCase() == 'INR') return true;
  if (policies.any((p) => p.currency.toUpperCase() == 'INR')) return true;
  return holdings.any((h) {
    final m = h.retirement;
    if (m == null) return false;
    return _indianSchemes.contains(m.scheme) ||
        (m.scheme != RetirementScheme.gratuity &&
            h.currency.toUpperCase() == 'INR');
  });
}

// ---- Premium schedule -------------------------------------------------------

CalDate _addMonths(CalDate anchor, int months) {
  final total = anchor.year * 12 + (anchor.month - 1) + months;
  final y = total ~/ 12, m = total % 12 + 1;
  final last = DateTime.utc(y, m + 1, 0).day;
  return CalDate(y, m, anchor.day > last ? last : anchor.day);
}

/// The premium due dates of [p] inside [fy], or null when the policy has no
/// date to place them by (no start and no renewal date). Empty when it has
/// no premium. Dues never fall before the start date or on or after the
/// maturity date.
List<CalDate>? premiumDuesIn(InsurancePolicy p, IndiaFy fy) {
  if (p.premiumMinor == null || p.premiumMinor! <= 0) return const [];
  if (p.employerProvided) return const [];
  final f = p.premiumFrequency;
  if (f == PremiumFrequency.none) return const [];
  if (f == PremiumFrequency.single) {
    final d = p.startOn;
    if (d == null) return null;
    return fy.contains(d) ? [d] : const [];
  }
  final anchor = p.startOn ?? p.renewsOn;
  if (anchor == null) return null;
  final step = 12 ~/ f.perYear;
  final monthsToStart =
      (fy.start.year - anchor.year) * 12 + fy.start.month - anchor.month;
  var k = (monthsToStart / step).floor() - 1;
  final out = <CalDate>[];
  while (true) {
    final d = _addMonths(anchor, k * step);
    k++;
    if (d > fy.end) break;
    if (d < fy.start) continue;
    if (p.startOn != null && d < p.startOn!) continue;
    if (p.maturesOn != null && d >= p.maturesOn!) continue;
    out.add(d);
  }
  return out;
}

/// Days either side of a due date a linked payment may cover it.
const _coverDays = 20;

bool _isLife(PolicyKind k) =>
    k == PolicyKind.lifeTerm || k == PolicyKind.lifeSavings;

String _policyName(InsurancePolicy p) {
  final plan = p.planName.trim();
  final insurer = p.insurer.trim();
  if (plan.isEmpty) return insurer.isEmpty ? p.kind.label : insurer;
  return insurer.isEmpty ? plan : '$insurer $plan';
}

// ---- The summary ------------------------------------------------------------

/// Builds the summary of [fy].
///
/// [linked] maps a policy id to every ledger payment linked to it as a
/// premium (any year). For each rupee policy in the year: linked payments in
/// the year count as paid. A policy with no linked payment at all counts its
/// schedule in the year as expected. A policy whose payments are linked
/// counts, besides what was paid, only dues from [today] on with no payment
/// near them as expected; a past due with nothing linked is not counted and
/// earns a note.
IndiaTaxSummary indiaTaxSummary({
  required IndiaFy fy,
  required List<InsurancePolicy> policies,
  required Map<String, List<TaxPayment>> linked,
  required List<ManualHolding> holdings,
  required IndiaTaxPrefs prefs,
  required CalDate today,
  List<IndiaTaxLimits> table = indiaTaxLimitTable,
}) {
  final lim = indiaTaxLimitsFor(fy, table: table);
  final limits = lim.limits;
  final lines = <TaxLine>[];
  final notes = <String>[];

  for (final p in policies) {
    final life = _isLife(p.kind);
    final health = p.kind == PolicyKind.health;
    if (!life && !health) continue;
    if (p.currency.toUpperCase() != 'INR' || p.employerProvided) continue;
    final name = _policyName(p);
    final pays = linked[p.id] ?? const <TaxPayment>[];
    final dues = premiumDuesIn(p, fy);
    var paid = 0, expected = 0;
    if (pays.isEmpty) {
      if (dues == null) {
        notes.add(
          '$name has no start or renewal date, so its premiums can’t be placed in a year.',
        );
        continue;
      }
      expected = dues.length * (p.premiumMinor ?? 0);
    } else {
      for (final t in pays.where((t) => fy.contains(t.date))) {
        final a = t.amountMinor ?? p.premiumMinor;
        if (a == null) {
          notes.add(
            'A payment linked to $name could not be put in rupees and the policy has no premium, so it is not counted.',
          );
          continue;
        }
        paid += a;
      }
      var missed = 0;
      for (final d in dues ?? const <CalDate>[]) {
        final covered = pays.any(
          (t) => (t.date.daysSince(d)).abs() <= _coverDays,
        );
        if (covered) continue;
        if (d >= today) {
          expected += p.premiumMinor ?? 0;
        } else {
          missed++;
        }
      }
      if (missed > 0) {
        notes.add(
          '$name had ${missed == 1 ? 'a premium' : '$missed premiums'} due in ${fy.label} with no payment linked, so ${missed == 1 ? 'it is' : 'they are'} not counted.',
        );
      }
    }
    final total = paid + expected;
    if (total <= 0) continue;
    final source = paid > 0 && expected > 0
        ? TaxSource.paidAndExpected
        : paid > 0
        ? TaxSource.paid
        : TaxSource.expected;
    var amount = total;
    int? entered;
    var detail = '';
    if (life && limits != null) {
      final sum = p.sumInsuredMinor;
      if (sum != null && sum > 0) {
        final old = p.startOn != null && p.startOn! < limits.lifeCapOldBefore;
        final pct = old ? limits.lifeCapOldPercent : limits.lifeCapPercent;
        final cap = sum * pct ~/ 100;
        if (total > cap) {
          amount = cap;
          entered = total;
          detail = 'Only up to $pct% of the cover counts';
        }
      }
    }
    final section = life
        ? TaxSection.c80
        : (prefs.healthFor[p.id] ?? HealthFor.selfFamily) == HealthFor.parents
        ? TaxSection.d80Parents
        : TaxSection.d80Self;
    final key = 'policy:${p.id}';
    lines.add(
      TaxLine(
        key: key,
        section: section,
        title: name,
        detail: detail.isEmpty ? p.kind.label : '${p.kind.label}. $detail',
        source: source,
        amountMinor: amount,
        enteredMinor: entered,
        paidMinor: paid,
        expectedMinor: expected,
        leftOut: prefs.leftOut.contains(key),
        policyId: p.id,
      ),
    );
  }

  for (final h in holdings) {
    final m = h.retirement;
    if (m == null || h.currency.toUpperCase() != 'INR') continue;
    final c = m.yearlyContributionMinor;
    if (c == null || c <= 0) continue;
    if (m.openedOn != null && m.openedOn! > fy.end) continue;
    if (m.maturesOn != null && m.maturesOn! < fy.start) continue;
    final TaxSection section;
    var detail = '';
    switch (m.scheme) {
      case RetirementScheme.ppf:
        section = TaxSection.c80;
        detail = 'Public Provident Fund';
      case RetirementScheme.ssy:
        section = TaxSection.c80;
        detail = 'Sukanya Samriddhi';
      case RetirementScheme.epf:
        section = TaxSection.c80;
        detail = 'Provident Fund. Only your own share counts';
      case RetirementScheme.nps:
        if (m.details['tier'] == '2') continue;
        section = TaxSection.ccd1b;
        detail = 'National Pension System';
      case RetirementScheme.gratuity:
      case RetirementScheme.other:
        continue;
    }
    final key = 'holding:${h.id}';
    lines.add(
      TaxLine(
        key: key,
        section: section,
        title: h.name.trim().isEmpty ? detail : h.name.trim(),
        detail: detail,
        source: TaxSource.yearly,
        amountMinor: c,
        leftOut: prefs.leftOut.contains(key),
        holdingId: h.id,
      ),
    );
  }

  for (final m in prefs.manual) {
    if (m.fyStartYear != fy.startYear) continue;
    lines.add(
      TaxLine(
        key: 'manual:${m.id}',
        section: m.kind.section,
        title: m.label.trim().isEmpty ? m.kind.label : m.label.trim(),
        detail: m.kind.label,
        source: TaxSource.entered,
        amountMinor: m.amountMinor,
        checkup: m.kind.isCheckup,
        manualId: m.id,
      ),
    );
  }

  int sumOf(Iterable<TaxLine> ls) =>
      ls.fold(0, (a, l) => a + (l.leftOut ? 0 : l.amountMinor));
  List<TaxLine> of(TaxSection s) => [
    for (final l in lines)
      if (l.section == s) l,
  ];

  TaxSectionSummary simple(TaxSection s, int? cap) {
    final ls = of(s);
    final total = sumOf(ls);
    return TaxSectionSummary(
      section: s,
      lines: ls,
      totalMinor: total,
      capMinor: cap,
      countedMinor: cap == null || total < cap ? total : cap,
    );
  }

  // 80D: check-ups for both groups share one limit; each group then has its
  // own limit, higher when someone insured in it is a senior citizen.
  final selfLines = of(TaxSection.d80Self);
  final parentLines = of(TaxSection.d80Parents);
  final checkupSelf = sumOf(selfLines.where((l) => l.checkup));
  final checkupParents = sumOf(parentLines.where((l) => l.checkup));
  final checkupCap = limits?.checkupMinor;
  final csCounted = checkupCap == null
      ? checkupSelf
      : (checkupSelf < checkupCap ? checkupSelf : checkupCap);
  final cpRoom = checkupCap == null ? null : checkupCap - csCounted;
  final cpCounted = cpRoom == null
      ? checkupParents
      : (checkupParents < cpRoom ? checkupParents : cpRoom);

  TaxSectionSummary health(
    TaxSection s,
    List<TaxLine> ls,
    int checkupCounted,
    bool senior,
  ) {
    final total = sumOf(ls);
    final premiums = sumOf(ls.where((l) => !l.checkup));
    final cap = limits == null
        ? null
        : (senior ? limits.d80SeniorMinor : limits.d80Minor);
    final countable = premiums + checkupCounted;
    return TaxSectionSummary(
      section: s,
      lines: ls,
      totalMinor: total,
      capMinor: cap,
      countedMinor: cap == null || countable < cap ? countable : cap,
      checkupCountedMinor: checkupCounted,
    );
  }

  if (limits == null) {
    notes.add(
      'Pulse has no limits for ${fy.label}, so totals show without one.',
    );
  } else if (!lim.checked) {
    notes.add(
      'Limits for ${fy.label} are not checked yet. These are the ones for ${IndiaFy(limits.toYear).label}.',
    );
  }

  return IndiaTaxSummary(
    fy: fy,
    limits: limits,
    limitsChecked: lim.checked,
    sections: {
      TaxSection.c80: simple(TaxSection.c80, limits?.c80Minor),
      TaxSection.ccd1b: simple(TaxSection.ccd1b, limits?.ccd1bMinor),
      TaxSection.d80Self: health(
        TaxSection.d80Self,
        selfLines,
        csCounted,
        prefs.selfSenior,
      ),
      TaxSection.d80Parents: health(
        TaxSection.d80Parents,
        parentLines,
        cpCounted,
        prefs.parentsSenior,
      ),
    },
    notes: notes,
    selfSenior: prefs.selfSenior,
    parentsSenior: prefs.parentsSenior,
  );
}

// ---- Titles and the shared list --------------------------------------------

/// The plain old-regime and not-advice lines, shown on the page and shared.
const indiaTaxOldRegimeNote = 'Only applies to the old tax regime.';
const indiaTaxNotAdviceNote =
    'A summary of what you entered in Pulse, not tax advice.';

/// "80C" with the 2025 Act's section after it when the year uses that Act.
String taxSectionTitle(TaxSection s, IndiaTaxLimits? limits) {
  final base = switch (s) {
    TaxSection.c80 => '80C',
    TaxSection.ccd1b => '80CCD(1B), NPS',
    TaxSection.d80Self => '80D, you and family',
    TaxSection.d80Parents => '80D, parents',
  };
  if (limits == null || limits.act != 'Income-tax Act 2025') return base;
  final sec = switch (s) {
    TaxSection.c80 => limits.c80Section,
    TaxSection.ccd1b => limits.ccd1bSection,
    TaxSection.d80Self || TaxSection.d80Parents => limits.d80Section,
  };
  return '$base ($sec of the new Act)';
}

String _dateText(CalDate d) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

/// The summary as plain text for the share sheet. [money] formats paise.
String indiaTaxShareText(IndiaTaxSummary s, String Function(int minor) money) {
  final b = StringBuffer()
    ..writeln('India tax summary, ${s.fy.label}')
    ..writeln('$indiaTaxOldRegimeNote $indiaTaxNotAdviceNote');
  for (final sec in TaxSection.values) {
    final x = s.section(sec);
    if (x.lines.isEmpty) continue;
    b.writeln();
    final cap = x.capMinor == null ? '' : ' of ${money(x.capMinor!)}';
    b.writeln(
      '${taxSectionTitle(sec, s.limits)}: ${money(x.countedMinor)}$cap may count',
    );
    for (final l in x.lines) {
      final out = l.leftOut ? ', left out' : '';
      final full = l.enteredMinor == null
          ? ''
          : ' (${money(l.enteredMinor!)} entered)';
      b.writeln(
        '• ${l.title}: ${money(l.amountMinor)}$full, ${l.source.label.toLowerCase()}$out',
      );
    }
  }
  if (s.isEmpty) {
    b
      ..writeln()
      ..writeln('Nothing entered for this year yet.');
  }
  if (s.notes.isNotEmpty) {
    b.writeln();
    for (final n in s.notes) {
      b.writeln(n);
    }
  }
  final l = s.limits;
  if (l != null) {
    b
      ..writeln()
      ..writeln(
        'Limits from ${l.act}, checked ${_dateText(l.checkedOn)}: ${l.sources.first}',
      );
  }
  return b.toString().trimRight();
}
