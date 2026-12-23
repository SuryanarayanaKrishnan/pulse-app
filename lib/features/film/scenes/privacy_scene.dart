import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'scene_frame.dart';

/// One line of the privacy scene.
@immutable
class PrivacyFact {
  const PrivacyFact(this.icon, this.title, this.detail, {this.cloud = false});
  final IconData icon;
  final String title;
  final String detail;

  /// Leaves the phone (only when turned on), so it is drawn apart from the
  /// lines about what stays.
  final bool cloud;
}

/// What the privacy scene says, line by line. Checked against
/// `lib/core/privacy/data_flows.dart` (the list the Privacy screen is drawn
/// from) and `docs/BACKEND_DEPENDENCIES.md`:
/// - the ledger is a database on the phone, locked with a key in the
///   phone's secure storage (`localStores`, `open_native.dart`);
/// - bank texts and notifications are read on the phone; connected Gmail
///   is fetched and read by the phone, and the mails never reach the
///   server (`gmail` flow);
/// - statements are opened and read on the phone, also those the server
///   fetches from Gmail still locked (`localStores`, `gmail` flow);
/// - backup, sync, household and splits are opt-in and scrambled before
///   upload (`backup`, `sync`, `household`, `splits` flows).
/// It never says that nothing leaves the phone: other flows exist (shop
/// logos, catalog updates, prices), and Privacy and security lists them.
const privacyFacts = <PrivacyFact>[
  PrivacyFact(
    Icons.lock_outline_rounded,
    'Your money',
    'Kept on this phone, encrypted',
  ),
  PrivacyFact(
    Icons.mail_outline_rounded,
    'Texts and emails',
    'Read on this phone',
  ),
  PrivacyFact(Icons.description_outlined, 'Statements', 'Opened on this phone'),
  PrivacyFact(
    Icons.cloud_outlined,
    'Backup, sync and sharing',
    'Only if you turn them on, and encrypted before they leave',
    cloud: true,
  ),
];

/// Chapter 5 (#674): a lock, then what stays on the phone, line by line,
/// each ticked; then, apart, what can leave it and on what terms.
class PrivacyScene extends StatelessWidget {
  const PrivacyScene({
    super.key,
    required this.progress,
    required this.settled,
  });

  final Animation<double> progress;
  final bool settled;

  @override
  Widget build(BuildContext context) =>
      SceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final lock = seg(t, 0, .16, Curves.easeOutBack);
    final rows = <Widget>[];
    for (var i = 0; i < privacyFacts.length; i++) {
      final f = privacyFacts[i];
      final start = f.cloud ? .62 : .16 + i * .13;
      final p = seg(t, start, start + .12);
      final tick = seg(t, start + .08, start + .18, Curves.easeOutBack);
      if (f.cloud) {
        rows.add(
          FilmAppear(
            seg(t, .58, .66),
            dy: 0,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Container(height: 0.5, color: c.border),
            ),
          ),
        );
      }
      rows.add(
        FilmAppear(
          p,
          dx: -10,
          dy: 0,
          child: _FactRow(key: Key('film_privacy_row_$i'), fact: f, tick: tick),
        ),
      );
    }

    // Shrinks as a whole if a fallback font ever makes it taller than the
    // stage.
    return FilmStage(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: FilmStage.defaultWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Opacity(
                opacity: lock.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: .7 + .3 * lock,
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: c.accent.withValues(alpha: c.isDark ? .2 : .14),
                      shape: BoxShape.circle,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Icon(
                          Icons.phone_iphone_rounded,
                          size: 34,
                          color: c.accent,
                        ),
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: c.accent,
                              shape: BoxShape.circle,
                              border: Border.all(color: c.bg, width: 2),
                            ),
                            child: Icon(
                              Icons.lock_rounded,
                              size: 12,
                              color: c.onAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Space.lg),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.lg,
                  vertical: Space.sm,
                ),
                decoration: filmPanel(c),
                child: Column(mainAxisSize: MainAxisSize.min, children: rows),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({super.key, required this.fact, required this.tick});
  final PrivacyFact fact;

  /// 0 to 1: the tick beside a line about what stays on the phone.
  final double tick;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final tone = fact.cloud ? c.textSecondary : c.accent;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: tone.withValues(alpha: .14),
              shape: BoxShape.circle,
            ),
            child: Icon(fact.icon, size: 17, color: tone),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(fact.title, maxLines: 1, style: context.tt.titleSmall),
                  Text(fact.detail, maxLines: 2, style: context.tt.bodySmall),
                ],
              ),
            ),
          ),
          if (!fact.cloud) ...[
            const SizedBox(width: Space.sm),
            Opacity(
              opacity: tick.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: tick.clamp(0.0, 1.2),
                child: Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: c.positive,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
