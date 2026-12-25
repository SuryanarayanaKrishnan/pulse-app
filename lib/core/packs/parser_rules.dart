import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

import '../engine/institutions.dart';
import '../engine/sms_parser.dart';
import '../engine/types.dart';

/// One bank-text wording from the `parser_rules` content pack
/// (`pulse-api/data/packs/parser_rules.json`, docs/CONTENT.md there):
/// `{"institution": "enbd", "direction": "debit", "pattern": "you spent {AMT} at {M} on card {L4}"}`.
class RemoteSmsRule {
  const RemoteSmsRule(this.institution, this.pattern, this.direction);
  final String institution;
  final String pattern;

  /// Null: infer from the wording.
  final Direction? direction;

  /// A rule is usable only when it names an institution and has an amount
  /// placeholder. Anything else is ignored, never an error.
  static RemoteSmsRule? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final inst = raw['institution'];
    final pat = raw['pattern'];
    if (inst is! String ||
        inst.isEmpty ||
        pat is! String ||
        !pat.contains('{AMT}') ||
        packPatternProblem(pat, maxLength: maxSmsPatternLength) != null) {
      return null;
    }
    final dir = switch (raw['direction']) {
      'debit' => Direction.debit,
      'credit' => Direction.credit,
      _ => null,
    };
    return RemoteSmsRule(inst, pat, dir);
  }
}

/// Rules in [pack] that compile. Bad entries are skipped.
List<(RemoteSmsRule, Template)> compileSmsRules(Map<String, Object?>? pack) {
  final out = <(RemoteSmsRule, Template)>[];
  for (final raw in _capped(pack?['sms'], maxSmsRules)) {
    final rule = RemoteSmsRule.tryParse(raw);
    if (rule == null) continue;
    try {
      out.add((rule, tpl(rule.pattern, rule.direction)));
    } on Object {
      continue; // a pattern that is not a valid expression
    }
  }
  return out;
}

/// Hands the pack's wordings to the matching bank parsers. Idempotent: each
/// call replaces what the previous one added. Rules for a bank the app has no
/// parser for are ignored. Returns how many rules were applied.
int applyParserRules(ParserRegistry registry, Map<String, Object?>? pack) {
  final byBank = <String, List<Template>>{};
  for (final (rule, t) in compileSmsRules(pack)) {
    byBank.putIfAbsent(rule.institution, () => []).add(t);
  }
  for (final key in registry.institutionKeys) {
    final p = registry.get(key);
    if (p is SmsParser) p.setRemoteTemplates(byBank[key] ?? const []);
  }
  var applied = 0;
  for (final e in byBank.entries) {
    if (registry.get(e.key) is SmsParser) applied += e.value.length;
  }
  final ignores = compileIgnoreRules(pack);
  registry.setRemoteIgnores(ignores);
  final senders = <String, List<String>>{};
  for (final raw in _capped(pack?['senders'], maxSenderRules)) {
    if (raw is! Map) continue;
    final inst = raw['institution'], id = raw['sender'];
    if (inst is String && id is String && id.length <= 40) {
      senders.putIfAbsent(inst, () => []).add(id);
    }
  }
  institutions.setRemoteSenders(senders);
  // `email_domains`: {"institution": "enbd", "domain": "emiratesnbd.ae"}, a
  // bank that starts emailing from a new address is read without an app build.
  final domains = <String, List<String>>{};
  for (final raw in _capped(pack?['email_domains'], maxEmailDomainRules)) {
    if (raw is! Map) continue;
    final inst = raw['institution'], d = raw['domain'];
    if (inst is String && d is String && d.length <= 80) {
      domains.putIfAbsent(inst, () => []).add(d);
    }
  }
  institutions.setRemoteEmailDomains(domains);
  return applied + ignores.length + senders.length + domains.length;
}

