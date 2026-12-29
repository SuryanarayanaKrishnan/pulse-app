import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Test data in this public repo is invented. This fails when a fixture
/// carries a full card number or a real person's full name, so a pasted
/// alert or statement is caught in CI before it is merged.
///
/// Names checked: the repository owner's (read from git, so it is never
/// written here) and any in `PULSE_FIXTURE_PRIVATE_NAMES`
/// (comma-separated, for a local run; never commit the list).
void main() {
  final files = [
    for (final dir in ['test', 'integration_test'])
      if (Directory(dir).existsSync())
        for (final f in Directory(dir).listSync(recursive: true))
          if (f is File && _textFile.hasMatch(f.path)) f,
  ];

  test('fixtures hold no full card numbers', () {
    final hits = <String>[];
    for (final f in files) {
      final text = f.readAsStringSync();
      for (final m in _cardLike.allMatches(text)) {
        final digits = m[0]!.replaceAll(RegExp('[ -]'), '');
        if (_testCards.contains(digits) || _notCards.contains(digits)) continue;
        if (!_luhn(digits)) continue;
        hits.add('${f.path}: ${digits.substring(0, 4)}...');
      }
    }
    expect(
      hits,
      isEmpty,
      reason:
          'Use a published test card number or a masked one '
          '(4111 11xx xxxx 1111) in fixtures',
    );
  });

  test('fixtures hold no real full names', () {
    final names = {..._ownerName(), ..._extraNames()};
    if (names.isEmpty) {
      markTestSkipped('no owner name found and no extra names given');
      return;
    }
    final patterns = [
      for (final n in names)
        RegExp(
          n.split(RegExp(r'\s+')).map(RegExp.escape).join(r'[\s_.,-]+'),
          caseSensitive: false,
        ),
    ];
    final hits = <String>[
      for (final f in files)
        if (patterns.any((p) => p.hasMatch(f.readAsStringSync()))) f.path,
    ];
    expect(
      hits,
      isEmpty,
      reason: 'Replace real names in fixtures with invented ones',
    );
  });

  test('the checks catch what they are meant to', () {
    expect(_luhn('4111111111111111'), isTrue);
    expect(_luhn('4111111111111112'), isFalse);
    expect(_cardLike.hasMatch('card 4000 1234 5678 9010 used'), isTrue);
    expect(_cardLike.hasMatch('ref 202612250930451'), isFalse);
    expect(_splitHandle('SampleOwnerName'), 'Sample Owner Name');
  });
}

final _textFile = RegExp(
  r'\.(dart|json|txt|csv|md|eml|html?|xml|ya?ml|tsv)$',
  caseSensitive: false,
);

// 15 or 16 digits starting like a card (3, 4, 5 or 6), written together
// or in groups of four.
final _cardLike = RegExp(
  r'(?<![0-9])[3-6](?:[0-9]{14,15}|[0-9]{3}(?:[ -][0-9]{4}){3})(?![0-9])',
);

// Published test numbers that payment providers document for testing, and
// invented ones the tests already use.
const _testCards = {
  '5500005555555559',
  '4111111111111111',
  '4242424242424242',
  '4000056655665556',
  '5555555555554444',
  '5105105105105100',
  '378282246310005',
  '371449635398431',
  '6011111111111117',
};

// Invented policy, deposit and mandate numbers in the mail fixtures that
// happen to pass a card's check digit. None is a card number.
const _notCards = {
  '6363358356477752', // deposit account
  '406178527359461', // deposit account
  '6254662928845228', // the digits of a mandate reference
  '3115561102724389', // policy
  '3621099837046734', // policy
  '3220709796404402', // policy
  '660481220093317', // deposit
};

bool _luhn(String digits) {
  var sum = 0;
  for (var i = 0; i < digits.length; i++) {
    var d = digits.codeUnitAt(digits.length - 1 - i) - 48;
    if (i.isOdd) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
  }
  return sum % 10 == 0;
}

/// The owner's name, from the GitHub handle of this repository
/// (`FirstLast` -> `First Last`), when it has two parts or more.
Set<String> _ownerName() {
  var handle = Platform.environment['GITHUB_REPOSITORY_OWNER'] ?? '';
  if (handle.isEmpty) {
    try {
      final r = Process.runSync('git', ['remote', 'get-url', 'origin']);
      final m = RegExp(r'github\.com[:/]([^/]+)/').firstMatch('${r.stdout}');
      handle = m?[1] ?? '';
    } on ProcessException {
      return const {};
    }
  }
  final name = _splitHandle(handle);
  return name.contains(' ') ? {name} : const {};
}

String _splitHandle(String handle) =>
    handle.replaceAllMapped(RegExp('(?<=[a-z])(?=[A-Z])'), (_) => ' ');

Set<String> _extraNames() => {
  for (final n
      in (Platform.environment['PULSE_FIXTURE_PRIVATE_NAMES'] ?? '').split(','))
    if (n.trim().contains(' ')) n.trim(),
};
