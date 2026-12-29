import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/bugreport/annotate.dart';
import 'package:pulse/bugreport/bug_report_sheet.dart';
import 'package:pulse/bugreport/report.dart';
import 'package:pulse/bugreport/transport.dart';
import 'package:pulse/core/theme/theme.dart';

const _device = DeviceSnapshot(
  appVersion: '1.2.0',
  build: '42',
  platform: 'android',
  osVersion: 'Android 14',
  locale: 'en-AE',
  theme: 'light',
  route: '/home',
);

class _Fake implements BugReportTransport {
  _Fake(this.method, {this.ok = true});
  @override
  final DeliveryMethod method;
  @override
  bool get available => true;
  final bool ok;
  final sent = <BugReport>[];
  @override
  Future<SendOutcome> send(BugReport r) async {
    sent.add(r);
    return ok ? SendOutcome.ok(method) : SendOutcome.failed(method, 'x');
  }
}

Future<void> _pump(
  WidgetTester tester, {
  ui.Image? shot,
  BugReportTransport? issue,
  required _Fake local,
  void Function(DeliveryMethod)? onSent,
  List<String> redactTerms = const [],
  double textScale = 1,
}) async {
  PulseTheme.useGoogleFonts = false;
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: PulseTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => BugReportSheet(
                  screenshot: shot,
                  device: _device,
                  logLines: const [
                    '10:00:00 route  /home',
                    '10:00:01 event first_capture',
                  ],
                  local: local,
                  issue: issue,
                  onSent: onSent,
                  redactTerms: redactTerms,
                  now: () => DateTime.utc(2026, 5, 1),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<ui.Image> _image(WidgetTester tester) async =>
    (await tester.runAsync(() => createTestImage(width: 390, height: 844)))!;

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.byType(Scrollable).first,
  );
}

Future<void> _openAnnotate(WidgetTester tester) async {
  await _scrollTo(tester, find.byKey(const Key('bug-annotate')));
  await tester.tap(find.byKey(const Key('bug-annotate')));
  await tester.pumpAndSettle();
}

Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  final g = await tester.startGesture(from);
  await g.moveBy(Offset((to.dx - from.dx) / 2, (to.dy - from.dy) / 2));
  await g.moveTo(to);
  await g.up();
  await tester.pump();
}

