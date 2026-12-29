import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../film_kit.dart';
import 'film_demo.dart';
import 'scene_frame.dart';

/// Chapter 1 (#673): bank texts, emails, Wallet taps and statements flow
/// into one list. The same supermarket payment arrives as a bank text and
/// as an email, shows twice for a moment, and merges into one row marked
/// "2 sources"; then a Wallet tap and a statement line join it.
///
/// Drawn like the tour's auto-capture moment, from the film kit and the
/// list rows' own type, with [filmPayments] for its figures.
class CaptureScene extends StatelessWidget {
  const CaptureScene({
    super.key,
    required this.progress,
    required this.settled,
  });

  final Animation<double> progress;
  final bool settled;

  /// Where each source's icon sits across the stage.
  static double sourceX(int i) => 37.5 + 75.0 * i;

  // Layout on the 300 x 320 stage.
  static const _lineTop = 74.0;
  static const _panelTop = 154.0;
  static const _rowHeight = 50.0;
  static const _rowTop = 8.0;

  // When each payment lands in the list, and when the doubled one merges.
  static const _smsRow = (.28, .36);
  static const _emailRow = (.32, .40);
  static const _merge = (.44, .54);
  static const _badge = (.50, .58);
  static const _walletRow = (.62, .70);
  static const _statementRow = (.72, .80);

  @override
  Widget build(BuildContext context) =>
      SceneFrame(progress: progress, settled: settled, builder: _frame);

