import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/splitshare/split_share.dart';
import 'package:pulse/share/relay_transport.dart';

void main() {
  final key = Uint8List.fromList(List.generate(32, (i) => i * 3));
  SplitInvite inv({String name = 'Flat 4B 🏠', String member = 'Ali'}) =>
      SplitInvite(
        channel: '0123456789abcdef0123456789abcdef',
        key: key,
        groupId: 'g${'a' * 32}',
        memberId: 'm${'b' * 32}',
        memberName: member,
        groupName: name,
      );

  group('invite code', () {
    test('round-trips, also from inside a forwarded message', () {
      final code = inv().encode();
      expect(code, startsWith('PULSE-SP1-'));
      for (final text in [
        code,
        code.toLowerCase(),
        'Hi Ali, join us.\n\n$code\n',
        '[12/3, 9:41] Surya: Hi Ali...\n$code',
      ]) {
        final d = SplitInvite.find(text) ?? SplitInvite.decode(text);
        expect(d.channel, inv().channel);
        expect(d.key, key);
        expect(d.groupId, inv().groupId);
        expect(d.memberId, inv().memberId);
        expect(d.memberName, 'Ali');
        expect(d.groupName, 'Flat 4B 🏠');
      }
    });

    test('a typo or a cut code is caught, never half-read', () {
      final code = inv().encode();
      final typo = code.replaceRange(20, 21, code[20] == 'A' ? 'B' : 'A');
      expect(() => SplitInvite.decode(typo), throwsFormatException);
      expect(
        () => SplitInvite.decode(code.substring(0, code.length - 6)),
        throwsFormatException,
      );
      expect(SplitInvite.find('PULSE-HH1-AAAAA-BBBBB'), isNull);
      expect(SplitInvite.find('no code here'), isNull);
    });

    test('long names are cut, not refused', () {
      final d = SplitInvite.decode(
        inv(name: 'x' * 200, member: 'y' * 90).encode(),
      );
      expect(d.groupName.length, 40);
      expect(d.memberName.length, 40);
    });
  });

  group('the bridge swaps "me" for my real id, and back', () {
    final cfg = SplitShareConfig(
      groupId: 'g1',
      channel: '0123456789abcdef0123456789abcdef',
      key: Uint8List.fromList([]),
      me: 'mSURYA',
      myName: 'Surya',
    );

    test(
      'out: ids inside participants and shares, my name, no private columns',
      () {
        final row = exportSplitRow('expenses', 'e1', {
          'title': 'Dinner',
          'paid_by': 'me',
          'amount_minor': 12000,
          'participants': '["me","mALI"]',
          'shares': '{"me":4000,"mALI":8000}',
          'date_ms': 1,
          'transaction_id': 'tx_secret',
          'phone': '+971500000000',
        }, cfg);
        expect(row['paid_by'], 'mSURYA');
        expect(row['participants'], '["mSURYA","mALI"]');
        expect(row['shares'], '{"mSURYA":4000,"mALI":8000}');
        expect(row.containsKey('transaction_id'), isFalse);
        expect(row.containsKey('phone'), isFalse);
        final me = exportSplitRow('members', 'me', {
          'name': 'You',
          'color': 1,
          'joined': false,
        }, cfg);
        expect(me['name'], 'Surya');
        expect(me['joined'], isTrue);
      },
    );

    test('in: my id becomes "me" again', () {
      final row = importSplitRow('settlements', {
        'from': 'mALI',
        'to': 'mSURYA',
        'amount_minor': 100,
        'evil': 'x',
      }, cfg);
      expect(row, {'from': 'mALI', 'to': 'me', 'amount_minor': 100});
    });
  });

  test('relay token: derived from the key, stable, never the key', () async {
    final a = await shareToken(key);
    expect(a, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(await shareToken(key), a);
    expect(await shareToken(List.filled(32, 1)), isNot(a));
    expect(a.contains(key.map((b) => b.toRadixString(16)).join()), isFalse);
  });
}
