import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/entitlement/entitlement.dart';
import '../../core/entitlement/plus_gate.dart';
import '../../core/theme/tokens.dart';

/// One quiet line where a Plus part would be (#576): plain words and the
/// Plus marker, tapping opens the paywall for [feature]. Shown only to a
/// free user, once, where the feature lives; never a banner or a popup.
class PlusLine extends ConsumerWidget {
  const PlusLine(this.text, {super.key, required this.feature});
  final String text;
  final PlusFeature feature;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(canUseProvider(feature))) return const SizedBox.shrink();
    final c = context.pc;
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.sm),
        onTap: () => showPaywall(context, feature),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  style: context.tt.bodySmall!.copyWith(color: c.textSecondary),
                ),
              ),
              const SizedBox(width: Space.sm),
              const PlusBadge(),
            ],
          ),
        ),
      ),
    );
  }
}
