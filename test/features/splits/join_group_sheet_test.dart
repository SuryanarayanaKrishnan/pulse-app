import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/analytics/analytics.dart';
import 'package:pulse/core/network/cloud_access.dart';
import 'package:pulse/core/splitshare/split_share.dart';
import 'package:pulse/core/sync/sync_state.dart';
import 'package:pulse/core/sync/sync_transport.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/features/splits/share_group.dart';
import 'package:pulse/share/split_share_providers.dart';

/// The friend's side of an invite: they copied the WhatsApp message, open
/// Join, see who they will join as, tap once, land in the group.
void main() {
  testWidgets('copied message: one tap joins as the right person', (t) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = PulseDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final server = MemorySyncTransport();
    final c = ProviderContainer(
      overrides: [
        databaseHolderProvider.overrideWith(() => DatabaseHolder(db)),
        analyticsProvider.overrideWithValue(NoopAnalytics()),
        cloudAccessProvider.overrideWithValue(CloudAccess.ready),
        splitShareTransportProvider.overrideWithValue((_, _) => server),
        splitShareStateProvider.overrideWithValue(
          (_) => MemorySyncStateStore(),
        ),
      ],
    );
    addTearDown(c.dispose);

    final inv = SplitInvite(
      channel: '0123456789abcdef0123456789abcdef',
      key: List.generate(32, (i) => i),
      groupId: 'g${'1' * 32}',
      memberId: 'm${'2' * 32}',
      memberName: 'Ali',
      groupName: 'Flat 4B',
    );
    final message = inviteMessage(inv, 'Surya');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? <String, dynamic>{'text': message}
          : null,
    );

    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          theme: PulseTheme.light,
          routerConfig: GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (context, _) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () => showJoinGroupSheet(context),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
              GoRoute(
                path: '/group/:id',
                builder: (_, s) =>
                    Scaffold(body: Text('group ${s.pathParameters['id']}')),
              ),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();

    expect(find.text('Join Flat 4B as Ali'), findsOneWidget);
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('join-group')));
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await t.pump();
      }
    });
    await t.pumpAndSettle();
    expect(find.text('group ${inv.groupId}'), findsOneWidget);

    final g = await t.runAsync(() => (db.select(db.splitGroups)).getSingle());
    expect(g!.name, 'Flat 4B');
    final cfg = await t.runAsync(
      () => c.read(splitShareServiceProvider)!.config(inv.groupId),
    );
    expect(cfg!.me, inv.memberId);
    expect(cfg.myName, 'Ali');
  });
}
