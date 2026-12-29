/// Weighs a whole bank message: did money move, and which way (#706).
///
/// The wordings in `sms_parser.dart` are exact, and silent about a sentence
/// nobody wrote down. This is the second opinion: a small model learned from
/// some 6,500 made-up messages, in which every word and its neighbours vote
/// for "nothing moved", "out" or "in". It is asked only where the wordings
/// have no answer or a weak one, and never says how much or whose money.
///
/// Runs on the phone, no network. Weights: `tool/train_message_sense.py`,
/// which must split words exactly as [senseWords] does.
///
/// Pure Dart, no Flutter and no I/O.
library;

import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:math' as math;
import 'dart:typed_data';

import 'message_sense_weights.dart';
import 'types.dart';

class MessageSense {
  const MessageSense(this.nothing, this.out, this.came);

  /// Shares of one: no money moved, it left, it arrived.
  final double nothing, out, came;

  double get moved => 1 - nothing;

  /// Which way, given that it moved, and how sure.
  Direction get way => out >= came ? Direction.debit : Direction.credit;
  double get waySure {
    final both = out + came;
    return both == 0 ? 0 : math.max(out, came) / both;
  }

  static MessageSense of(String text) {
    final w = senseWords(text);
    final seen = <int>{};
    void add(String s) => seen.add(_crc32(s) & (_slots - 1));
    for (var i = 0; i < w.length; i++) {
      add('u ${w[i]}');
      if (i + 1 < w.length) add('b ${w[i]} ${w[i + 1]}');
      if (i + 2 < w.length) add('t ${w[i]} ${w[i + 1]} ${w[i + 2]}');
    }
    final at = w.indexOf('AMT');
    if (at >= 0) {
      for (var k = math.max(0, at - 6); k < math.min(w.length, at + 7); k++) {
        add('${k < at ? 'l' : 'r'} ${w[k]}');
      }
    }
    for (final a in w.take(8)) {
      add('f $a');
    }
    final z = [0.0, 0.0, 0.0];
    for (final s in seen) {
      for (var c = 0; c < 3; c++) {
        z[c] += _weights[s * 3 + c];
      }
    }
    final by = seen.isEmpty ? 0.0 : senseScale / math.sqrt(seen.length);
    for (var c = 0; c < 3; c++) {
      z[c] = z[c] * by + senseBias[c];
    }
    final top = z.reduce(math.max);
    final e = [for (final x in z) math.exp(x - top)];
    final sum = e[0] + e[1] + e[2];
    return MessageSense(e[0] / sum, e[1] / sum, e[2] / sum);
  }

  @override
  String toString() =>
      'nothing ${nothing.toStringAsFixed(2)}, out ${out.toStringAsFixed(2)}, '
      'in ${came.toStringAsFixed(2)}';
}

const _slots = 1 << 15;

final Int8List _weights = Int8List.sublistView(
  Uint8List.fromList(ZLibDecoder().convert(base64.decode(senseWeights))),
);
final Set<String> _common = senseCommon.trim().split(' ').toSet();

final _space = RegExp(r'[ \t\r\n\u00a0]+');
final _greeting = RegExp(
  r'\b(?:dear|hi|hello|hey|assalamu alaikum)\b[^,!:\n]{0,40}[,!:]',
  caseSensitive: false,
);
final _bank = RegExp(
  r'\b(?:emirates nbd|emirates islamic|mashreq neo|mashreq|first abu dhabi bank|fab|adcb|'
  r'abu dhabi commercial bank|dib|dubai islamic bank|adib|rakbank|cbd|commercial bank of dubai|'
  r'hsbc uae|hsbc uk|hsbc|sharjah islamic bank|sib|standard chartered|wio bank|wio|liv|ajman bank|'
  r'nbf|al hilal|dubai first|citibank|citi|hdfc bank|icici bank|sbi|state bank of india|axis bank|'
  r'kotak mahindra bank|kotak bank|kotak|federal bank|idfc first bank|canara bank|enbd)\b',
  caseSensitive: false,
);
final _name = RegExp(r"\b[A-Z][A-Za-z.&']+(?: +[A-Z][A-Za-z.&']+){1,5}");
final _masked = RegExp(
  r'[x*#\u2022\u00b7]{2,}[ \-]?[0-9]*|\b[0-9]*[x*#\u2022]+[0-9]+',
);
final _sum = RegExp(
  r'(?:aed|inr|rs\.?|usd|eur|gbp|dhs?\.?|\u20b9|sar) ?-?[0-9][0-9,]*(?:\.[0-9]+)?|'
  r'\b[0-9][0-9,]*(?:\.[0-9]+)? ?(?:aed|inr|usd|eur|gbp)\b',
);
final _number = RegExp(r'[0-9][0-9,./:\-]*');
final _token = RegExp(r"[a-z']+|[.!?:+\-]|[A-Z]+");

/// The words that vote: who was paid, which bank, which account, how much and
/// when are masked, so only how the bank puts it is left.
List<String> senseWords(String text) {
  final t = text
      .replaceAll('\u2019', "'")
      .replaceAll(_space, ' ')
      .replaceAll(_greeting, ' ')
      .replaceAll(_bank, ' bankname ')
      .replaceAllMapped(
        _name,
        (m) => m[0]!.split(_space).any((w) => _common.contains(w.toLowerCase()))
            ? m[0]!
            : ' somename ',
      )
      .toLowerCase()
      .replaceAll(_masked, ' ACCT ')
      .replaceAll(_sum, ' AMT ')
      .replaceAll(_number, ' N ');
  return [for (final m in _token.allMatches(t)) m[0]!];
}

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = c.isOdd ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});
int _crc32(String s) {
  var c = 0xFFFFFFFF;
  for (final b in utf8.encode(s)) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}
