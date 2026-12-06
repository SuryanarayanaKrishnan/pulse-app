import 'package:material_ui/material_ui.dart';

import '../features/splits/auto_settle.dart' show AutoSettleHost;
import 'ingest_queue.dart';

/// Shows one short note each time Pulse reads something an iPhone automation
/// sent: logged, already had it, or read but not a payment. A text that was
/// correctly ignored no longer looks like a broken setup.
class CaptureVerdictHost extends StatefulWidget {
  const CaptureVerdictHost({super.key, required this.child});
  final Widget child;

  @override
  State<CaptureVerdictHost> createState() => _CaptureVerdictHostState();
}

class _CaptureVerdictHostState extends State<CaptureVerdictHost> {
  @override
  void initState() {
    super.initState();
    lastCaptureVerdict.addListener(_show);
  }

  @override
  void dispose() {
    lastCaptureVerdict.removeListener(_show);
    super.dispose();
  }

  void _show() {
    final msg = lastCaptureVerdict.value?.message;
    final m = AutoSettleHost.messengerKey.currentState;
    if (msg == null || m == null) return;
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('capture_verdict'),
          content: Text(msg),
          duration: const Duration(seconds: 5),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