/// `ignore` entries: `{"pattern": "...", "sender": "optional regex"}`. A
/// message whose text matches is never logged (promo, telco, new notice
/// wording). Bad or oversized patterns are skipped.
List<(RegExp?, RegExp)> compileIgnoreRules(Map<String, Object?>? pack) {
  final out = <(RegExp?, RegExp)>[];
  for (final raw in _capped(pack?['ignore'], maxIgnoreRules)) {
    if (raw is! Map) continue;
    final pat = raw['pattern'], snd = raw['sender'];
    if (pat is! String ||
        pat.isEmpty ||
        packPatternProblem(pat, maxLength: maxIgnorePatternLength) != null) {
      continue;
    }
    if (snd is String &&
        snd.isNotEmpty &&
        packPatternProblem(snd, maxLength: maxSenderPatternLength) != null) {
      continue;
    }
    try {
      out.add((
        snd is String && snd.isNotEmpty
            ? RegExp(snd, caseSensitive: false)
            : null,
        RegExp(pat, caseSensitive: false),
      ));
    } on Object {
      continue;
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Limits on expressions that come from a pack. Bundled templates are written
// in the app and are not held to these; pack expressions are, so every
// expression the parser runs stays quick on long messages.

/// Longest `sms` pattern, before placeholders are expanded.
const maxSmsPatternLength = 600;

/// Longest `ignore` pattern.
const maxIgnorePatternLength = 400;

/// Longest `ignore` sender pattern.
const maxSenderPatternLength = 120;

/// Most rules read from one list in a pack; the rest are skipped.
const maxSmsRules = 500;
const maxIgnoreRules = 300;
const maxSenderRules = 500;
const maxEmailDomainRules = 500;

/// Deepest group nesting allowed in a pack expression.
const maxGroupDepth = 4;

/// Most open-ended repeats (`*`, `+`, `{n,}`) in one pack expression; each
/// placeholder counts as one.
const maxOpenRepeats = 8;

/// Highest repeat count allowed in `{n}` / `{n,m}`.
const maxRepeatCount = 200;

const _placeholderNames = ['{AMT}', '{M}', '{L4}', '{DATE}'];

Iterable<Object?> _capped(Object? list, int max) =>
    list is List ? list.take(max) : const [];

/// Why [pattern] is refused as a pack expression, or null when it is within
/// the limits: length, group nesting, repeat counts, no repeat applied to
/// something that already repeats (such as `(a+)+`), and no back references.
/// Placeholders (`{AMT}`, `{M}`, `{L4}`, `{DATE}`) count as one item that
/// repeats inside.
String? packPatternProblem(String pattern, {int maxLength = 600}) {
  if (pattern.length > maxLength) return 'longer than $maxLength characters';

  // One frame per open group: does anything inside it repeat?
  final frames = <bool>[false];
  var openRepeats = 0;
  var i = 0;
  // The item just closed, which a following quantifier applies to.
  bool? lastItemRepeats;

  String? quantifier() {
    // Returns a problem, updates frames, and advances i past the quantifier.
    if (i >= pattern.length) return null;
    final c = pattern[i];
    int? max;
    var isQuantifier = false;
    var open = false;
    if (c == '*' || c == '+') {
      isQuantifier = true;
      open = true;
      i++;
    } else if (c == '?') {
      isQuantifier = true;
      max = 1;
      i++;
    } else if (c == '{') {
      final m = RegExp(r'\{(\d+)(,(\d*))?\}').matchAsPrefix(pattern, i);
      if (m != null) {
        isQuantifier = true;
        final lo = int.parse(m.group(1)!);
        final hasComma = m.group(2) != null;
        final hiText = m.group(3) ?? '';
        if (lo > maxRepeatCount) return 'repeat count over $maxRepeatCount';
        if (hasComma && hiText.isEmpty) {
          open = true;
        } else {
          max = hasComma ? int.parse(hiText) : lo;
          if (max > maxRepeatCount) return 'repeat count over $maxRepeatCount';
        }
        i += m.group(0)!.length;
      }
    }
    if (!isQuantifier) return null;
    if (lastItemRepeats == null) return 'quantifier with nothing before it';
    // A lazy marker after a quantifier changes nothing here.
    if (i < pattern.length && pattern[i] == '?') i++;
    final repeats = open || (max != null && max > 1);
    if (open) openRepeats++;
    if (repeats && lastItemRepeats == true) return 'a repeat inside a repeat';
    if (repeats) frames[frames.length - 1] = true;
    return null;
  }

  while (i < pattern.length) {
    final c = pattern[i];
    lastItemRepeats = null;
    if (c == '\\') {
      if (i + 1 >= pattern.length) return 'ends with a lone backslash';
      final n = pattern[i + 1];
      if (RegExp(r'[1-9]').hasMatch(n) || n == 'k') return 'back reference';
      i += 2;
      lastItemRepeats = false;
    } else if (c == '[') {
      // Character class: skip to its closing bracket.
      var j = i + 1;
      if (j < pattern.length && pattern[j] == '^') j++;
      if (j < pattern.length && pattern[j] == ']') j++;
      while (j < pattern.length && pattern[j] != ']') {
        j += pattern[j] == '\\' ? 2 : 1;
      }
      if (j >= pattern.length) return 'unclosed character class';
      i = j + 1;
      lastItemRepeats = false;
    } else if (c == '(') {
      frames.add(false);
      if (frames.length - 1 > maxGroupDepth) {
        return 'groups nested deeper than $maxGroupDepth';
      }
      i++;
      // Group kinds: (?:...), (?=...), (?!...), (?<=...), (?<!...), (?<name>...).
      final kind = RegExp(r'\?(?::|=|!|<=|<!|<[A-Za-z][A-Za-z0-9]*>)')
          .matchAsPrefix(pattern, i);
      if (kind != null) {
        i += kind.group(0)!.length;
      } else if (i < pattern.length && pattern[i] == '?') {
        return 'unknown group kind';
      }
      continue;
    } else if (c == ')') {
      if (frames.length == 1) return 'unbalanced parenthesis';
      final inner = frames.removeLast();
      if (inner) frames[frames.length - 1] = true;
      i++;
      lastItemRepeats = inner;
    } else if (c == '{' &&
        _placeholderNames.any((p) => pattern.startsWith(p, i))) {
      final p = _placeholderNames.firstWhere((p) => pattern.startsWith(p, i));
      i += p.length;
      openRepeats++;
      frames[frames.length - 1] = true;
      lastItemRepeats = true;
    } else if (c == '*' || c == '+' || c == '?') {
      return 'quantifier with nothing before it';
    } else {
      i++;
      lastItemRepeats = false;
    }
    final problem = quantifier();
    if (problem != null) return problem;
    if (openRepeats > maxOpenRepeats) {
      return 'more than $maxOpenRepeats open-ended repeats';
    }
  }
  if (frames.length != 1) return 'unbalanced parenthesis';
  return null;
}

/// Long, repetitive texts that make a slow expression show itself. Each ends
/// with a character no wording expects, so a pattern has to give up on it.
@visibleForTesting
List<String> probeTexts() {
  const n = 2500;
  return [
    for (final c in const ['a', 'A', '1', ' ', '.', ',', '-', '*', 'x1 '])
      '${c * (n ~/ c.length)}!',
    '${'AED 1,234.56 at SHOP 12 on card x1234 ' * 60}!',
    '${'Purchase of AED 10.00 ' * 100}\u0000',
  ];
}

/// Runs every expression in a `parser_rules` [pack] over [probeTexts] in a
/// separate isolate and reports whether all of them finished within
/// [budget]. A pack that does not finish in time is not used, so the
/// parser never runs an expression that would hang on a long message. On
/// platforms without isolates only the static limits apply.
Future<bool> parserRulesRunInTime(
  Map<String, Object?> pack, {
  Duration budget = const Duration(seconds: 4),
}) async {
  if (kIsWeb) return true;
  final String encoded;
  try {
    encoded = jsonEncode(pack);
  } on Object {
    return false;
  }
  final result = ReceivePort();
  final errors = ReceivePort();
  Isolate? isolate;
  try {
    isolate = await Isolate.spawn(
      _probeEntry,
      [result.sendPort, encoded],
      onError: errors.sendPort,
      errorsAreFatal: true,
    );
    final done = Completer<bool>();
    result.listen((m) {
      if (!done.isCompleted) done.complete(m == true);
    });
    errors.listen((_) {
      if (!done.isCompleted) done.complete(false);
    });
    return await done.future.timeout(budget, onTimeout: () => false);
  } on Object {
    return false;
  } finally {
    isolate?.kill(priority: Isolate.immediate);
    result.close();
    errors.close();
  }
}

void _probeEntry(List<Object?> args) {
  final reply = args[0]! as SendPort;
  final pack = Map<String, Object?>.from(jsonDecode(args[1]! as String) as Map);
  final texts = probeTexts();
  for (final (_, t) in compileSmsRules(pack)) {
    for (final s in texts) {
      t.pattern.hasMatch(s);
    }
  }
  for (final (sender, body) in compileIgnoreRules(pack)) {
    for (final s in texts) {
      sender?.hasMatch(s);
      body.hasMatch(s);
    }
  }
  reply.send(true);
}
