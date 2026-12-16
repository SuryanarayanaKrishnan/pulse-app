import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse/capture/kv_store.dart';
import 'package:pulse/capture/providers.dart';
import 'package:pulse/core/ai/ask_history.dart';
import 'package:pulse/core/ai/assistant_providers.dart';

import '../qa/harness.dart';
import '../support/quick_actions.dart';

/// #509: a chat's title was cut to one line ("What's due in the next
/// 14 ..."). On an iPhone 15 Pro (393 pt) at large text it must read in
/// full. Synthetic chat only.
void main() {
  testWidgets('"Pick up where you left off" shows the whole question', (
    tester,
  ) async {
    const question = "What's due in the next 14 days?";
    final kv = MemoryKvStore();
    await tester.runAsync(
      () => AskHistory(kv).add(
        AskChatRecord(
          id: 'synthetic',
          at: DateTime.now(),
          lines: const [(true, question), (false, '2 payments on 17 Dec.')],
        ),
      ),
    );
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/home',
      size: const Size(393, 852),
      dpr: 1,
      textScale: 1.3,
      overrides: [
        kvStoreProvider.overrideWithValue(kv),
        assistantAccessProvider.overrideWithValue(AssistantAccess.ready),
      ],
    );
    await qaGuard(app, () async {
      await tapQuickAction(tester, 'assistant_button');
      await app.settle(6);
      final title = find.byKey(const Key('ask_resume_title'));
      expect(title, findsOneWidget);
      final p = tester.renderObject<RenderParagraph>(
        find.descendant(of: title, matching: find.byType(RichText)),
      );
      expect(p.text.toPlainText(), question);
      expect(p.didExceedMaxLines, isFalse, reason: 'title is cut off');
    });
    await shutDown(tester);
  });
}