void main() {
  testWidgets('shows chips, note, switches and the attachment preview', (
    tester,
  ) async {
    final shot = await _image(tester);
    await _pump(tester, shot: shot, local: _Fake(DeliveryMethod.local));
    for (final k in ['bug', 'confusing', 'idea']) {
      expect(find.byKey(Key('bug-category-$k')), findsOneWidget);
    }
    expect(find.byKey(const Key('bug-note')), findsOneWidget);
    expect(find.byKey(const Key('bug-include-screenshot')), findsOneWidget);
    expect(find.byKey(const Key('bug-mask-all')), findsOneWidget);
    await _scrollTo(tester, find.byKey(const Key('bug-preview')));
    expect(
      find.textContaining('Pulse 1.2.0 (42), android Android 14'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Screen /home, en-AE, light theme'),
      findsOneWidget,
    );
    expect(find.text('Screenshot, all text masked'), findsOneWidget);
    expect(find.textContaining('Activity log, 2 lines'), findsOneWidget);
    expect(find.byKey(const Key('bug-log-view')), findsNothing);
    await tester.tap(find.byKey(const Key('bug-toggle-log')));
    await tester.pump();
    expect(find.byKey(const Key('bug-log-view')), findsOneWidget);
    expect(find.textContaining('first_capture'), findsWidgets);
  });

  testWidgets('switches update the preview', (tester) async {
    final shot = await _image(tester);
    await _pump(tester, shot: shot, local: _Fake(DeliveryMethod.local));
    expect(
      tester.widget<Switch>(find.byKey(const Key('bug-mask-all'))).value,
      isTrue,
      reason: 'masked by default',
    );
    await tester.ensureVisible(find.byKey(const Key('bug-mask-all')));
    await tester.tap(find.byKey(const Key('bug-mask-all')));
    await tester.pump();
    await _scrollTo(tester, find.byKey(const Key('bug-preview')));
    expect(find.text('Screenshot'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('bug-include-screenshot')));
    await tester.tap(find.byKey(const Key('bug-include-screenshot')));
    await tester.pump();
    await _scrollTo(tester, find.byKey(const Key('bug-preview')));
    expect(find.text('Screenshot left out'), findsOneWidget);
    expect(find.byKey(const Key('bug-annotate')), findsNothing);
  });

  testWidgets('annotate: pen and blur marks, undo and clear', (tester) async {
    final shot = await _image(tester);
    await _pump(tester, shot: shot, local: _Fake(DeliveryMethod.local));
    await _openAnnotate(tester);
    final canvas = tester.getRect(find.byKey(const Key('bug-canvas')));
    final undo = find.byKey(const Key('bug-undo'));
    expect(
      tester.widget<TextButton>(undo).onPressed,
      isNull,
      reason: 'nothing to undo yet',
    );

    await _drag(
      tester,
      canvas.topLeft + const Offset(20, 40),
      canvas.topLeft + const Offset(80, 120),
    );
    expect(tester.widget<TextButton>(undo).onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('bug-tool-blur')));
    await tester.pump();
    await _drag(
      tester,
      canvas.topLeft + const Offset(10, 150),
      canvas.topLeft + const Offset(100, 200),
    );

    // The 28pt swatch sits in a 44pt target.
    expect(
      tester.getSize(find.byKey(const Key('bug-color-1'))),
      const Size(44, 44),
    );
    await tester.tap(find.byKey(const Key('bug-color-1')));
    await tester.pump();
    await _drag(
      tester,
      canvas.topLeft + const Offset(30, 250),
      canvas.topLeft + const Offset(120, 260),
    );

    await tester.tap(find.byKey(const Key('bug-annotate-done')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.byKey(const Key('bug-preview')));
    expect(find.text('Screenshot, all text masked, 3 marks'), findsOneWidget);

    await _openAnnotate(tester);
    await tester.tap(find.byKey(const Key('bug-undo')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('bug-annotate-done')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.byKey(const Key('bug-preview')));
    expect(find.text('Screenshot, all text masked, 2 marks'), findsOneWidget);

    await _openAnnotate(tester);
    await tester.tap(find.byKey(const Key('bug-clear')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('bug-annotate-done')));
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.byKey(const Key('bug-preview')));
    expect(find.text('Screenshot, all text masked'), findsOneWidget);
  });

  testWidgets(
    'without a service URL the sheet offers the share sheet and sends once',
    (tester) async {
      final local = _Fake(DeliveryMethod.local);
      DeliveryMethod? sent;
      await _pump(tester, local: local, onSent: (m) => sent = m);
      expect(find.byKey(const Key('bug-send')), findsNothing);
      await tester.tap(find.byKey(const Key('bug-category-idea')));
      await tester.enterText(
        find.byKey(const Key('bug-note')),
        'Add dark charts',
      );
      await tester.pump();
      await _scrollTo(tester, find.byKey(const Key('bug-share')));
      await tester.tap(find.byKey(const Key('bug-share')));
      await tester.pumpAndSettle();
      expect(sent, DeliveryMethod.local);
      expect(local.sent.single.category, BugCategory.idea);
      expect(local.sent.single.note, 'Add dark charts');
      expect(local.sent.single.screenshotPng, isNull);
      expect(
        find.byKey(const Key('bug-note')),
        findsNothing,
        reason: 'sheet closed',
      );
    },
  );

  testWidgets('a failing issue endpoint falls back to the share sheet', (
    tester,
  ) async {
    final issue = _Fake(DeliveryMethod.issue, ok: false);
    final local = _Fake(DeliveryMethod.local);
    DeliveryMethod? sent;
    await _pump(tester, local: local, issue: issue, onSent: (m) => sent = m);
    await _scrollTo(tester, find.byKey(const Key('bug-send')));
    await tester.tap(find.byKey(const Key('bug-send')));
    await tester.pumpAndSettle();
    expect(issue.sent.length, 1);
    expect(local.sent.length, 1);
    expect(sent, DeliveryMethod.local);
  });

  testWidgets('the screenshot is exported with the marks when included', (
    tester,
  ) async {
    final shot = await _image(tester);
    final local = _Fake(DeliveryMethod.local);
    await _pump(tester, shot: shot, local: local);
    await _scrollTo(tester, find.byKey(const Key('bug-share')));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('bug-share')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    final png = local.sent.single.screenshotPng;
    expect(png, isNotNull);
    expect(png!.sublist(1, 4), [80, 78, 71], reason: 'PNG header');
  });

  testWidgets('the preview shows the redacted note, and that is what is sent', (
    tester,
  ) async {
    final issue = _Fake(DeliveryMethod.issue);
    final local = _Fake(DeliveryMethod.local);
    await _pump(
      tester,
      local: local,
      issue: issue,
      redactTerms: const ['Carrefour'],
    );
    await tester.enterText(
      find.byKey(const Key('bug-note')),
      'AED 123 at Carrefour card 1234',
    );
    await tester.pump();
    await _scrollTo(tester, find.byKey(const Key('bug-note-preview')));
    final shownNote = tester
        .widget<Text>(find.byKey(const Key('bug-preview-note')))
        .data!;
    final shownTitle = tester
        .widget<Text>(find.byKey(const Key('bug-preview-title')))
        .data!;
    expect(shownNote, '[amount] at [text] card #');
    expect(shownTitle, '[Bug] [amount] at [text] card #');
    expect(find.byKey(const Key('bug-preview-redacted')), findsOneWidget);

    await _scrollTo(tester, find.byKey(const Key('bug-send')));
    await tester.tap(find.byKey(const Key('bug-send')));
    await tester.pumpAndSettle();
    final sent = issue.sent.single;
    expect(sent.sentNote, shownNote);
    expect(sent.title, shownTitle);
    final md = sent.toMarkdown(screenshotFileLink: false);
    expect(md, contains(shownNote));
    for (final secret in ['Carrefour', '123', '1234']) {
      expect(md, isNot(contains(secret)));
    }
    expect(local.sent, isEmpty);
  });

  testWidgets('the GitHub line shows when reports go to the issue list', (
    tester,
  ) async {
    await _pump(
      tester,
      local: _Fake(DeliveryMethod.local),
      issue: _Fake(DeliveryMethod.issue),
    );
    expect(
      find.text(
        "Your note goes to the Pulse team's issue list on GitHub. Leave out names, amounts and card details.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('share-only builds do not mention GitHub', (tester) async {
    await _pump(tester, local: _Fake(DeliveryMethod.local));
    expect(find.byKey(const Key('bug-where-note-goes')), findsNothing);
  });

  testWidgets('the screenshot is sent with all text masked by default', (
    tester,
  ) async {
    // 1px black and white stripes: readable detail that masking must flatten.
    final shot = (await tester.runAsync(() async {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 390, 844),
        Paint()..color = const Color(0xFFFFFFFF),
      );
      final black = Paint()..color = const Color(0xFF000000);
      for (var x = 0; x < 390; x += 2) {
        canvas.drawRect(Rect.fromLTWH(x.toDouble(), 0, 1, 844), black);
      }
      return rec.endRecording().toImage(390, 844);
    }))!;
    final local = _Fake(DeliveryMethod.local);
    await _pump(tester, shot: shot, local: local);
    // Let the pixelated copy finish before sending.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    await _scrollTo(tester, find.byKey(const Key('bug-share')));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('bug-share')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    final png = local.sent.single.screenshotPng!;
    final pixels = (await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData();
      frame.image.dispose();
      return data!;
    }))!;
    int px(int x, int y) => pixels.getUint32((y * 390 + x) * 4);
    // Neighbouring stripes were black and white; masked they are one colour.
    for (final y in [5, 400, 800]) {
      expect(px(4, y), px(5, y), reason: 'row $y is pixelated');
      expect(px(10, y), px(11, y), reason: 'row $y is pixelated');
    }
  });

  testWidgets('the sheet works at large text', (tester) async {
    final shot = await _image(tester);
    await _pump(
      tester,
      shot: shot,
      local: _Fake(DeliveryMethod.local),
      issue: _Fake(DeliveryMethod.issue),
      textScale: 2,
    );
    await tester.enterText(find.byKey(const Key('bug-note')), 'Chart is off');
    await tester.pump();
    await _scrollTo(tester, find.byKey(const Key('bug-note-preview')));
    expect(find.text('Chart is off'), findsWidgets);
    await _scrollTo(tester, find.byKey(const Key('bug-send')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('screen readers hear the preview heading and the redacted note', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      local: _Fake(DeliveryMethod.local),
      issue: _Fake(DeliveryMethod.issue),
      redactTerms: const ['Carrefour'],
    );
    await tester.enterText(
      find.byKey(const Key('bug-note')),
      'Paid at Carrefour',
    );
    await tester.pump();
    await _scrollTo(tester, find.byKey(const Key('bug-note-preview')));
    expect(
      tester.getSemantics(find.text('What will be sent')),
      matchesSemantics(label: 'What will be sent', isHeader: true),
    );
    expect(find.bySemanticsLabel('Paid at [text]'), findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  test('controller: marks, undo, clear, tiny gestures are ignored', () {
    final c = AnnotationController();
    expect(c.maskAll, isTrue, reason: 'all text is masked by default');
    c.begin(const Offset(0.1, 0.1));
    c.end();
    expect(c.hasMarks, isFalse, reason: 'a tap is not a stroke');
    c.begin(const Offset(0.1, 0.1));
    c.extend(const Offset(2, -1));
    c.end();
    expect(
      (c.marks.single as PenMark).points.last,
      const Offset(1, 0),
      reason: 'clamped',
    );
    c.setTool(AnnotateTool.blur);
    c.begin(const Offset(0.2, 0.2));
    c.extend(const Offset(0.5, 0.4));
    c.end();
    expect(c.blurCount, 1);
    c.undo();
    expect(c.marks.length, 1);
    c.clear();
    expect(c.hasMarks, isFalse);
    c.undo();
  });
}
