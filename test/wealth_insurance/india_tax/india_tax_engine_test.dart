import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/engine/holdings/holding_meta.dart';
import 'package:pulse/core/engine/india_tax.dart';
import 'package:pulse/data/insurance_models.dart';

/// The India tax summary engine (#553). Synthetic data only. Amounts in
/// paise: ₹1 = 100.
const _today = CalDate(2026, 12, 22);
const _fy = IndiaFy(2026);

int r(int rupees) => rupees * 100;

InsurancePolicy _policy(
  String id, {
  PolicyKind kind = PolicyKind.health,
  String currency = 'INR',
  int? premium,
  PremiumFrequency freq = PremiumFrequency.yearly,
  CalDate? start,
  CalDate? renews,
  CalDate? matures,
  int? sum,
  bool employer = false,
}) => InsurancePolicy(
  id: id,
  kind: kind,
  insurer: 'Sample $id',
  currency: currency,
  premiumMinor: premium,
  premiumFrequency: freq,
  startOn: start,
  renewsOn: renews,
  maturesOn: matures,
  sumInsuredMinor: sum,
  employerProvided: employer,
);

ManualHolding _account(
  String id,
  RetirementScheme scheme, {
  int? yearly,
  String currency = 'INR',
  CalDate? opened,
  CalDate? matures,
  String? tier,
}) => ManualHolding(
  id: id,
  kind: RetirementMeta.kind,
  name: '',
  currency: currency,
  meta: RetirementMeta(
    scheme: scheme,
    balanceMinor: r(100000),
    balanceOn: const CalDate(2026, 4, 1),
    yearlyContributionMinor: yearly,
    openedOn: opened,
    maturesOn: matures,
    details: tier == null ? const {} : {'tier': tier},
  ).toJson(),
);

IndiaTaxSummary _sum({
  IndiaFy fy = _fy,
  List<InsurancePolicy> policies = const [],
  Map<String, List<TaxPayment>> linked = const {},
  List<ManualHolding> holdings = const [],
  IndiaTaxPrefs prefs = const IndiaTaxPrefs(),
  CalDate today = _today,
}) => indiaTaxSummary(
  fy: fy,
  policies: policies,
  linked: linked,
  holdings: holdings,
  prefs: prefs,
  today: today,
);

