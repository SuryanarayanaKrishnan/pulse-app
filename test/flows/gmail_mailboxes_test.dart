import 'dart:convert';

import 'package:flutter/rendering.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Flow;
import 'package:pulse/core/network/cloud_access.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/data/mock_repository.dart';
import 'package:pulse/data/providers.dart';
import 'package:pulse/data/statements.dart';
import 'package:pulse/features/auth/session.dart';
import 'package:pulse/features/settings/connections_screen.dart';

import '../qa/harness.dart' show loadRealFonts;
import '../wealth_insurance/gmail_plans/plan_support.dart';
import 'flow_harness.dart';

/// Issue #216: "I signed in with the wrong email. My other email gets the
/// statements." The Gmail Pulse reads is its own choice, apart from the
/// Pulse sign-in: Google always asks which account, Connections shows each
/// connected address and offers "Use a different email", and every
/// connected mailbox is read, with a payment found in two of them counted
/// once.

String _b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');

Map<String, Object?> _mail(String id, DateTime at, String body) => {
  'id': id,
  'internalDate': '${at.millisecondsSinceEpoch}',
  'payload': {
    'mimeType': 'text/plain',
    'headers': [
      {'name': 'From', 'value': 'Emirates NBD <alerts@emiratesnbd.com>'},
      {'name': 'Subject', 'value': 'Transaction alert'},
    ],
    'body': {'data': _b64(body)},
  },
};

String _alert(double amount, String merchant) =>
    'Dear Customer, Purchase of AED ${amount.toStringAsFixed(2)} with Credit '
    'Card ending 1234 at $merchant, DUBAI. If you did not make this '
    'transaction, call 600 54 0000.';

/// One Gmail mailbox, faked at the API (newest first, honours `after:`).
class _Mailbox implements GmailReader {
  final messages = <String, Map<String, Object?>>{};
  var searches = 0;
  void add(Map<String, Object?> m) => messages[m['id']! as String] = m;

  @override
  Future<GmailPage> search(String query, {String? pageToken}) async {
    searches++;
    final a = RegExp(r'after:(\d{4})/(\d{2})/(\d{2})').firstMatch(query)!;
    final after = DateTime.utc(
      int.parse(a[1]!),
      int.parse(a[2]!),
      int.parse(a[3]!),
    );
    final hits =
        messages.values
            .where(
              (m) => !DateTime.fromMillisecondsSinceEpoch(
                int.parse('${m['internalDate']}'),
                isUtc: true,
              ).isBefore(after),
            )
            .toList()
          ..sort(
            (x, y) => '${y['internalDate']}'.compareTo('${x['internalDate']}'),
          );
    return GmailPage([for (final m in hits) m['id']! as String], null);
  }

  @override
  Future<Map<String, Object?>> message(String id) async => messages[id]!;
}

/// Sends each call to the mailbox whose connection the token belongs to.
class _ByToken implements GmailReader {
  _ByToken(this.token, this.boxes);
  final Future<String> Function({bool fresh}) token;
  final Map<String, _Mailbox> boxes;
  @override
  Future<GmailPage> search(String q, {String? pageToken}) async =>
      boxes[await token()]!.search(q, pageToken: pageToken);
  @override
  Future<Map<String, Object?>> message(String id) async =>
      boxes[await token()]!.message(id);
}

EmailConnection _conn(String id, String email) =>
    EmailConnection(id: id, email: email, status: 'active');

/// The Connections screen's repository: Gmail connections only.
class _Repo extends MockPulseRepository {
  _Repo(this.conns) : super(latency: Duration.zero);
  final List<EmailConnection> conns;
  var starts = 0;
  final stopped = <String>[];

  @override
  Future<Uri?> startGmailConnect() async {
    starts++;
    return null;
  }

  @override
  Future<List<EmailConnection>> emailConnections() async => List.of(conns);

  @override
  Future<void> disconnectEmail(String connectionId) async {
    stopped.add(connectionId);
    conns.removeWhere((c) => c.id == connectionId);
  }
}

Future<_Repo> _pumpConnections(
  WidgetTester tester,
  List<EmailConnection> conns, {
  String? signIn = 'surya@pulse.app',
  bool plus = true,
}) async {
  PulseTheme.useGoogleFonts = false;
  final repo = _Repo(conns);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (plus) plusPlan(),
        repositoryProvider.overrideWithValue(repo),
        cloudAccessProvider.overrideWithValue(CloudAccess.ready),
        signedInEmailProvider.overrideWithValue(signIn),
      ],
      child: MaterialApp(
        theme: PulseTheme.light,
        home: const ConnectionsScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return repo;
}

