import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/splitshare/split_share.dart';
import 'package:pulse/core/utils/app_clock.dart';
import 'package:pulse/data/local/split_share_store.dart';
import 'package:pulse/data/local/splits_store.dart' show NewGroupMember;
import 'package:pulse/data/models.dart';
import 'package:pulse/data/providers.dart';

import '../qa/harness.dart';
import 'flow_harness.dart' show dubai;

/// A group shared with friends: its sheet offers "Leave group" (with Undo)
/// in place of "Delete group", and "Delete for everyone" only on the phone
/// that made it (surya, 2026-12-13).
void main() {
  Future<(QaApp, SplitGroup)> open(
    WidgetTester tester, {
    required bool made,
  }) async {
    final prev = AppClock.source;
    AppClock.source = () => dubai(2026, 12, 5, 9);
    addTearDown(() => AppClock.source = prev);
    final app = await launchApp(tester, data: QaData.empty, location: '/home');
    final repo = app.container.read(repositoryProvider);
    final g = await app.real(() async {
      final g = await repo.createSplitGroup(
        name: 'Flat 4B',
        members: const [NewGroupMember(name: 'Ali')],
      );
      await SplitShareConfigStore(app.container.read(localDatabaseProvider)!)
          .save(
            SplitShareConfig(
              groupId: g.id,
              channel: '0' * 32,
              key: Uint8List(32),
              me: 'm${'1' * 32}',
              myName: 'Surya',
              made: made,
            ),
          );
      return g;
    });
    invalidateLedgerIn(app.container);
    await app.settle();
    await app.go('/group/${g.id}');
    await tester.tap(find.byKey(const Key('group-edit')));
    await app.settle(4);
    return (app, g);
  }

  Future<List<SplitGroup>> groups(QaApp app) =>
      app.real(() => app.container.read(repositoryProvider).splitGroups());

  Future<void> tapKey(WidgetTester tester, String key) async {
    final f = find.byKey(Key(key));
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
  }

  testWidgets('a friend who joined can leave, not delete', (tester) async {
    final (app, _) = await open(tester, made: false);
    await qaGuard(app, () async {
      expect(find.byKey(const Key('edit-group-leave')), findsOneWidget);
      expect(find.byKey(const Key('edit-group-delete')), findsNothing);
      expect(find.byKey(const Key('edit-group-delete-all')), findsNothing);
    });
    await shutDown(tester);
  });

  testWidgets('the maker can leave or delete for everyone', (tester) async {
    final (app, _) = await open(tester, made: true);
    await qaGuard(app, () async {
      expect(find.byKey(const Key('edit-group-leave')), findsOneWidget);
      expect(find.byKey(const Key('edit-group-delete-all')), findsOneWidget);
      expect(find.byKey(const Key('edit-group-delete')), findsNothing);
      await tapKey(tester, 'edit-group-delete-all');
      await app.settle(2);
      expect(find.textContaining('every phone in the group'), findsOneWidget);
      expect(find.textContaining('cannot be undone'), findsOneWidget);
    });
    await shutDown(tester);
  });

  testWidgets('leave after a question, then Undo brings it back', (
    tester,
  ) async {
    final (app, g) = await open(tester, made: false);
    await qaGuard(app, () async {
      await tapKey(tester, 'edit-group-leave');
      await app.settle(2);
      expect(find.textContaining('The others keep the group'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirm_leave_group')));
      await app.settle(8);
      expect(await groups(app), isEmpty);
      expect(find.textContaining('You left Flat 4B'), findsOneWidget);
      final action = tester.widget<SnackBarAction>(find.byType(SnackBarAction));
      await app.real(() async => action.onPressed());
      await app.settle(8);
      expect((await groups(app)).single.id, g.id);
    });
    await shutDown(tester);
  });
}
