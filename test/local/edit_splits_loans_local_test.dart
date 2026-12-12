import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/splitshare/split_share.dart';
import 'package:pulse/data/api/api_exception.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/split_share_store.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';

import 'local_repository_test.dart' show rig;

/// Editing what the app keeps about splits and loans (surya, 2026-12-12):
/// rename or delete a group, rename or remove a person, and every loan term.
void main() {
  Matcher apiCode(String code) =>
      isA<ApiException>().having((e) => e.code, 'code', code);

  group('split groups', () {
    test('rename and new emoji; a blank name is refused', () async {
      final r = await rig();
      final g = await r.repo.createSplitGroup(name: 'Trip', emoji: '✈️');
      await r.repo.updateSplitGroup(g.id, name: ' Oman trip ', emoji: '🏖️');
      final got = (await r.repo.splitGroups()).single;
      expect(got.name, 'Oman trip');
      expect(got.emoji, '🏖️');
      await expectLater(
        r.repo.updateSplitGroup(g.id, name: '  ', emoji: '🏖️'),
        throwsA(apiCode('invalid')),
      );
      expect((await r.repo.splitGroups()).single.name, 'Oman trip');
    });

    test('delete takes the group off the list; restore brings it back with '
        'its expenses', () async {
      final r = await rig();
      final g = await r.repo.createSplitGroup(
        name: 'Flat',
        members: const [NewGroupMember(name: 'Ali')],
      );
      final ali = g.members.last.id;
      await r.repo.addSplitExpense(
        g.id,
        SplitExpense(
          id: 'e1',
          title: 'Rent',
          paidBy: 'me',
          amount: 100,
          participants: ['me', ali],
          date: DateTime(2026, 3, 1),
        ),
      );
      await r.repo.deleteSplitGroup(g.id);
      expect(await r.repo.splitGroups(), isEmpty);
      await expectLater(
        r.repo.updateSplitGroup(g.id, name: 'X', emoji: '👥'),
        throwsA(apiCode('not_found')),
      );
      await r.repo.restoreSplitGroup(g.id);
      final back = (await r.repo.splitGroups()).single;
      expect(back.name, 'Flat');
      expect(back.expenses.single.title, 'Rent');
      expect(back.members.map((m) => m.name), ['You', 'Ali']);
    });

    test('a group shared with friends is not deleted', () async {
      final r = await rig();
      final g = await r.repo.createSplitGroup(name: 'Shared');
      await SplitShareConfigStore(r.db).save(
        SplitShareConfig(
          groupId: g.id,
          channel: '0' * 32,
          key: Uint8List(32),
          me: 'm-abc',
          myName: 'Me',
        ),
      );
      await expectLater(
        r.repo.deleteSplitGroup(g.id),
        throwsA(apiCode('group_shared')),
      );
      expect((await r.repo.splitGroups()).single.id, g.id);
    });
  });

  group('split members', () {
    test('rename a person; you stay You', () async {
      final r = await rig();
      final g = await r.repo.createSplitGroup(
        name: 'G',
        members: const [NewGroupMember(name: 'Ali')],
      );
      final ali = g.members.last.id;
      await r.repo.renameSplitMember(g.id, ali, ' Ali Hassan ');
      expect(
        (await r.repo.splitGroups()).single.members.last.name,
        'Ali Hassan',
      );
      await expectLater(
        r.repo.renameSplitMember(g.id, 'me', 'Boss'),
        throwsA(apiCode('invalid')),
      );
      await expectLater(
        r.repo.renameSplitMember(g.id, ali, ' '),
        throwsA(apiCode('invalid')),
      );
    });

    test('someone in nothing can be removed', () async {
      final r = await rig();
      final g = await r.repo.createSplitGroup(
        name: 'G',
        members: const [
          NewGroupMember(name: 'Ali'),
          NewGroupMember(name: 'Sara'),
        ],
      );
      final sara = g.members.last.id;
      await r.repo.removeSplitMember(g.id, sara);
      expect((await r.repo.splitGroups()).single.members.map((m) => m.name), [
        'You',
        'Ali',
      ]);
    });

    test(
      'you, someone who owes, and someone in past entries all stay',
      () async {
        final r = await rig();
        final g = await r.repo.createSplitGroup(
          name: 'G',
          members: const [
            NewGroupMember(name: 'Ali'),
            NewGroupMember(name: 'Sara'),
          ],
        );
        final ali = g.members[1].id;
        final sara = g.members[2].id;
        await expectLater(
          r.repo.removeSplitMember(g.id, 'me'),
          throwsA(apiCode('invalid')),
        );
        await r.repo.addSplitExpense(
          g.id,
          SplitExpense(
            id: 'e1',
            title: 'Dinner',
            paidBy: 'me',
            amount: 100,
            participants: ['me', ali],
            date: DateTime(2026, 3, 1),
          ),
        );
        await expectLater(
          r.repo.removeSplitMember(g.id, ali),
          throwsA(apiCode('member_unsettled')),
        );
        // Sara paid me back for something earlier: settled, but in history.
        await r.repo.addSplitExpense(
          g.id,
          SplitExpense(
            id: 'e2',
            title: 'Taxi',
            paidBy: sara,
            amount: 0,
            participants: [sara],
            date: DateTime(2026, 3, 2),
          ),
        );
        await expectLater(
          r.repo.removeSplitMember(g.id, sara),
          throwsA(apiCode('member_in_history')),
        );
        expect((await r.repo.splitGroups()).single.members, hasLength(3));
      },
    );

    test('someone who joined on their own phone stays', () async {
      final r = await rig();
      final g = await r.repo.createSplitGroup(
        name: 'G',
        members: const [NewGroupMember(name: 'Ali')],
      );
      final ali = g.members.last.id;
      await (r.db.update(r.db.splitMembers)..where((t) => t.id.equals(ali)))
          .write(const SplitMembersCompanion(onPulse: Value(true)));
      await expectLater(
        r.repo.removeSplitMember(g.id, ali),
        throwsA(apiCode('member_joined')),
      );
    });
  });

  group('loan terms', () {
    test(
      'a new loan has no terms yet; every term saves and reads back',
      () async {
        final r = await rig();
        final a = await r.repo.addAsset(
          name: 'Car loan',
          kind: AssetKind.liability,
          value: 40000,
        );
        final empty = await r.repo.loanDetails(a.id);
        expect(empty, isNotNull);
        expect(empty!.kind, LoanKind.other);
        expect(empty.lender, isNull);
        expect(empty.principal, isNull);

        await r.repo.saveLoanDetails(
          a.id,
          LoanDetails(
            kind: LoanKind.auto,
            lender: ' ADCB ',
            principal: 60000,
            interestRatePct: 3.99,
            monthlyPayment: 1250.5,
            nextDueOn: DateTime(2026, 4, 1),
            endDate: DateTime(2029, 12, 1),
          ),
        );
        final d = (await r.repo.loanDetails(a.id))!;
        expect(d.kind, LoanKind.auto);
        expect(d.lender, 'ADCB');
        expect(d.principal, 60000);
        expect(d.interestRatePct, closeTo(3.99, 1e-9));
        expect(d.monthlyPayment, 1250.5);
        expect(d.nextDueOn, DateTime(2026, 4, 1));
        expect(d.endDate, DateTime(2029, 12, 1));

        final row = await (r.db.select(
          r.db.liabilities,
        )..where((t) => t.id.equals(a.id))).getSingle();
        expect(row.kind, 'auto_loan');
        expect(row.interestRateBps, 399);
        expect(row.emiMinor, 125050);
        expect(row.principalMinor, 6000000);
        expect(row.nextDueOn, '2026-04-01');
        expect(row.endDate, '2029-12-01');
        // The balance is still the asset's own value.
        expect(row.outstandingMinor, 4000000);
      },
    );

    test('empty fields clear terms', () async {
      final r = await rig();
      final a = await r.repo.addAsset(
        name: 'Loan',
        kind: AssetKind.liability,
        value: 1000,
      );
      await r.repo.saveLoanDetails(
        a.id,
        LoanDetails(
          kind: LoanKind.personal,
          lender: 'Dad',
          interestRatePct: 1,
          nextDueOn: DateTime(2026, 5, 1),
        ),
      );
      await r.repo.saveLoanDetails(
        a.id,
        const LoanDetails(kind: LoanKind.personal, lender: ' '),
      );
      final d = (await r.repo.loanDetails(a.id))!;
      expect(d.lender, isNull);
      expect(d.interestRatePct, isNull);
      expect(d.nextDueOn, isNull);
    });

    test('negative amounts and rates over 100% are refused', () async {
      final r = await rig();
      final a = await r.repo.addAsset(
        name: 'Loan',
        kind: AssetKind.liability,
        value: 1000,
      );
      await expectLater(
        r.repo.saveLoanDetails(
          a.id,
          const LoanDetails(kind: LoanKind.other, principal: -1),
        ),
        throwsA(apiCode('invalid_loan')),
      );
      await expectLater(
        r.repo.saveLoanDetails(
          a.id,
          const LoanDetails(kind: LoanKind.other, interestRatePct: 450),
        ),
        throwsA(apiCode('invalid_loan')),
      );
    });

    test('things that are not loans have no terms', () async {
      final r = await rig();
      final gold = await r.repo.addAsset(
        name: 'Gold',
        kind: AssetKind.gold,
        value: 1000,
      );
      expect(await r.repo.loanDetails(gold.id), isNull);
      expect(await r.repo.loanDetails('nope'), isNull);
      await expectLater(
        r.repo.saveLoanDetails('nope', const LoanDetails(kind: LoanKind.other)),
        throwsA(apiCode('not_found')),
      );
    });
  });
}
