import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/core/engine/dates.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/data/gmail_fill_providers.dart';
import 'package:pulse/data/local/gmail_fill.dart';
import 'package:pulse/features/statements/gmail_fill_screen.dart';

/// #428: the fill screen says how far back the mailbox is read, while it
/// reads and when it is done.
class _Fill extends GmailFillController {
  _Fill(this.shown);
  final GmailFillProgress shown;

  @override
  GmailFillProgress? build() => null;

  @override
  Future<void> start({bool force = false}) async {
    mailbox = 'me@example.com';
    state = shown;
  }
}

Future<void> _open(WidgetTester tester, GmailFillProgress p) async {
  PulseTheme.useGoogleFonts = false;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [gmailFillProvider.overrideWith(() => _Fill(p))],
      child: MaterialApp(
        theme: PulseTheme.light,
        home: const GmailFillScreen(status: 'connected'),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('while reading: how far back so far', (tester) async {
    await _open(
      tester,
      const GmailFillProgress(
        phase: GmailFillPhase.reading,
        found: 40,
        read: 10,
        lookbackDay: CalDate(2026, 3, 9),
      ),
    );
    expect(
      find.text('Back to March 2026 so far, up to 12 months'),
      findsOneWidget,
    );
  });

  testWidgets('done with the year still partly to read', (tester) async {
    await _open(
      tester,
      const GmailFillProgress(
        phase: GmailFillPhase.done,
        found: 3000,
        read: 3000,
        lookbackDay: CalDate(2026, 2, 1),
      ),
    );
    expect(find.byKey(const Key('gmail_fill_lookback')), findsNothing);
    expect(
      find.text(
        'Read 3000 bank emails, back to February 2026. Older ones, up to a '
        'year back, are read next time.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('done with the full year', (tester) async {
    await _open(
      tester,
      const GmailFillProgress(
        phase: GmailFillPhase.done,
        found: 12,
        read: 12,
        lookbackDay: CalDate(2025, 12, 16),
        lookbackDone: true,
      ),
    );
    expect(
      find.text(
        'All 12 bank emails read, back 12 months. New ones are read each '
        'time you open Pulse.',
      ),
      findsOneWidget,
    );
  });
}
