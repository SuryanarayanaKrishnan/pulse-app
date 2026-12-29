// How a command is compared with what the person meant (labels as in
// docs/VOICE_INTENT.md). Kept apart so tests and the eval share it.
import 'dart:convert';

import 'package:pulse/core/engine/voice_command.dart';
import 'package:pulse/core/engine/voice_entry.dart';
import 'package:pulse/core/engine/voice_words.dart';

VoiceContext contextOfWorld(Map<String, dynamic> w, {required bool hasLast}) =>
    VoiceContext(
      people: (w['people'] as List).cast(),
      goals: (w['goals'] as List).cast(),
      homeCurrency: w['home_currency'] as String,
      hasLast: hasLast,
      cards: [
        for (final c in (w['cards'] as List).cast<Map<String, dynamic>>())
          VoiceCardOption(
            id: c['id'] as String,
            issuer: c['issuer'] as String,
            name: c['name'] as String,
            last4: c['last4'] as String,
          ),
      ],
      accounts: [
        for (final a in (w['accounts'] as List).cast<Map<String, dynamic>>())
          VoiceAccountOption(
            id: a['id'] as String,
            name: a['name'] as String,
            currency: a['currency'] as String,
          ),
      ],
    );

const _intentNames = {
  VoiceIntent.settle: 'settle',
  VoiceIntent.transfer: 'transfer',
  VoiceIntent.payCardBill: 'pay_card_bill',
  VoiceIntent.splitLast: 'split_last',
  VoiceIntent.correctLast: 'correct_last',
  VoiceIntent.deleteLast: 'delete_last',
  VoiceIntent.ask: 'ask',
  VoiceIntent.open: 'open',
  VoiceIntent.appChange: 'app_change',
  VoiceIntent.cancel: 'cancel',
  VoiceIntent.none: 'none',
};
const _harmless = {'ask', 'open', 'cancel', 'none'};

String intentName(VoiceCommand c) => c.intent == VoiceIntent.log
    ? (c.drafts.any((d) => d.income) ? 'log_income' : 'log_expense')
    : _intentNames[c.intent]!;

bool _near(num? a, num? b) =>
    a == null || b == null ? a == b : (a - b).abs() < .011;

/// Same name, whatever the case, spaces or script.
bool sameName(String? a, String? b) {
  if (a == null || b == null) return a == b;
  String k(String s) => voiceKey(s).replaceAll(' ', '');
  if (k(a) == k(b)) return true;
  // "Aster" and "Aster Pharmacy" are one shop.
  final x = voiceKnownShop(a);
  if (x != null && x == voiceKnownShop(b)) return true;
  String o(String s) => voiceKey(s).split(' ').map(voiceOutline).join();
  final same = RegExp('[A-Za-z]').hasMatch(a) == RegExp('[A-Za-z]').hasMatch(b);
  return !same && o(a).length > 2 && o(a) == o(b);
}

bool _names(List<dynamic>? want, List<String> got) {
  final w = [for (final x in want ?? const []) '$x'];
  return w.length == got.length &&
      w.every((x) => got.any((g) => sameName(x, g)));
}

bool _shares(Map<dynamic, dynamic>? want, Map<String, double> got) =>
    want == null ||
    want.length == got.length &&
        want.entries.every(
          (e) => got.entries.any(
            (g) =>
                sameName('${e.key}', g.key) && _near(e.value as num, g.value),
          ),
        );

