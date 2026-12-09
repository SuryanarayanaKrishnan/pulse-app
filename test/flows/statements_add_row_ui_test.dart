import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/core/widgets/widgets.dart';

import '../qa/harness.dart';

/// Release QA run 4: tapping the "Add a statement" row did nothing; only its
/// "Choose" button opened the picker. The whole row opens it now. (No file
/// picker in a widget test, so reaching it ends in the "could not open" sheet.)
void main() {
  testWidgets('tapping the Add a statement row opens the picker', (
    tester,
  ) async {
    final app = await launchApp(
      tester,
      data: QaData.empty,
      location: '/statements',
    );
    await qaGuard(app, () async {
      await app.settle(10);
      final row = find.text('Add a statement');
      await tester.ensureVisible(row);
      await tester.tap(row);
      await app.settle(10);
      expect(find.byType(SheetScaffold), findsOneWidget);
    });
    await shutDown(tester);
  });
}
