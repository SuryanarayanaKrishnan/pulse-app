import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/features/statements/gmail_fill_screen.dart';

/// Issue #494: adding a second Gmail that Google would not let in. The link
/// back to Pulse must not start reading the mailbox already connected, or
/// the screen reads "Pulse is filled in, from the first address" as if the
/// second one worked.
class _Fill extends GmailFillController {
  static var starts = 0;

  @override
  GmailFillProgress? build() => null;

  @override
  Future<void> start({bool force = false}) async {
    starts++;
    mailbox = 'first@example.com';
    state = const GmailFillProgress(phase: GmailFillPhase.done);
  }
}

Future<void> _open(WidgetTester tester, GmailFillScreen screen) async {
  PulseTheme.useGoogleFonts = false;
  _Fill.starts = 0;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [gmailFillProvider.overrideWith(_Fill.new)],
      child: MaterialApp(theme: PulseTheme.light, home: screen),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  group('GmailFillScreen link status (#494)', () {
    testWidgets('connected: reading starts', (tester) async {
      await _open(tester, const GmailFillScreen(status: 'connected'));
      expect(_Fill.starts, 1);
      expect(find.text('Pulse is filled in'), findsOneWidget);
    });

    testWidgets('opened without a status (from Home): reading starts', (
      tester,
    ) async {
      await _open(tester, const GmailFillScreen());
      expect(_Fill.starts, 1);
    });

    for (final (label, screen) in [
      ('failed', const GmailFillScreen(status: 'failed')),
      ('an unknown status', const GmailFillScreen(status: 'error')),
      (
        "Google's access_denied",
        const GmailFillScreen(status: 'connected', error: 'access_denied'),
      ),
      ('an error alone', const GmailFillScreen(error: 'access_denied')),
    ]) {
      testWidgets('$label: nothing is read and the tester list is named', (
        tester,
      ) async {
        await _open(tester, screen);
        expect(_Fill.starts, 0, reason: 'the first mailbox is not re-read');
        expect(find.text('Gmail is not connected'), findsOneWidget);
        expect(find.byKey(const Key('gmail_fill_mailbox')), findsNothing);
        expect(
          find.textContaining('only for approved testers'),
          findsOneWidget,
        );
        expect(find.text('Try again'), findsOneWidget);
      });
    }
  });
}