  Widget _frame(BuildContext context, double t) {
    final c = context.pc;
    final merged = filmPayments[0];
    final merge = seg(t, _merge.$1, _merge.$2, Curves.easeInOut);
    // The "came from" line changes the moment the two sightings merge,
    // dipping out and back in so the two wordings are never drawn at once.
    final swap = seg(t, .46, .54, Curves.linear);
    final firstSub = swap < .5
        ? '${merged.category} · from ${FilmSource.sms.short}'
        : merged.cameFrom;

    return FilmStage(
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _FlowPainter(t: t, line: c.border, dot: c.accent),
            ),
          ),
          for (final s in FilmSource.values)
            Positioned(
              left: sourceX(s.index) - 37.5,
              width: 75,
              top: 0,
              child: FilmAppear(
                seg(t, s.index * .03, .08 + s.index * .03),
                dy: -8,
                child: _Source(source: s),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            top: _panelTop,
            bottom: 0,
            child: DecoratedBox(
              decoration: filmPanel(c),
              child: Stack(
                children: [
                  _slot(
                    0,
                    FilmAppear(
                      seg(t, _smsRow.$1, _smsRow.$2),
                      dy: 8,
                      child: _Row(
                        key: const Key('film_capture_row_0'),
                        payment: merged,
                        subtitle: firstSub,
                        subtitleOpacity: (swap - .5).abs() * 2,
                        badge: seg(t, _badge.$1, _badge.$2),
                      ),
                    ),
                  ),
                  // The same payment again, from the email: it shows for a
                  // moment, then folds into the row above.
                  if (merge < 1)
                    _slot(
                      1,
                      Opacity(
                        opacity: 1 - merge,
                        child: Transform.translate(
                          offset: Offset(0, -8 * merge),
                          child: Transform.scale(
                            scale: 1 - .04 * merge,
                            child: FilmAppear(
                              seg(t, _emailRow.$1, _emailRow.$2),
                              dy: 8,
                              child: _Row(
                                key: const Key('film_capture_row_email'),
                                payment: merged,
                                subtitle:
                                    '${merged.category} · from '
                                    '${FilmSource.email.short}',
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  _slot(
                    1,
                    FilmAppear(
                      seg(t, _walletRow.$1, _walletRow.$2),
                      dy: 8,
                      child: _Row(
                        key: const Key('film_capture_row_1'),
                        payment: filmPayments[1],
                        subtitle: filmPayments[1].cameFrom,
                      ),
                    ),
                  ),
                  _slot(
                    2,
                    FilmAppear(
                      seg(t, _statementRow.$1, _statementRow.$2),
                      dy: 8,
                      child: _Row(
                        key: const Key('film_capture_row_2'),
                        payment: filmPayments[2],
                        subtitle: filmPayments[2].cameFrom,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _slot(int i, Widget child) => Positioned(
    left: Space.lg,
    right: Space.lg,
    top: _rowTop + i * _rowHeight,
    height: _rowHeight,
    child: child,
  );
}

class _Source extends StatelessWidget {
  const _Source({required this.source});
  final FilmSource source;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Column(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: c.surfaceElevated,
            shape: BoxShape.circle,
          ),
          child: Icon(source.icon, size: 22, color: c.accent),
        ),
        const SizedBox(height: Space.xs),
        Text(source.label, maxLines: 1, style: context.tt.bodySmall),
      ],
    );
  }
}

/// One payment as Activity lists it: icon, shop, what it is and where it
/// came from, and the amount; a merged payment carries a "2 sources" mark.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.payment,
    required this.subtitle,
    this.subtitleOpacity = 1,
    this.badge = 0,
  });

  final FilmPayment payment;
  final String subtitle;
  final double subtitleOpacity;

  /// 0 hidden, 1 shown: the "2 sources" mark.
  final double badge;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final income = payment.amount > 0;
    return Row(
      children: [
        Icon(payment.icon, size: 18, color: c.textTertiary),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(payment.merchant, style: context.tt.titleSmall, maxLines: 1),
              Opacity(
                opacity: subtitleOpacity.clamp(0.0, 1.0),
                child: Text(
                  subtitle,
                  style: context.tt.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: Space.sm),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              payment.amountLabel,
              style: PulseTheme.amount(
                income ? c.positive : c.textPrimary,
                size: 15,
              ),
            ),
            if (badge > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Opacity(
                  opacity: badge.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: .8 + .2 * badge,
                    alignment: Alignment.centerRight,
                    child: _SourcesMark(count: payment.sources.length),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// "2 sources": one payment, seen in more than one place.
class _SourcesMark extends StatelessWidget {
  const _SourcesMark({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    return Container(
      key: const Key('film_capture_sources_mark'),
      padding: const EdgeInsets.fromLTRB(5, 1, 7, 1),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: c.isDark ? .18 : .12),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.link_rounded, size: 12, color: c.accent),
          const SizedBox(width: 3),
          Text(
            '$count sources',
            style: context.tt.labelSmall!.copyWith(
              color: c.ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Lines from each source down into the list, and the dots that travel
/// them. The bank text and the email of the same payment set off together.
class _FlowPainter extends CustomPainter {
  _FlowPainter({required this.t, required this.line, required this.dot});
  final double t;
  final Color line;
  final Color dot;

  /// When each source's dot sets off; the list row lands as it arrives.
  static const _departs = [.12, .14, .50, .60];
  static const _trip = .18;

  Path _path(int i) {
    final from = Offset(CaptureScene.sourceX(i), CaptureScene._lineTop);
    final to = Offset(150 + (i - 1.5) * 24, CaptureScene._panelTop);
    final mid = (from.dy + to.dy) / 2;
    return Path()
      ..moveTo(from.dx, from.dy)
      ..cubicTo(from.dx, mid, to.dx, mid, to.dx, to.dy);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < _departs.length; i++) {
      // Each line draws itself in as its source appears.
      final drawn = seg(t, i * .03 + .04, i * .03 + .14);
      if (drawn <= 0) continue;
      final path = _path(i);
      final metric = path.computeMetrics().first;
      canvas.drawPath(metric.extractPath(0, metric.length * drawn), linePaint);
      final q = seg(t, _departs[i], _departs[i] + _trip, Curves.easeInOut);
      if (q <= 0 || q >= 1) continue;
      final pos = metric.getTangentForOffset(metric.length * q)!.position;
      final a = math.sin(q * math.pi);
      canvas.drawCircle(pos, 3.5, Paint()..color = dot.withValues(alpha: a));
    }
  }

  @override
  bool shouldRepaint(_FlowPainter old) =>
      old.t != t || old.dot != dot || old.line != line;
}