void main() {
  group('Google asks which account', () {
    test('select_account is added, consent and every other value kept', () {
      final u = Uri.parse(
        'https://accounts.google.com/o/oauth2/v2/auth?client_id=abc.apps'
        '&redirect_uri=https%3A%2F%2Fapi.example.com%2Fcb'
        '&scope=openid%20https%3A%2F%2Fwww.googleapis.com%2Fauth%2Fgmail.readonly'
        '&access_type=offline&prompt=consent&state=xyz',
      );
      final out = withGoogleAccountChooser(u);
      expect(out.queryParameters['prompt'], 'consent select_account');
      for (final k in ['client_id', 'redirect_uri', 'scope', 'state']) {
        expect(out.queryParameters[k], u.queryParameters[k], reason: k);
      }
      // The server's own encoding is left alone.
      expect(
        out.query,
        contains('scope=openid%20https%3A%2F%2Fwww.googleapis.com'),
      );
      expect(
        withGoogleAccountChooser(out).queryParameters['prompt'],
        'consent select_account',
        reason: 'asking twice adds nothing',
      );
    });

    test('no prompt yet: one is added; none is dropped', () {
      expect(
        withGoogleAccountChooser(
          Uri.parse('https://accounts.google.com/o/oauth2/auth?state=1'),
        ).queryParameters['prompt'],
        'select_account',
      );
      expect(
        withGoogleAccountChooser(
          Uri.parse('https://accounts.google.com/auth?prompt=none'),
        ).queryParameters['prompt'],
        'select_account',
      );
    });

    test('any other page is left exactly as it is', () {
      final u = Uri.parse('https://api.example.com/gmail/start?x=1');
      expect(withGoogleAccountChooser(u), u);
    });
  });

  group('every connected Gmail is read', () {
    Future<(Flow, Map<String, _Mailbox>, List<EmailConnection>)> open() async {
      final boxes = <String, _Mailbox>{
        'c1': _Mailbox(),
        'c2': _Mailbox(),
        'c3': _Mailbox(),
      };
      final conns = <EmailConnection>[];
      final f = await Flow.open(
        now: dubai(2026, 12, 7, 9),
        overrides: [
          plusPlan(),
          emailConnectionsProvider.overrideWith((ref) async => List.of(conns)),
          gmailFillServiceProvider.overrideWith(
            (ref) => GmailFillService(
              db: ref.watch(localDatabaseProvider)!,
              pipeline: ref.watch(ingestPipelineProvider)!,
              access: (id) async => GmailAccess(
                token: id,
                email: conns.firstWhere((c) => c.id == id).email,
                expiresAt: dubai(2026, 12, 7, 10),
              ),
              readerFor: (t) => _ByToken(t, boxes),
            ),
          ),
        ],
        seed: (f) => f.repo.addCard(
          catalogId: 'enbd-skywards-infinite',
          last4: '1234',
          limit: 20000,
        ),
      );
      return (f, boxes, conns);
    }

    test(
      'the sign-in Gmail and the statements Gmail both fill Pulse; a payment '
      'emailed to both counts once',
      () async {
        final (f, boxes, conns) = await open();
        // Signed in with one address; the bank writes to another.
        conns.add(_conn('c1', 'surya@pulse.app'));
        conns.add(_conn('c2', 'statements@example.com'));
        boxes['c1']!.add(
          _mail('a1', dubai(2026, 12, 5, 13), _alert(45, 'CARREFOUR')),
        );
        boxes['c2']!
          ..add(_mail('b1', dubai(2026, 12, 6, 20), _alert(120, 'NOON.COM')))
          // The same Carrefour alert, sent to both addresses.
          ..add(_mail('b2', dubai(2026, 12, 5, 13), _alert(45, 'CARREFOUR')));

        final fill = f.c.read(gmailFillProvider.notifier);
        await fill.start(force: true);
        f.refresh();
        final txs = await f.c.read(transactionsProvider.future);
        expect(txs.map((t) => t.amount).toList()..sort(), [
          45.0,
          120.0,
        ], reason: 'both mailboxes read, the shared alert once');
        // Two searches each on first connect: the recent six months, then
        // the rest of the year (#428).
        expect(boxes['c1']!.searches, 2);
        expect(boxes['c2']!.searches, 2);

        // A third address connected later: only the new one is read now.
        conns.add(_conn('c3', 'other@example.com'));
        boxes['c3']!.add(
          _mail('c1m', dubai(2026, 12, 6, 9), _alert(30, 'ENOC')),
        );
        await fill.start(force: true);
        f.refresh();
        expect(boxes['c3']!.searches, 2);
        expect(boxes['c1']!.searches, 2, reason: 'read a moment ago');
        expect(boxes['c2']!.searches, 2, reason: 'read a moment ago');
        expect(fill.mailbox, 'other@example.com');
        expect((await f.c.read(transactionsProvider.future)).length, 3);

        // Switched off: no longer read on the next open.
        conns.removeWhere((c) => c.id == 'c1');
        f.setNow(dubai(2026, 12, 7, 15));
        await fill.start();
        expect(boxes['c1']!.searches, 2);
        // One more: only what is new, the year is read already.
        expect(boxes['c2']!.searches, 3);
        expect(
          (await f.c.read(transactionsProvider.future)).length,
          3,
          reason: 'switching a mailbox off keeps what it brought in',
        );
      },
    );
  });

  group('Connections', () {
    testWidgets(
      'shows each connected Gmail by address and offers a different one',
      (tester) async {
        final repo = await _pumpConnections(tester, [
          _conn('c1', 'surya@pulse.app'),
          _conn('c2', 'statements@example.com'),
        ]);
        expect(find.text(mailboxTitle('surya@pulse.app')), findsOneWidget);
        expect(
          find.text(mailboxTitle('statements@example.com')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.textContaining('You sign in to Pulse as surya@pulse.app.'),
          200,
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('connection_gmail_switch')),
          -200,
        );

        // A different Gmail, while the sign-in stays as it is.
        await tester.tap(find.byKey(const Key('connection_gmail_other')));
        await tester.pump();
        expect(repo.starts, 1);

        // The wrong one is switched off on its own.
        await tester.tap(find.byKey(const Key('connection_gmail_switch')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(repo.stopped, ['c1']);
        expect(find.text(mailboxTitle('surya@pulse.app')), findsNothing);
        expect(
          find.text(mailboxTitle('statements@example.com')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('connection_gmail_other')), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets(
      'a long address on a small phone wraps after the @, not mid-word',
      (tester) async {
        // The real typeface: where a line breaks depends on its widths.
        await tester.runAsync(loadRealFonts);
        final family = PulseTheme.testFontFamily;
        PulseTheme.testFontFamily = 'PulseInter';
        addTearDown(() => PulseTheme.testFontFamily = family);
        tester.view.physicalSize = const Size(375, 667) * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        const email = 'bank.statements.uae@example.com';
        await _pumpConnections(tester, [
          _conn('c1', 'surya@pulse.app'),
          _conn('c2', email),
        ]);
        final p = tester.renderObject<RenderParagraph>(
          find.text(mailboxTitle(email)),
        );
        final t = p.text.toPlainText();
        int lineOf(int i) =>
            p.getOffsetForCaret(TextPosition(offset: i), Rect.zero).dy.round();
        final at = t.indexOf('@');
        // Wrapped at all: the start and the end are on different lines.
        expect(lineOf(t.length - 1), greaterThan(lineOf(0)));
        // The name up to the @ on one line, the whole domain on the next.
        expect(lineOf(at), lineOf(0));
        expect(lineOf(at + 2), lineOf(t.length - 1));
        // No row on the screen is cut short with "...".
        final cut = [
          for (final e in find.byType(RichText).evaluate())
            if ((e.renderObject! as RenderParagraph).didExceedMaxLines)
              (e.widget as RichText).text.toPlainText(),
        ];
        expect(cut, isEmpty);
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets('nothing connected: one switch that says you pick the Gmail', (
      tester,
    ) async {
      final repo = await _pumpConnections(tester, const []);
      expect(find.text('Read statement emails'), findsOneWidget);
      expect(find.textContaining('can be a different one'), findsOneWidget);
      expect(find.byKey(const Key('connection_gmail_other')), findsNothing);
      await tester.tap(find.byKey(const Key('connection_gmail_switch')));
      await tester.pump();
      expect(repo.starts, 1);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