/// What of the labelled slots is wrong; empty when all are right.
List<String> wrongSlots(Map<String, dynamic> row, VoiceCommand c) {
  final s = row['slots'] as Map<String, dynamic>;
  final bad = <String>[];
  void check(String k, bool ok, Object? got) {
    if (!ok) bad.add('$k=$got');
  }

  switch (row['intent']) {
    case 'log_expense':
      final es = (s['entries'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
      if (es.length != c.drafts.length) return ['entries=${c.drafts.length}'];
      for (final (i, e) in es.indexed) {
        final d = c.drafts[i];
        check('amount', _near(e['amount'] as num?, d.amount), d.amount);
        check(
          'currency',
          (e['currency'] ?? d.currency) == d.currency,
          d.currency,
        );
        if (e.containsKey('merchant')) {
          check(
            'merchant',
            sameName(e['merchant'] as String?, d.merchant),
            d.merchant,
          );
        }
        if (e['category'] != null) {
          check('category', e['category'] == d.categoryId, d.categoryId);
        }
        check('days', (e['days_ago'] ?? 0) == d.daysAgo, d.daysAgo);
        if (e['card'] != null) check('card', e['card'] == d.cardId, d.cardId);
        if (row['clarify'] != 'person') {
          check(
            'people',
            _names(e['people'] as List?, d.splitWith),
            d.splitWith,
          );
        }
        check('paid_by', sameName(e['paid_by'] as String?, d.paidBy), d.paidBy);
        check('shares', _shares(e['shares'] as Map?, d.shares), d.shares);
      }
    case 'log_income':
      final es = (s['entries'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
      if (es.length != c.drafts.length) return ['entries=${c.drafts.length}'];
      for (final (i, e) in es.indexed) {
        final d = c.drafts[i];
        check('amount', _near(e['amount'] as num?, d.amount), d.amount);
        check(
          'currency',
          (e['currency'] ?? d.currency) == d.currency,
          d.currency,
        );
        check('days', (e['days_ago'] ?? 0) == d.daysAgo, d.daysAgo);
        final src = e['source'] as String?;
        if (src != null) {
          final said = '${d.merchant} ${d.note}'.toLowerCase();
          check('source', said.contains(src), said);
        }
      }
    case 'settle':
      check('person', sameName(s['person'] as String?, c.person), c.person);
      check('direction', (s['direction'] == 'in') == c.incoming, c.incoming);
      check('amount', _near(s['amount'] as num?, c.amount), c.amount);
      if (s['currency'] != null) {
        check('currency', s['currency'] == c.currency, c.currency);
      }
    case 'transfer':
      check('amount', _near(s['amount'] as num?, c.amount), c.amount);
      check(
        'currency',
        (s['currency'] ?? c.currency) == c.currency,
        c.currency,
      );
      check('from', s['from'] == c.fromAccountId, c.fromAccountId);
      check('to', s['to'] == c.toAccountId, c.toAccountId);
    case 'pay_card_bill':
      if (s['amount'] == 'full') {
        check('amount', c.fullBill && c.amount == null, c.amount);
      } else if (s['amount'] != null) {
        check('amount', _near(s['amount'] as num?, c.amount), c.amount);
      }
      check('card', s['card'] == c.cardId, c.cardId);
      if (s['from'] != null) {
        check('from', s['from'] == c.fromAccountId, c.fromAccountId);
      }
    case 'split_last':
      check('people', _names(s['people'] as List?, c.people), c.people);
      check('shares', _shares(s['shares'] as Map?, c.shares), c.shares);
    case 'correct_last':
      final w = (s['changes'] as Map? ?? const {}).cast<String, dynamic>();
      final g = c.correction;
      check('amount', _near(w['amount'] as num?, g.amount), g.amount);
      check(
        'merchant',
        sameName(w['merchant'] as String?, g.merchant),
        g.merchant,
      );
      check('category', w['category'] == g.categoryId, g.categoryId);
      check('days', w['days_ago'] == g.daysAgo, g.daysAgo);
      check('card', w['card'] == g.cardId, g.cardId);
      if (w['currency'] != null) {
        check('currency', w['currency'] == g.currency, g.currency);
      }
    case 'ask':
      check('topic', s['topic'] == null || s['topic'] == c.topic, c.topic);
      if (s['merchant'] != null) {
        check(
          'merchant',
          sameName(s['merchant'] as String?, c.merchant),
          c.merchant,
        );
      }
      if (s['category'] != null) {
        check('category', s['category'] == c.categoryId, c.categoryId);
      }
      if (s['period'] != null) {
        check('period', s['period'] == c.period, c.period);
      }
    case 'open':
      check('screen', s['screen'] == c.screen, c.screen);
    case 'app_change':
      check('what', s['what'] == c.changeWhat, c.changeWhat);
      if (s['name'] != null) {
        check(
          'name',
          sameName(s['name'] as String?, c.changeName),
          c.changeName,
        );
      }
      if (s['amount'] != null) {
        check('amount', _near(s['amount'] as num?, c.amount), c.amount);
      }
  }
  return bad;
}

/// Some sentences have more than one right reading (`also_ok`: whole other
/// labels). The one nearest to [c] is scored; the main label wins ties.
Map<String, dynamic> _closest(Map<String, dynamic> label, VoiceCommand c) {
  final all = [
    label,
    for (final o in (label['also_ok'] as List? ?? const []).cast<Map>())
      {...label, 'clarify': null, ...o.cast<String, dynamic>()},
  ];
  int score(Map<String, dynamic> r) =>
      ((c.ask != null) == (r['clarify'] != null) ? 4 : 0) +
      (r['intent'] != intentName(c)
          ? 0
          : wrongSlots(r, c).isEmpty
          ? 3
          : 2);
  var best = label;
  for (final r in all) {
    if (score(r) > score(best)) best = r;
  }
  return best;
}

const _labels = {'merchant', 'category', 'source', 'topic', 'period', 'name'};

class VoiceTally {
  final _by = <String, Map<String, int>>{};
  final failures = <String>[];

  void add(Map<String, dynamic> label, VoiceCommand c, List<String> heard) {
    final row = _closest(label, c);
    final want = row['intent'] as String, got = intentName(c);
    final clarify = row['clarify'] as String?;
    final asks = c.ask != null;
    // Asking what was meant, with the right meaning among the choices, has
    // not got the intent wrong; it is counted as asked needlessly.
    final intentRight = want == got;
    final bad = intentRight ? wrongSlots(row, c) : <String>['intent=$got'];
    final whole = bad.isEmpty && asks == (clarify != null);
    // Something would be saved or changed that was not asked for.
    final wrong =
        !asks &&
        !_harmless.contains(got) &&
        (!intentRight || clarify != null || bad.isNotEmpty);
    // The part of those where nothing at all should have been saved, or as a
    // different kind of thing.
    final wrongKind =
        !asks && !_harmless.contains(got) && (!intentRight || clarify != null);
    for (final l in ['${row['lang']}', 'ALL']) {
      final m = _by[l] ??= {};
      void n(String k, bool v) => m[k] = (m[k] ?? 0) + (v ? 1 : 0);
      n('n', true);
      n('intent', intentRight);
      n('whole', whole);
      n('wrong', wrong);
      n('wrongKind', wrongKind);
      // The money facts: the kind, amount, currency, day, people, card and
      // accounts, whatever the shop is called or filed under.
      n(
        'money',
        intentRight &&
            asks == (clarify != null) &&
            bad.every((b) => _labels.contains(b.split('=').first)),
      );
      n('clear', clarify == null);
      n('needless', clarify == null && asks);
      n('unclear', clarify != null);
      n('asked', clarify != null && asks);
    }
    if (!whole) {
      failures.add(
        jsonEncode({
          'id': row['id'],
          'lang': row['lang'],
          'text': row['text'],
          if (heard.length > 1 || heard.first != row['text']) 'heard': heard,
          'want': want,
          'slots': row['slots'],
          'clarify': clarify,
          'got': got,
          'ask': c.ask?.name,
          'confidence': double.parse(c.confidence.toStringAsFixed(2)),
          'bad': bad,
          if (wrong) 'WRONG_ACTION': true,
        }),
      );
    }
  }

  String table() {
    String pc(int a, int b) =>
        b == 0 ? '-' : '${(100 * a / b).toStringAsFixed(1)}% ($a/$b)';
    final b = StringBuffer(
      '| lang | intent right | money facts right | whole command right | '
      'wrong action | '
      'of these, wrong kind | asked needlessly | asked when needed |\n'
      '|---|---|---|---|---|---|---|---|\n',
    );
    for (final e
        in _by.entries
            .where((e) => e.key != 'ALL')
            .followedBy(_by.entries.where((e) => e.key == 'ALL'))) {
      final m = e.value;
      final n = m['n']!;
      b.writeln(
        '| ${e.key} | ${pc(m['intent']!, n)} | '
        '${pc(m['money']!, n)} | ${pc(m['whole']!, n)} | '
        '${pc(m['wrong']!, n)} | ${pc(m['wrongKind']!, n)} | '
        '${pc(m['needless']!, m['clear']!)} | '
        '${pc(m['asked']!, m['unclear']!)} |',
      );
    }
    return '$b';
  }
}
