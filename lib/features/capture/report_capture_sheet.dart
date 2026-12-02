import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bugreport/capture_sample.dart';
import '../../bugreport/report.dart';
import '../../bugreport/transport.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';

/// Sends one anonymised bank text to the team so the reader can be fixed.
/// Shared by "This was wrong" on a payment and "A bank text was missed".
Future<bool> sendCaptureSample(
  BuildContext context,
  WidgetRef ref, {
  required CaptureFeedbackKind kind,
  required String text,
  String? sender,
  String? gotSummary,
}) async {
  final brightness = Theme.of(context).brightness;
  const route = 'capture-feedback';
  // Device facts are a nicety: if the plugins are slow, send without them.
  final device =
      await DeviceSnapshot.collect(
        locale: const Locale.fromSubtags(languageCode: 'en', countryCode: 'AE'),
        brightness: brightness,
        route: route,
      ).timeout(
        const Duration(seconds: 3),
        onTimeout: () => DeviceSnapshot(
          appVersion: 'unknown',
          build: 'unknown',
          platform: 'unknown',
          osVersion: 'unknown',
          locale: 'en-AE',
          theme: brightness == Brightness.dark ? 'dark' : 'light',
          route: route,
        ),
      );
  return sendCaptureFeedback(
    ref.read(issueTransportProvider),
    kind: kind,
    text: text,
    sender: sender,
    gotSummary: gotSummary,
    device: device,
  );
}

Future<void> showReportMissedTextSheet(BuildContext context) =>
    showPulseSheet<void>(
      context,
      builder: (_) => const ReportMissedTextSheet(),
    );

/// Paste a bank text that Pulse did not capture (or logged wrongly). It is
/// shown masked before it is sent: amounts and card digits never leave.
class ReportMissedTextSheet extends ConsumerStatefulWidget {
  const ReportMissedTextSheet({super.key});
  @override
  ConsumerState<ReportMissedTextSheet> createState() => _State();
}

class _State extends ConsumerState<ReportMissedTextSheet> {
  final _text = TextEditingController();
  final _sender = TextEditingController();
  bool _busy = false;
  String? _result;

  @override
  void dispose() {
    _text.dispose();
    _sender.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    final ok = await sendCaptureSample(
      context,
      ref,
      kind: CaptureFeedbackKind.missed,
      text: _text.text,
      sender: _sender.text,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = ok
          ? 'Sent, thank you. Only the masked wording left your phone.'
          : 'Could not send right now. Nothing left your phone.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final masked = anonymiseBankText(_text.text);
    return SheetScaffold(
      title: 'A bank text was missed',
      subtitle: 'Paste it. Amounts, card digits and names are hidden before it is sent.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('missed-sender'),
            controller: _sender,
            decoration: const InputDecoration(
              labelText: 'Who sent it (e.g. ENBD)',
            ),
          ),
          const SizedBox(height: Space.sm),
          TextField(
            key: const Key('missed-text'),
            controller: _text,
            minLines: 3,
            maxLines: 6,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'The text message'),
          ),
          if (_text.text.trim().isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            Text(
              'What will be sent:',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: Space.xs),
            Text(masked, key: const Key('missed-preview')),
          ],
          const SizedBox(height: Space.md),
          if (_result != null)
            Text(_result!, key: const Key('missed-result'))
          else
            FilledButton(
              key: const Key('missed-send'),
              onPressed: _busy || _text.text.trim().isEmpty ? null : _send,
              child: Text(_busy ? 'Sending…' : 'Send'),
            ),
        ],
      ),
    );
  }
}
