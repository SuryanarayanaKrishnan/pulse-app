import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/app_clock.dart';
import 'local/gmail_fill.dart';
import 'providers.dart';
import '../core/demo/demo_gate.dart';

/// Null with sample data or without the on-device ledger.
final gmailFillServiceProvider = Provider<GmailFillService?>((ref) {
  final db = ref.watch(localDatabaseProvider);
  final pipeline = ref.watch(ingestPipelineProvider);
  if (db == null || pipeline == null || DemoGate.isDemo(db)) return null;
  final repo = ref.watch(repositoryProvider);
  return GmailFillService(db: db, pipeline: pipeline, access: repo.gmailAccess);
});

/// A connected mailbox is read again at most this often on app open.
const gmailRefillEvery = Duration(hours: 3);

/// The Gmail fill as the app runs it: started when Gmail is connected (the
/// browser hands back to the app) and on later app opens. Its state is what
/// the fill screen and the Home banner show; null when nothing ran yet.
class GmailFillController extends Notifier<GmailFillProgress?> {
  @override
  GmailFillProgress? build() => null;

  bool _busy = false;

  /// Reads the first connected mailbox. [force] reads it now even if it was
  /// read a moment ago (the person just connected it).
  Future<void> start({bool force = false}) async {
    final svc = ref.read(gmailFillServiceProvider);
    if (svc == null || _busy) return;
    _busy = true;
    try {
      final conns = await ref.read(repositoryProvider).emailConnections();
      final conn = conns.where((c) => c.active).firstOrNull;
      if (conn == null) return;
      if (!force) {
        final last = await svc.lastFilled(conn.email);
        if (last != null &&
            AppClock.now().difference(last) < gmailRefillEvery) {
          return;
        }
      }
      var shownRead = -1;
      await for (final p in svc.run(conn)) {
        state = p;
        // Screens follow the ledger as it fills, one batch at a time.
        if (p.read != shownRead && p.read > 0) {
          shownRead = p.read;
          invalidateWalletFrom(ref);
        }
      }
      invalidateWalletFrom(ref);
      ref.invalidate(emailConnectionsProvider);
    } on Object {
      // Offline or no account: the next app open tries again.
    } finally {
      _busy = false;
    }
  }
}

final gmailFillProvider =
    NotifierProvider<GmailFillController, GmailFillProgress?>(
      GmailFillController.new,
    );
