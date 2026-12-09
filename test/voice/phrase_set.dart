// The voice phrase set (test/voice/phrases/phrases.tsv): what people say when
// they log a payment, and what each must save as. Shared by the text test
// and the audio scorer.
import 'dart:io';

import 'package:pulse/core/engine/voice_entry.dart';

const phrasePeople = ['KP', 'Ali', 'Rahul', 'Sara', 'Fatima', 'Arjun'];

class Phrase {
  Phrase(List<String> c)
    : id = c[0],
      text = c[1],
      amount = double.parse(c[2]),
      merchant = c[3],
      split = c[4].isEmpty ? const [] : c[4].split(','),
      paidBy = c[5].isEmpty ? null : c[5],
      days = c[6].isEmpty ? 0 : int.parse(c[6]),
      category = c[7].isEmpty ? null : c[7];
  final String id, text, merchant;
  final double amount;
  final List<String> split;
  final String? paidBy, category;
  final int days;

  /// Null when [d] saves as this phrase should; else what is wrong.
  String? check(VoiceDraft d) {
    final bad = <String>[];
    if (d.amount != amount || d.currency != 'AED') {
      bad.add('amount ${d.amount} ${d.currency}');
    }
    final m = key(d.merchant ?? '');
    final want = key(merchant);
    if (merchant != '-' &&
        (m.isEmpty || !(m.contains(want) || want.contains(m)))) {
      bad.add('merchant ${d.merchant}');
    }
    final got = d.splitWith.map(key).toList()..sort();
    final exp = split.map(key).toList()..sort();
    if (got.join(',') != exp.join(',')) bad.add('split ${d.splitWith}');
    if (key(d.paidBy ?? '') != key(paidBy ?? ''))
      bad.add('paid by ${d.paidBy}');
    if (d.daysAgo != days) bad.add('days ${d.daysAgo}');
    if (category != null && d.categoryId != category) {
      bad.add('category ${d.categoryId}');
    }
    return bad.isEmpty ? null : bad.join('; ');
  }
}

String key(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

List<Phrase> loadPhrases() => File('test/voice/phrases/phrases.tsv')
    .readAsLinesSync()
    .skip(1)
    .where((l) => l.trim().isNotEmpty)
    .map(
      (l) => Phrase([...l.split('\t'), ...List.filled(8, '')].take(8).toList()),
    )
    .toList();
