import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/features/tour/nudge_picker.dart';
import 'package:pulse/features/tour/nudges.dart' show nudges;

const _icon = IconData(0xe000);
const _day = 24 * 60 * 60 * 1000;
const _t0 = 1800000000000; // a fixed "now" for these tests

Nudge _q(String id, {bool Function(NudgeSignals)? relevant}) => Nudge(
  id: id,
  icon: _icon,
  title: id,
  body: id,
  route: '/$id',
  relevant: relevant,
);

final _cap = Nudge(
  id: 'cap',
  icon: _icon,
  title: 'cap',
  body: 'cap',
  route: '/which',
  contextOnly: true,
  perMoment: true,
  trigger: (s) => s.capNear == null
      ? null
      : NudgeMoment('${s.capNear!.cardId}@${s.capNear!.cycle}'),
);

final _home = Nudge(
  id: 'home',
  icon: _icon,
  title: 'home',
  body: 'home',
  route: '/home-hold',
  relevant: (s) => s.inHousehold == false,
  trigger: (s) => s.inHousehold == false && s.splitPayments60d >= 2
      ? const NudgeMoment('splits')
      : null,
);

const _spotA = Nudge(
  id: 'spotA',
  icon: _icon,
  title: 'a',
  body: 'a',
  route: '/a',
  spotlight: true,
);
const _spotB = Nudge(
  id: 'spotB',
  icon: _icon,
  title: 'b',
  body: 'b',
  route: '/b',
  spotlight: true,
);

final _all = [_cap, _q('one'), _q('two'), _home, _spotA, _spotB];

const _capSignal = NudgeSignals(
  capNear: CapNearSignal(
    cardId: 'sib',
    title: 'SIB Cashback',
    cycle: '2026-12-01',
  ),
);

NudgePick? _pick({
  NudgeSignals signals = const NudgeSignals(),
  Map<String, NudgeRecord> records = const {},
  Map<String, int> opened = const {},
  int? lastMs,
  int? lastSpotlightMs,
  int now = _t0,
  List<Nudge>? all,
}) => pickNudge(
  all: all ?? _all,
  signals: signals,
  records: records,
  opened: opened,
  lastMs: lastMs,
  lastSpotlightMs: lastSpotlightMs,
  now: now,
);

Map<String, NudgeRecord> _shown(List<String> ids, {int at = _t0}) => {
  for (final id in ids) id: const NudgeRecord().shown(at).dismiss(at),
};

