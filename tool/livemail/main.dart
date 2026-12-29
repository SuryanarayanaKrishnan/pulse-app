// Entry point for .github/workflows/live-mail-android.yml (#755). A mail
// alert on a real Android emulator must reach the ledger with Pulse closed:
// Notification access > MailAlerts.kt > WorkManager > a Dart engine without a
// screen > the same read as an app open. Only Gmail itself is made up here.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/local/database.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/local/gmail_lookback.dart';
import 'package:pulse/data/local/open.dart';
import 'package:pulse/data/mail_background.dart';
import 'package:pulse/data/mail_trigger.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';
import 'package:workmanager/workmanager.dart';

const _conn = EmailConnection(
  id: 'c1',
  email: 'me@example.com',
  status: 'active',
);

void _say(String s) => debugPrint('LIVE-MAIL $s');

int _no(String id) => int.parse(id.substring(1));

/// The mailbox holds as many bank emails as the test script has "sent":
/// `setprop debug.livemail.n 3` means three, for AED 101, 102 and 103.
class _Box implements GmailReader, GmailHistoryReader {
  Future<int> _sent() async {
    final r = await Process.run('getprop', ['debug.livemail.n']);
    return int.tryParse('${r.stdout}'.trim()) ?? 0;
  }

  @override
  Future<String?> historyId() async => '${await _sent()}';
  @override
  Future<GmailHistory?> addedSince(String mark) async {
    final seen = int.parse(mark);
    final sent = await _sent();
    return GmailHistory(
      added: {for (var i = seen + 1; i <= sent; i++) 'm$i'},
      mark: '$sent',
    );
  }

  @override
  Future<GmailPage> search(String query, {String? pageToken}) async =>
      GmailPage([for (var i = await _sent(); i > 0; i--) 'm$i'], null);
  @override
  Future<Map<String, Object?>> message(String id) async => {
    'id': id,
    'internalDate': '${DateTime.now().millisecondsSinceEpoch}',
    'payload': {
      'mimeType': 'text/plain',
      'headers': [
        {'name': 'From', 'value': 'Emirates NBD <alerts@emiratesnbd.com>'},
        {'name': 'Subject', 'value': 'Transaction alert'},
      ],
      'body': {
        'data': base64Url.encode(
          utf8.encode(
            'Dear Customer, Purchase of AED ${100 + _no(id)}.00 with Credit Card '
            'ending 1234 at SHOP${_no(id)}, DUBAI.',
          ),
        ),
      },
    },
  };
}

List<Override> _fake(PulseDatabase db) => [
  emailConnectionsProvider.overrideWith((ref) async => const [_conn]),
  gmailFillServiceProvider.overrideWith(
    (ref) => GmailFillService(
      db: db,
      pipeline: ref.watch(ingestPipelineProvider)!,
      access: (_) async => GmailAccess(
        token: 't',
        email: _conn.email,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
      readerFor: (_) => _Box(),
    ),
  ),
];

Future<void> _report(String what) async {
  final db = await openEncryptedDatabase(background: false);
  try {
    final rows = await db.select(db.transactions).get();
    final raw = await db.select(db.rawIngests).get();
    final leaked = raw.any((r) => r.payload.contains('ALERTWORDS'));
    _say(
      '$what amounts=${[for (final t in rows) t.amountMinor ~/ 100]..sort()} '
      'alertTextKept=$leaked',
    );
  } finally {
    await db.close();
  }
}

@pragma('vm:entry-point')
void liveMailDispatcher() {
  Workmanager().executeTask((task, input) async {
    if (task != mailCheckTaskId) return true;
    _say('RUN $task');
    final ok = await runBackgroundMailRefresh(
      check: MailCheck.alert,
      overrides: _fake,
    );
    await _report('DONE ok=$ok');
    return ok;
  });
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Workmanager().initialize(liveMailDispatcher);
  final db = await openEncryptedDatabase(background: false);
  final now = DateTime.now().toUtc();
  await db.putSetting(
    GmailFillService.syncedKey(_conn.email),
    now.toIso8601String(),
  );
  await db.putSetting(
    GmailLookback.key(_conn.email),
    GmailLookback.targetFor(now).toIso(),
  );
  if (await db.setting(GmailFillService.historyKey(_conn.email)) == null) {
    await db.putSetting(GmailFillService.historyKey(_conn.email), '0');
  }
  await db.close();
  await SharedPrefsKvStore().write(mailBackgroundKey, '1');
  await const MailTriggerPlatform().setConnected(true);
  runApp(const ColoredBox(color: Color(0xFF2F5D50)));
  _say('READY');
}
