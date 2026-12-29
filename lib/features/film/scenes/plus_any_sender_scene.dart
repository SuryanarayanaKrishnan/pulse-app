import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'plus_scene_kit.dart';

/// Receipts from any shop: emails from a taxi, a shop and a software
/// company each turn into a payment, not only the bank's own alerts.
class PlusAnySenderScene extends StatelessWidget {
  const PlusAnySenderScene({
    super.key,
    required this.progress,
    required this.settled,
  });

  final Animation<double> progress;
  final bool settled;

  static const description =
      'Three receipt emails, from an example taxi, an example shop and an '
      'example software company, slide in and each becomes a payment with '
      'its own category.';

  static const _receipts = [
    (Icons.local_taxi_outlined, 'Example Taxi', 'Receipt · Transport'),
    (Icons.shopping_bag_outlined, 'Example Store', 'Order · Shopping'),
    (Icons.laptop_mac_outlined, 'Example Software', 'Invoice · Subscriptions'),
  ];

  @override
  Widget build(BuildContext context) =>
      PlusSceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    return Center(
      child: FilmAppear(
        seg(t, 0, .12),
        child: Container(
          width: 280,
          padding: const EdgeInsets.all(Space.lg),
          decoration: filmPanel(c),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PlusSceneWell(Icons.receipt_long_outlined, color: c.accent),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Text(
                      'Receipts in your email',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              for (final (i, r) in _receipts.indexed)
                _Receipt(
                  icon: r.$1,
                  name: r.$2,
                  kind: r.$3,
                  arrive: seg(t, .14 + i * .14, .3 + i * .14),
                  booked: seg(t, .34 + i * .14, .46 + i * .14),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An email that slides in, then is ticked off as a payment.
class _Receipt extends StatelessWidget {
  const _Receipt({
    required this.icon,
    required this.name,
    required this.kind,
    required this.arrive,
    required this.booked,
  });
  final IconData icon;
  final String name;
  final String kind;
  final double arrive;
  final double booked;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return PlusSceneRow(
      p: arrive,
      icon: booked > .5 ? icon : Icons.mail_outline_rounded,
      color: booked > .5 ? c.accent : c.textSecondary,
      title: name,
      subtitle: kind,
      trailing: Opacity(
        opacity: booked,
        child: Transform.scale(
          scale: .6 + .4 * booked,
          child: Icon(Icons.check_circle_rounded, size: 20, color: c.positive),
        ),
      ),
    );
  }
}