void main() {
  group('ordering and gap', () {
    test('the queue is offered in order', () {
      expect(_pick()?.id, 'one');
      expect(_pick(records: _shown(['one']))?.id, 'two');
    });

    test('nothing within 6 hours of the last card', () {
      expect(_pick(lastMs: _t0 - 5 * 60 * 60 * 1000), isNull);
      expect(_pick(lastMs: _t0 - 6 * 60 * 60 * 1000)?.id, 'one');
    });

    test('a card whose feature does not apply is skipped', () {
      final all = [_q('x', relevant: (_) => false), _q('y')];
      expect(_pick(all: all)?.id, 'y');
    });
  });

  group('contextual cards jump the queue', () {
    test('a cap nearly used comes before the queue', () {
      final p = _pick(signals: _capSignal);
      expect(p?.id, 'cap');
      expect(p?.kind, NudgeKind.contextual);
    });

    test('still one card at a time and the gap still applies', () {
      expect(_pick(signals: _capSignal, lastMs: _t0 - 1000), isNull);
    });

    test('the cap card shows once per card per cycle', () {
      final rec = const NudgeRecord().shown(_t0, moment: 'sib@2026-12-01');
      expect(
        _pick(signals: _capSignal, records: {'cap': rec})?.id,
        'one',
        reason: 'same card, same cycle: not again',
      );
      const next = NudgeSignals(
        capNear: CapNearSignal(
          cardId: 'sib',
          title: 'SIB',
          cycle: '2027-01-01',
        ),
      );
      expect(_pick(signals: next, records: {'cap': rec})?.id, 'cap');
    });

    test('two dismissals in a row turn the cap card off', () {
      final rec = const NudgeRecord()
          .shown(_t0, moment: 'a')
          .dismiss(_t0)
          .shown(_t0, moment: 'b')
          .dismiss(_t0);
      const next = NudgeSignals(
        capNear: CapNearSignal(cardId: 'x', title: 'X', cycle: 'c'),
      );
      expect(_pick(signals: next, records: {'cap': rec})?.id, 'one');
    });

    test('split payments with no household bring Household forward', () {
      const s = NudgeSignals(inHousehold: false, splitPayments60d: 2);
      expect(_pick(signals: s)?.id, 'home');
      expect(_pick(signals: s)?.kind, NudgeKind.contextual);
      // In a household already: never.
      const inside = NudgeSignals(inHousehold: true, splitPayments60d: 5);
      expect(
        _pick(signals: inside, records: _shown(['one', 'two']))?.id,
        'spotA',
      );
      // Unknown yet (still loading): nothing fires on a guess.
      const unknown = NudgeSignals(splitPayments60d: 5);
      expect(_pick(signals: unknown)?.id, 'one');
    });
  });

  group('coming back', () {
    test('a dismissed card returns once after 21 days', () {
      final recs = _shown(['one', 'two']);
      final s = const NudgeSignals(inHousehold: true);
      // Queue done: spotlight instead.
      expect(
        _pick(signals: s, records: recs, now: _t0 + 20 * _day)?.id,
        'spotA',
      );
      expect(_pick(signals: s, records: recs, now: _t0 + 21 * _day)?.id, 'one');
    });

    test('not if the feature was opened since', () {
      final recs = _shown(['one', 'two', 'spotA', 'spotB']);
      final s = const NudgeSignals(inHousehold: true);
      expect(
        _pick(
          signals: s,
          records: recs,
          opened: {'one': _t0 + _day},
          now: _t0 + 30 * _day,
        )?.id,
        'two',
      );
    });

    test('fresh cards come before returning ones', () {
      final recs = _shown(['one']);
      expect(_pick(records: recs, now: _t0 + 40 * _day)?.id, 'two');
    });

    test('at most two showings ever', () {
      final twice = const NudgeRecord()
          .shown(_t0)
          .dismiss(_t0)
          .shown(_t0 + 22 * _day)
          .dismiss(_t0 + 22 * _day);
      expect(nudgeCanShow(_q('one'), twice, now: _t0 + 400 * _day), isFalse);
    });

    test('a tapped card never returns', () {
      final tapped = const NudgeRecord().shown(_t0).tap();
      expect(nudgeCanShow(_q('one'), tapped, now: _t0 + 400 * _day), isFalse);
    });

    test('a card shown and ignored counts as waved away when shown', () {
      final ignored = const NudgeRecord().shown(_t0);
      expect(nudgeCanShow(_q('one'), ignored, now: _t0 + 20 * _day), isFalse);
      expect(nudgeCanShow(_q('one'), ignored, now: _t0 + 21 * _day), isTrue);
    });

    test('an old "seen" flag counts as dismissed at time 0', () {
      const old = NudgeRecord.fromOldSeen;
      expect(nudgeCanShow(_q('one'), old, now: _t0), isTrue);
      final again = old.shown(_t0).dismiss(_t0);
      expect(nudgeCanShow(_q('one'), again, now: _t0 + 400 * _day), isFalse);
    });

    test('records survive a round trip through storage', () {
      final r = const NudgeRecord().shown(5, moment: 'm1').dismiss(7).tap();
      final back = NudgeRecord.decode(r.encode())!;
      expect(back.shows, 1);
      expect(back.tapped, isTrue);
      expect(back.lastShownMs, 5);
      expect(back.dismissedMs, 7);
      expect(back.moments, {'m1'});
      expect(NudgeRecord.decode('not json'), isNull);
    });
  });

  group('Did you know', () {
    final done = _shown(['one', 'two']);
    const s = NudgeSignals(inHousehold: true);

    test('only when nothing else is due', () {
      final p = _pick(signals: s, records: done);
      expect(p?.id, 'spotA');
      expect(p?.kind, NudgeKind.spotlight);
      expect(_pick(records: const {})?.kind, NudgeKind.queue);
    });

    test('at most once every 5 days', () {
      final recs = {
        ...done,
        ..._shown(['spotA']),
      };
      expect(
        _pick(signals: s, records: recs, lastSpotlightMs: _t0 - 4 * _day),
        isNull,
      );
      expect(
        _pick(signals: s, records: recs, lastSpotlightMs: _t0 - 5 * _day)?.id,
        'spotB',
      );
    });
  });

  test('every real nudge has a unique id and a route', () {
    final ids = {for (final n in nudges) n.id};
    expect(ids.length, nudges.length);
    for (final n in nudges) {
      expect(n.route, startsWith('/'));
    }
    final ask = nudges.firstWhere((n) => n.id == 'ask_pulse');
    // The + menu is gone: Ask Pulse is a row on Home and a choice under the
    // arrow of the button at the bottom.
    expect(ask.body, contains('Ask Pulse on Home'));
    expect(ask.body, isNot(contains('+')));
  });

  test('the real cap card names the card and the next step', () {
    final cap = nudges.firstWhere((n) => n.id == 'cap_near');
    final m = cap.trigger!(_capSignal)!;
    expect(m.body, contains('SIB Cashback'));
    expect(m.body, contains('Which card should I use?'));
    expect(m.key, 'sib@2026-12-01');
  });
}
