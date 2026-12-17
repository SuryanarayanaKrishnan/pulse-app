import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../statements/statement_actions.dart' show connectGmail;

/// Shown under an Ask Pulse answer that needed mail (statements, receipts)
/// when no email is connected (#502). One button, the existing connect
/// flow: nothing new to sign up for.
class ConnectMailCard extends ConsumerWidget {
  const ConnectMailCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pc;
    final tt = context.tt;
    return Container(
      key: const Key('ask-connect-mail'),
      margin: const EdgeInsets.only(bottom: Space.md),
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: c.accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.mail_rounded, size: 20, color: c.accent),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'Add your email to check statements',
                  style: tt.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          Text(
            'Pulse reads card statements and receipts from your inbox, '
            'read-only, and uses them in answers like this one.',
            style: tt.bodySmall?.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: Space.md),
          PrimaryButton(
            key: const Key('ask-connect-mail-button'),
            label: 'Add email',
            icon: Icons.mail_rounded,
            onPressed: () => connectGmail(context, ref),
          ),
        ],
      ),
    );
  }
}
