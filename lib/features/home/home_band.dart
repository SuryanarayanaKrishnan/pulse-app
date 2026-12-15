import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';

/// Home's lead number sits on a full-width deep green band that runs up
/// behind the status bar; the rest of Home rises over its lower edge as a
/// sheet with rounded top corners. Everything inside reads its colours from
/// [PulseColors.onBand], so the header, the hero and its footer need no
/// colours of their own.
class HomeBand extends StatelessWidget {
  const HomeBand({super.key, required this.children});
  final List<Widget> children;

  /// How far the page sheet rises over the band, and its corner radius.
  static const sheetLift = 28.0;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final on = c.onBand;
    final theme = Theme.of(context);
    final onText = theme.textTheme.apply(
      bodyColor: on.textPrimary,
      displayColor: on.textPrimary,
    );
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Light status-bar icons over the green, in both modes.
      value: SystemUiOverlayStyle.light,
      child: Stack(
        key: const Key('home_band'),
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    c.band,
                    Color.lerp(c.band, c.accent, c.isDark ? 0.1 : 0.14)!,
                  ],
                ),
              ),
            ),
          ),
          // A soft light in the top corner gives the band depth without
          // a pattern or a picture.
          Positioned(
            top: -120,
            right: -90,
            child: IgnorePointer(
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFFFFFFFF)
                          .withValues(alpha: c.isDark ? 0.06 : 0.1),
                      const Color(0x00FFFFFF),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Theme(
            data: theme.copyWith(
              textTheme: onText,
              extensions: [
                ...theme.extensions.values.where((e) => e is! PulseColors),
                on,
              ],
            ),
            child: HomeBandScope(
              child: Padding(
                padding: EdgeInsets.only(top: top, bottom: sheetLift),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ),
          // The page rising over the band's lower edge.
          Positioned(
            left: 0,
            right: 0,
            bottom: -1,
            height: sheetLift + 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(sheetLift),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tells a widget that it is drawn on the Home band, so it can drop its own
/// card chrome and set its number larger.
class HomeBandScope extends InheritedWidget {
  const HomeBandScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeBandScope>() != null;

  @override
  bool updateShouldNotify(HomeBandScope old) => false;
}
