import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/bugreport/report.dart';
import 'package:pulse/bugreport/transport.dart';
import 'package:pulse/core/theme/theme.dart';
import 'package:pulse/features/capture/report_capture_sheet.dart';

class _Issue extends GithubIssueTransport {
  _Issue() : super(url: 'https://example.test/report');
  final sent = <BugReport>[];
  @override
  Future<SendOutcome> send(BugReport r) async {
    sent.add(r);
    return const SendOutcome.ok(DeliveryMethod.issue);
  }
}

void main() {
  testWidgets(
    'paste a missed text: preview is masked, one tap sends it masked',
    (tester) async {
      PulseTheme.useGoogleFonts = false;
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final issue = _Issue();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [issueTransportProvider.overrideWithValue(issue)],
          child: MaterialApp(
            theme: PulseTheme.light,
            home: const Scaffold(body: ReportMissedTextSheet()),
          ),
        ),
      );
      await tester.enterText(find.byKey(const Key('missed-sender')), 'ADCB');
      await tester.enterText(
        find.byKey(const Key('missed-text')),
        'Thank you for using card ending 4821 for AED 1,250.75 at SPINNEYS',
      );
      await tester.pump();
      final preview = tester.widget<Text>(
        find.byKey(const Key('missed-preview')),
      );
      expect(preview.data, contains('AED 9,999.99'));
      expect(preview.data, isNot(contains('4821')));
      await tester.tap(find.byKey(const Key('missed-send')));
      // Device facts come from plugins that do not answer in tests; the sheet
      // gives up on them after 3 seconds and sends without.
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(issue.sent, hasLength(1));
      expect(issue.sent.single.note, contains('sender: ADCB'));
      expect(issue.sent.single.toMarkdown(), isNot(contains('4821')));
      expect(issue.sent.single.toMarkdown(), isNot(contains('1,250')));
      expect(find.byKey(const Key('missed-result')), findsOneWidget);
    },
  );
}
