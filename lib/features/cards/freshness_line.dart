import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/engine/freshness.dart';
import '../../core/theme/tokens.dart';
import '../../data/providers.dart';

/// One quiet line saying where a card fact comes from and how fresh it is,
/// in the warning colour (with a second line) when it needs a re-check.
class FreshnessLine extends StatelessWidget {
  const FreshnessLine(this.freshness, {super.key});
  final FactFreshness freshness;

  /// A bank-sourced fact of [cardId] ([issuer]).
  static Widget forCard({
    required String cardId,
    required String issuer,
    required String? sourceUrl,
    required DateTime? checkedOn,
  }) => Consumer(
    builder: (context, ref, _) => FreshnessLine(
      factFreshness(
        issuer: issuer,
        sourceUrl: sourceUrl,
        checkedOn: checkedOn,
        now: DateTime.now(),
        status: ref.watch(sourceStatusProvider)[cardId],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final ok = freshness.level == FreshnessLevel.fresh;
    final color = ok ? c.textSecondary : c.warning;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          freshness.label,
          key: const Key('freshness-label'),
          style: context.tt.labelMedium!.copyWith(color: color),
        ),
        if (freshness.detail != null)
          Text(
            freshness.detail!,
            style: context.tt.bodySmall!.copyWith(color: c.warning),
          ),
      ],
    );
  }
}