void main() {
  group('financial year', () {
    test('runs 1 April to 31 March', () {
      expect(IndiaFy.of(const CalDate(2027, 3, 31)), const IndiaFy(2026));
      expect(IndiaFy.of(const CalDate(2027, 4, 1)), const IndiaFy(2027));
      expect(IndiaFy.of(const CalDate(2026, 4, 1)), const IndiaFy(2026));
      expect(IndiaFy.of(const CalDate(2026, 3, 31)), const IndiaFy(2025));
      expect(_fy.label, 'FY 2026-27');
      expect(const IndiaFy(2099).label, 'FY 2099-00');
      expect(_fy.start, const CalDate(2026, 4, 1));
      expect(_fy.end, const CalDate(2027, 3, 31));
    });
  });

  group('limits table', () {
    test('every row has a source and a check date, and the numbers', () {
      for (final row in indiaTaxLimitTable) {
        expect(row.sources, isNotEmpty);
        for (final s in row.sources) {
          expect(
            s.startsWith('https://www.incometax.gov.in/') ||
                s.startsWith('https://www.incometaxindia.gov.in/'),
            isTrue,
            reason: s,
          );
        }
        expect(row.c80Minor, r(150000));
        expect(row.ccd1bMinor, r(50000));
        expect(row.d80Minor, r(25000));
        expect(row.d80SeniorMinor, r(50000));
        expect(row.checkupMinor, r(5000));
      }
    });

    test('FY 2025-26 uses the 1961 Act, FY 2026-27 the 2025 Act', () {
      final a = indiaTaxLimitsFor(const IndiaFy(2025));
      expect(a.checked, isTrue);
      expect(a.limits!.c80Section, '80C');
      final b = indiaTaxLimitsFor(_fy);
      expect(b.checked, isTrue);
      expect(b.limits!.act, 'Income-tax Act 2025');
      expect(b.limits!.c80Section, 'Section 123');
    });

    test('a later year borrows the latest row, marked not checked', () {
      final l = indiaTaxLimitsFor(const IndiaFy(2027));
      expect(l.checked, isFalse);
      expect(l.limits!.toYear, 2026);
      final s = _sum(fy: const IndiaFy(2027));
      expect(s.notes.single, contains('not checked yet'));
    });

    test('an earlier year has no limits and totals show uncapped', () {
      expect(indiaTaxLimitsFor(const IndiaFy(2024)).limits, isNull);
      final s = _sum(
        fy: const IndiaFy(2024),
        holdings: [_account('p', RetirementScheme.ppf, yearly: r(200000))],
      );
      final c = s.section(TaxSection.c80);
      expect(c.capMinor, isNull);
      expect(c.countedMinor, r(200000));
      expect(s.notes.single, contains('no limits for FY 2024-25'));
    });
  });

  group('80C', () {
    test('life premium and PPF add up and stop at ₹1,50,000', () {
      final s = _sum(
        policies: [
          _policy(
            'l',
            kind: PolicyKind.lifeTerm,
            premium: r(100000),
            start: const CalDate(2020, 6, 1),
          ),
        ],
        holdings: [_account('p', RetirementScheme.ppf, yearly: r(100000))],
      );
      final c = s.section(TaxSection.c80);
      expect(c.lines, hasLength(2));
      expect(c.totalMinor, r(200000));
      expect(c.capMinor, r(150000));
      expect(c.countedMinor, r(150000));
      expect(c.overCap, isTrue);
    });

    test('a life premium counts up to 10% of the sum assured', () {
      final s = _sum(
        policies: [
          _policy(
            'l',
            kind: PolicyKind.lifeSavings,
            premium: r(60000),
            start: const CalDate(2015, 5, 1),
            sum: r(500000),
          ),
        ],
      );
      final line = s.section(TaxSection.c80).lines.single;
      expect(line.amountMinor, r(50000));
      expect(line.enteredMinor, r(60000));
      expect(line.detail, contains('10% of the cover'));
    });

    test('a policy from before April 2012 uses 20%', () {
      final s = _sum(
        policies: [
          _policy(
            'l',
            kind: PolicyKind.lifeSavings,
            premium: r(60000),
            start: const CalDate(2010, 5, 1),
            sum: r(500000),
          ),
        ],
      );
      final line = s.section(TaxSection.c80).lines.single;
      expect(line.amountMinor, r(60000));
      expect(line.enteredMinor, isNull);
    });

    test('EPF, SSY count; NPS goes to 80CCD(1B), tier 2 never', () {
      final s = _sum(
        holdings: [
          _account('e', RetirementScheme.epf, yearly: r(40000)),
          _account('s', RetirementScheme.ssy, yearly: r(30000)),
          _account('n1', RetirementScheme.nps, yearly: r(70000), tier: '1'),
          _account('n2', RetirementScheme.nps, yearly: r(10000), tier: '2'),
          _account('o', RetirementScheme.other, yearly: r(10000)),
        ],
      );
      final c = s.section(TaxSection.c80);
      expect(c.totalMinor, r(70000));
      expect(
        c.lines.firstWhere((l) => l.holdingId == 'e').detail,
        contains('Only your own share counts'),
      );
      final n = s.section(TaxSection.ccd1b);
      expect(n.lines.single.holdingId, 'n1');
      expect(n.countedMinor, r(50000));
    });

    test('accounts opened after or matured before the year are skipped', () {
      final s = _sum(
        holdings: [
          _account(
            'late',
            RetirementScheme.ppf,
            yearly: r(1000),
            opened: const CalDate(2027, 4, 1),
          ),
          _account(
            'done',
            RetirementScheme.ppf,
            yearly: r(1000),
            matures: const CalDate(2026, 3, 31),
          ),
          _account(
            'edge',
            RetirementScheme.ppf,
            yearly: r(1000),
            opened: const CalDate(2027, 3, 31),
          ),
          _account(
            'aed',
            RetirementScheme.ppf,
            yearly: r(1000),
            currency: 'AED',
          ),
        ],
      );
      expect(s.section(TaxSection.c80).lines.single.holdingId, 'edge');
    });
  });

  group('80D', () {
    test('self and parents each have their own ₹25,000 limit', () {
      final s = _sum(
        policies: [
          _policy('me', premium: r(30000), renews: const CalDate(2027, 1, 5)),
          _policy('pa', premium: r(40000), renews: const CalDate(2026, 9, 1)),
        ],
        prefs: const IndiaTaxPrefs(healthFor: {'pa': HealthFor.parents}),
      );
      final me = s.section(TaxSection.d80Self);
      final pa = s.section(TaxSection.d80Parents);
      expect(me.lines.single.policyId, 'me');
      expect(pa.lines.single.policyId, 'pa');
      expect(me.countedMinor, r(25000));
      expect(pa.countedMinor, r(25000));
    });

    test('a senior citizen raises that group to ₹50,000 only', () {
      final s = _sum(
        policies: [
          _policy('me', premium: r(30000), renews: const CalDate(2027, 1, 5)),
          _policy('pa', premium: r(40000), renews: const CalDate(2026, 9, 1)),
        ],
        prefs: const IndiaTaxPrefs(
          parentsSenior: true,
          healthFor: {'pa': HealthFor.parents},
        ),
      );
      expect(s.section(TaxSection.d80Self).countedMinor, r(25000));
      expect(s.section(TaxSection.d80Parents).capMinor, r(50000));
      expect(s.section(TaxSection.d80Parents).countedMinor, r(40000));
    });

    test('check-ups share ₹5,000 across self and parents', () {
      final s = _sum(
        prefs: const IndiaTaxPrefs(
          manual: [
            ManualTaxItem(
              id: 'a',
              fyStartYear: 2026,
              kind: ManualTaxKind.checkupSelf,
              label: '',
              amountMinor: 400000,
            ),
            ManualTaxItem(
              id: 'b',
              fyStartYear: 2026,
              kind: ManualTaxKind.checkupParents,
              label: '',
              amountMinor: 300000,
            ),
            ManualTaxItem(
              id: 'other-year',
              fyStartYear: 2025,
              kind: ManualTaxKind.checkupParents,
              label: '',
              amountMinor: 300000,
            ),
          ],
        ),
      );
      expect(s.section(TaxSection.d80Self).countedMinor, r(4000));
      expect(s.section(TaxSection.d80Parents).countedMinor, r(1000));
      expect(s.section(TaxSection.d80Parents).totalMinor, r(3000));
    });

    test('a check-up counts within the group limit', () {
      final s = _sum(
        policies: [
          _policy('me', premium: r(24000), renews: const CalDate(2027, 1, 5)),
        ],
        prefs: const IndiaTaxPrefs(
          manual: [
            ManualTaxItem(
              id: 'a',
              fyStartYear: 2026,
              kind: ManualTaxKind.checkupSelf,
              label: 'Annual check',
              amountMinor: 400000,
            ),
          ],
        ),
      );
      final me = s.section(TaxSection.d80Self);
      expect(me.totalMinor, r(28000));
      expect(me.countedMinor, r(25000));
      expect(me.lines.last.title, 'Annual check');
    });

    test('AED, employer paid and motor policies never count', () {
      final s = _sum(
        policies: [
          _policy(
            'aed',
            currency: 'AED',
            premium: r(5000),
            renews: const CalDate(2027, 1, 1),
          ),
          _policy(
            'emp',
            premium: r(5000),
            employer: true,
            renews: const CalDate(2027, 1, 1),
          ),
          _policy(
            'car',
            kind: PolicyKind.motor,
            premium: r(5000),
            renews: const CalDate(2027, 1, 1),
          ),
        ],
      );
      expect(s.isEmpty, isTrue);
    });
  });

  group('premium schedule', () {
    test('quarterly dues inside the year, day clamped at month end', () {
      final p = _policy(
        'q',
        premium: r(1000),
        freq: PremiumFrequency.quarterly,
        start: const CalDate(2025, 11, 30),
      );
      expect(premiumDuesIn(p, _fy), const [
        CalDate(2026, 5, 30),
        CalDate(2026, 8, 30),
        CalDate(2026, 11, 30),
        CalDate(2027, 2, 28),
      ]);
    });

    test('a due on 31 March is in this year, 1 April in the next', () {
      final p = _policy(
        'y',
        premium: r(1000),
        start: const CalDate(2020, 3, 31),
      );
      expect(premiumDuesIn(p, _fy), const [CalDate(2027, 3, 31)]);
      final q = _policy(
        'y2',
        premium: r(1000),
        start: const CalDate(2020, 4, 1),
      );
      expect(premiumDuesIn(q, _fy), const [CalDate(2026, 4, 1)]);
      expect(premiumDuesIn(q, const IndiaFy(2027)), const [
        CalDate(2027, 4, 1),
      ]);
    });

    test(
      'monthly from a renewal date; none before start, none at maturity',
      () {
        final p = _policy(
          'm',
          kind: PolicyKind.lifeSavings,
          premium: r(1000),
          freq: PremiumFrequency.monthly,
          start: const CalDate(2026, 7, 15),
          matures: const CalDate(2026, 12, 15),
        );
        expect(premiumDuesIn(p, _fy), const [
          CalDate(2026, 7, 15),
          CalDate(2026, 8, 15),
          CalDate(2026, 9, 15),
          CalDate(2026, 10, 15),
          CalDate(2026, 11, 15),
        ]);
        final r2 = _policy(
          'r',
          premium: r(1000),
          freq: PremiumFrequency.monthly,
          renews: const CalDate(2027, 2, 1),
        );
        expect(premiumDuesIn(r2, _fy), hasLength(12));
      },
    );

    test('one payment only in its year; no dates means unplaceable', () {
      final single = _policy(
        's',
        kind: PolicyKind.lifeSavings,
        premium: r(1000),
        freq: PremiumFrequency.single,
        start: const CalDate(2026, 6, 1),
      );
      expect(premiumDuesIn(single, _fy), const [CalDate(2026, 6, 1)]);
      expect(premiumDuesIn(single, const IndiaFy(2027)), isEmpty);
      final none = _policy('n', premium: r(1000));
      expect(premiumDuesIn(none, _fy), isNull);
      final s = _sum(policies: [none]);
      expect(s.isEmpty, isTrue);
      expect(s.notes.single, contains('no start or renewal date'));
      expect(premiumDuesIn(_policy('z'), _fy), isEmpty);
    });
  });

  group('linked against expected', () {
    final quarterly = _policy(
      'q',
      premium: r(5000),
      freq: PremiumFrequency.quarterly,
      start: const CalDate(2024, 4, 10),
    );

    test('no payment linked at all: the schedule counts as expected', () {
      final line = _sum(policies: [quarterly])
          .section(TaxSection.d80Self)
          .lines
          .single;
      expect(line.source, TaxSource.expected);
      expect(line.expectedMinor, r(20000));
      expect(line.paidMinor, 0);
    });

    test('linked payments count as paid, future dues as expected', () {
      final s = _sum(
        policies: [quarterly],
        linked: {
          'q': const [
            TaxPayment(date: CalDate(2026, 3, 28), amountMinor: 500000),
            TaxPayment(date: CalDate(2026, 4, 12), amountMinor: 490000),
            TaxPayment(date: CalDate(2026, 7, 10), amountMinor: 500000),
            TaxPayment(date: CalDate(2026, 10, 9), amountMinor: 500000),
          ],
        },
      );
      final line = s.section(TaxSection.d80Self).lines.single;
      // The March payment is in the year before; April, July and October
      // are paid; January 2027 is still ahead.
      expect(line.paidMinor, r(14900));
      expect(line.expectedMinor, r(5000));
      expect(line.source, TaxSource.paidAndExpected);
      expect(line.amountMinor, r(19900));
      expect(s.notes, isEmpty);
    });

    test('a past due with nothing linked is left out with a note', () {
      final s = _sum(
        policies: [quarterly],
        linked: {
          'q': const [
            TaxPayment(date: CalDate(2026, 4, 10), amountMinor: 500000),
          ],
        },
      );
      final line = s.section(TaxSection.d80Self).lines.single;
      expect(line.paidMinor, r(5000));
      expect(line.expectedMinor, r(5000));
      expect(s.notes.single, contains('2 premiums due in FY 2026-27'));
    });

    test('a linked payment not in rupees counts at the policy premium', () {
      final line = _sum(
        policies: [quarterly],
        linked: {
          'q': const [
            TaxPayment(date: CalDate(2026, 4, 10), amountMinor: null),
            TaxPayment(date: CalDate(2026, 7, 10), amountMinor: 500000),
            TaxPayment(date: CalDate(2026, 10, 10), amountMinor: 500000),
          ],
        },
      ).section(TaxSection.d80Self).lines.single;
      expect(line.paidMinor, r(15000));
    });

    test('all paid reads as paid', () {
      final yearly = _policy(
        'y',
        kind: PolicyKind.lifeTerm,
        premium: r(12500),
        start: const CalDate(2023, 6, 15),
      );
      final line = _sum(
        policies: [yearly],
        linked: {
          'y': const [
            TaxPayment(date: CalDate(2026, 6, 14), amountMinor: 1200000),
          ],
        },
      ).section(TaxSection.c80).lines.single;
      expect(line.source, TaxSource.paid);
      expect(line.amountMinor, r(12000));
    });
  });

  test('left out lines stay listed but are not added', () {
    final s = _sum(
      holdings: [
        _account('p', RetirementScheme.ppf, yearly: r(100000)),
        _account('e', RetirementScheme.epf, yearly: r(20000)),
      ],
      prefs: const IndiaTaxPrefs(leftOut: {'holding:e'}),
    );
    final c = s.section(TaxSection.c80);
    expect(c.lines, hasLength(2));
    expect(c.lines.firstWhere((l) => l.holdingId == 'e').leftOut, isTrue);
    expect(c.countedMinor, r(100000));
  });

  group('who sees it', () {
    test('rupees anywhere, or an Indian scheme', () {
      final aed = _policy('a', currency: 'AED');
      expect(
        indiaTaxRelevant(homeCurrency: 'AED', policies: [aed], holdings: []),
        isFalse,
      );
      expect(
        indiaTaxRelevant(homeCurrency: 'INR', policies: [], holdings: []),
        isTrue,
      );
      expect(
        indiaTaxRelevant(
          homeCurrency: 'AED',
          policies: [_policy('i')],
          holdings: [],
        ),
        isTrue,
      );
      expect(
        indiaTaxRelevant(
          homeCurrency: 'AED',
          policies: [],
          holdings: [_account('p', RetirementScheme.ppf, currency: 'AED')],
        ),
        isTrue,
      );
      expect(
        indiaTaxRelevant(
          homeCurrency: 'AED',
          policies: [],
          holdings: [
            _account('g', RetirementScheme.gratuity, currency: 'AED'),
            _account('o', RetirementScheme.other, currency: 'AED'),
          ],
        ),
        isFalse,
      );
    });
  });

  group('saved answers', () {
    test('round trip through JSON', () {
      const p = IndiaTaxPrefs(
        selfSenior: true,
        healthFor: {'x': HealthFor.parents},
        leftOut: {'policy:y'},
        manual: [
          ManualTaxItem(
            id: 'm',
            fyStartYear: 2026,
            kind: ManualTaxKind.c80,
            label: 'School fees',
            amountMinor: 1234500,
          ),
        ],
      );
      final back = IndiaTaxPrefs.fromJson(jsonDecode(jsonEncode(p.toJson())));
      expect(back.selfSenior, isTrue);
      expect(back.parentsSenior, isFalse);
      expect(back.healthFor['x'], HealthFor.parents);
      expect(back.leftOut, {'policy:y'});
      expect(back.manual.single.label, 'School fees');
      expect(back.manual.single.amountMinor, 1234500);
    });

    test('garbage reads as empty, never throws', () {
      expect(IndiaTaxPrefs.fromJson('nope').manual, isEmpty);
      final p = IndiaTaxPrefs.fromJson({
        'manual': [
          {'id': 1},
          {'id': 'a', 'fy': 2026, 'kind': 'zzz', 'amount': 5},
          {'id': 'b', 'fy': 2026, 'kind': 'c80', 'amount': -5},
          {'id': 'c', 'fy': 2026, 'kind': 'c80', 'amount': 5},
        ],
        'healthFor': {'p': 'unknown'},
        'leftOut': [1, 'k'],
      });
      expect(p.manual.single.id, 'c');
      expect(p.healthFor['p'], HealthFor.selfFamily);
      expect(p.leftOut, {'k'});
    });
  });

  test('share text lists totals, sources and the old regime note', () {
    final s = _sum(
      policies: [
        _policy('h', premium: r(18000), renews: const CalDate(2027, 2, 1)),
        _policy('n'),
        _policy('nodate', premium: r(100)),
      ],
      holdings: [_account('p', RetirementScheme.ppf, yearly: r(50000))],
    );
    final text = indiaTaxShareText(s, (m) => 'Rs ${m ~/ 100}');
    expect(text, startsWith('India tax summary, FY 2026-27'));
    expect(text, contains(indiaTaxOldRegimeNote));
    expect(text, contains(indiaTaxNotAdviceNote));
    expect(
      text,
      contains('80C (Section 123 of the new Act): Rs 50000 of Rs 150000'),
    );
    expect(text, contains('• Sample h: Rs 18000, expected'));
    expect(text, contains('yearly amount you entered'));
    expect(text, contains('no start or renewal date'));
    expect(
      text,
      contains('https://www.incometaxindia.gov.in/w/section-123-96'),
    );
    expect(text, isNot(contains('80CCD')));
  });
}
