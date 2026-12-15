import 'package:material_ui/material_ui.dart';

/// The five root tabs. Each owns one accent hue from a single harmonious
/// palette (see [PulseColors.tabAccent]).
enum PulseTab { home, budget, cards, splits, wealth }

/// The two palettes. Sage when cash flow is comfortable, Stone when it is
/// tight (see `moodProvider`).
enum PulseMood { sage, stone }

/// Semantic colour tokens exposed as a [ThemeExtension].
///
/// One accent for interaction. Positive / negative / warning describe money
/// states only and are never decoration.
@immutable
class PulseColors extends ThemeExtension<PulseColors> {
  const PulseColors({
    required this.bg,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.onAccent,
    required this.positive,
    required this.negative,
    required this.warning,
    required this.tabs,
    required this.isDark,
  });

  /// Page background.
  final Color bg;

  /// Grouped surfaces (sheets, the few remaining cards).
  final Color surface;

  /// Control fills: inputs, chips, icon wells, tracks.
  final Color surfaceElevated;

  /// Hairline separators.
  final Color border;

  /// Text colours. All three meet WCAG AA (>= 4.5:1) on [bg], [surface]
  /// and [surfaceElevated] in every palette, so even the quietest label
  /// (11pt labelSmall, input hints, unselected nav) stays readable; the
  /// hierarchy comes from the step between them, not from dropping below
  /// AA. Guarded by test/design/contrast_test.dart.
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color onAccent;
  final Color positive;
  final Color negative;
  final Color warning;

  /// One hue per [PulseTab], in tab order. Muted and close to the accent
  /// family so the five tabs read as one calm palette.
  final List<Color> tabs;
  final bool isDark;

  /// Ink for titles and section headers: the primary text colour pulled a
  /// little toward the accent so headers read as deep green-black (light) or
  /// soft sage-white (dark) instead of flat black. Contrast stays above 12:1.
  Color get ink => Color.lerp(textPrimary, accent, isDark ? 0.14 : 0.38)!;

  /// The accent hue that belongs to [t]: Home teal-green, Budget slate blue,
  /// Cards terracotta, Splits indigo, Wealth bronze, all muted. Light values are all >= 4.5:1 on
  /// the page background; dark values are bright and >= 8:1.
  Color tabAccent(PulseTab t) => tabs[t.index];

  /// Header and hero ink for [t]: the tab hue pulled slightly toward the
  /// primary text colour so large type stays rich but never neon.
  /// [strength] 0 is plain text colour, 1 is the pure hue.
  Color tabInk(PulseTab? t, {double strength = 0.9}) => t == null
      ? ink
      : Color.lerp(
          textPrimary,
          tabAccent(t),
          isDark ? strength * 0.9 : strength,
        )!;

  /// Low-saturation wash for hero areas of [t].
  Color tabWash(PulseTab t) =>
      tabAccent(t).withValues(alpha: isDark ? 0.06 : 0.05);

  /// Sage, dark: warm graphite with a muted green-grey accent.
  static const sageDark = PulseColors(
    bg: Color(0xFF121211),
    surface: Color(0xFF1B1B19),
    surfaceElevated: Color(0xFF262624),
    border: Color(0xFF34342F),
    textPrimary: Color(0xFFECEBE7),
    textSecondary: Color(0xFFACAEA7),
    textTertiary: Color(0xFF90928B),
    accent: Color(0xFF8FB0A3),
    onAccent: Color(0xFF10201B),
    positive: Color(0xFF86B596),
    negative: Color(0xFFE0907C),
    warning: Color(0xFFDDB867),
    tabs: [
      Color(0xFF8FB0A3),
      Color(0xFF92AABB),
      Color(0xFFC69E92),
      Color(0xFFA3A6C9),
      Color(0xFFC8B48A),
    ],
    isDark: true,
  );

  /// Sage, light: warm paper with a deep green-grey accent.
  static const sageLight = PulseColors(
    bg: Color(0xFFF4F3F0),
    surface: Color(0xFFFBFBF9),
    surfaceElevated: Color(0xFFE8E6E1),
    border: Color(0xFFD9D6CF),
    textPrimary: Color(0xFF1C1D1B),
    textSecondary: Color(0xFF4E504C),
    textTertiary: Color(0xFF646661),
    accent: Color(0xFF3E6A5D),
    onAccent: Color(0xFFFFFFFF),
    positive: Color(0xFF36704E),
    negative: Color(0xFFA34835),
    warning: Color(0xFF885B0A),
    tabs: [
      Color(0xFF3E6A5D),
      Color(0xFF3D5F73),
      Color(0xFF8A5646),
      Color(0xFF4F5380),
      Color(0xFF7A5C20),
    ],
    isDark: false,
  );

  /// Stone, dark: the same surfaces; the accent is warm stone, near
  /// monochrome. Used when cash flow is tight.
  static const stoneDark = PulseColors(
    bg: Color(0xFF121211),
    surface: Color(0xFF1B1B19),
    surfaceElevated: Color(0xFF262624),
    border: Color(0xFF34342F),
    textPrimary: Color(0xFFECEBE7),
    textSecondary: Color(0xFFACAEA7),
    textTertiary: Color(0xFF90928B),
    accent: Color(0xFFD9D4C7),
    onAccent: Color(0xFF1A1A17),
    positive: Color(0xFF86B596),
    negative: Color(0xFFE0907C),
    warning: Color(0xFFDDB867),
    tabs: [
      Color(0xFFD9D4C7),
      Color(0xFFC9CFD4),
      Color(0xFFD8C3B8),
      Color(0xFFC8C8DC),
      Color(0xFFDACBA3),
    ],
    isDark: true,
  );

  /// Stone, light: the accent is ink.
  static const stoneLight = PulseColors(
    bg: Color(0xFFF4F3F0),
    surface: Color(0xFFFBFBF9),
    surfaceElevated: Color(0xFFE8E6E1),
    border: Color(0xFFD9D6CF),
    textPrimary: Color(0xFF1C1D1B),
    textSecondary: Color(0xFF4E504C),
    textTertiary: Color(0xFF646661),
    accent: Color(0xFF2A2C29),
    onAccent: Color(0xFFFFFFFF),
    positive: Color(0xFF36704E),
    negative: Color(0xFFA34835),
    warning: Color(0xFF885B0A),
    tabs: [
      Color(0xFF4A4D48),
      Color(0xFF46535C),
      Color(0xFF6B4E43),
      Color(0xFF4D4F66),
      Color(0xFF6B5B38),
    ],
    isDark: false,
  );

  /// Chart series colours, light mode: eight hues in a fixed order, the same
  /// in Sage and Stone so a category never changes colour with the mood.
  /// Muted (OKLCH chroma 0.10 to 0.13) but never grey, all >= 3:1 on the page
  /// and on surfaces. No green and no red: those mean good and bad money and
  /// live in [positive] and [negative] only. Validated with the dataviz
  /// six checks: worst neighbouring pair Delta E 11.1 for protan and deutan
  /// vision, 19.4 for full colour vision; the first three are distinct as
  /// any pair. See docs/COLOUR.md.
  static const seriesLight = <Color>[
    Color(0xFF3260A3), // blue
    Color(0xFFC16E2D), // orange
    Color(0xFF02948C), // teal
    Color(0xFF474B96), // indigo
    Color(0xFF3691BA), // sky
    Color(0xFF9E4B75), // plum
    Color(0xFFA7841D), // ochre
    Color(0xFF7F5FAB), // violet
  ];

  /// The same eight hues stepped for the dark page (worst neighbouring pair
  /// Delta E 9.0 colour-blind, 16.6 full colour; all >= 4:1 on the page).
  static const seriesDark = <Color>[
    Color(0xFF5283CD),
    Color(0xFFD6874F),
    Color(0xFF3AB2A9),
    Color(0xFF636AB8),
    Color(0xFF50A8D3),
    Color(0xFFC26C96),
    Color(0xFFBB983E),
    Color(0xFFA281D1),
  ];

  /// Chart series colours for this brightness, in their fixed order.
  List<Color> get series => isDark ? seriesDark : seriesLight;

  /// Series colour for slot [i] (0-based). Slots past the eighth are not
  /// invented: they share "Other" ([seriesOther]).
  Color seriesAt(int i) =>
      i >= 0 && i < series.length ? series[i] : seriesOther;

  /// The neutral for "Other", "Last month" and other context marks: grey,
  /// but still 3:1 against the page so the mark is visible.
  Color get seriesOther =>
      isDark ? const Color(0xFF6F706B) : const Color(0xFF868882);

  /// Default palettes (Sage).
  static const dark = sageDark;
  static const light = sageLight;

  /// The palette for a [mood] in the given brightness.
  static PulseColors of(PulseMood mood, {required bool dark}) =>
      switch ((mood, dark)) {
        (PulseMood.sage, true) => sageDark,
        (PulseMood.sage, false) => sageLight,
        (PulseMood.stone, true) => stoneDark,
        (PulseMood.stone, false) => stoneLight,
      };

  @override
  PulseColors copyWith({Color? bg, Color? surface, Color? accent}) =>
      PulseColors(
        bg: bg ?? this.bg,
        surface: surface ?? this.surface,
        surfaceElevated: surfaceElevated,
        border: border,
        textPrimary: textPrimary,
        textSecondary: textSecondary,
        textTertiary: textTertiary,
        accent: accent ?? this.accent,
        onAccent: onAccent,
        positive: positive,
        negative: negative,
        warning: warning,
        tabs: tabs,
        isDark: isDark,
      );

  @override
  PulseColors lerp(ThemeExtension<PulseColors>? other, double t) {
    if (other is! PulseColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return PulseColors(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surfaceElevated: l(surfaceElevated, other.surfaceElevated),
      border: l(border, other.border),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      textTertiary: l(textTertiary, other.textTertiary),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      positive: l(positive, other.positive),
      negative: l(negative, other.negative),
      warning: l(warning, other.warning),
      tabs: [for (var i = 0; i < tabs.length; i++) l(tabs[i], other.tabs[i])],
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }

  /// Deep, calm fill for the Home band that the safe-to-spend number sits
  /// on: the accent's own hue, a little richer and pressed dark, so white
  /// type reads at 9:1 or more. The near-grey stone accent stays near grey.
  Color get band {
    final h = HSLColor.fromColor(accent);
    return h
        .withSaturation((h.saturation * 1.7).clamp(0.0, 0.5))
        .withLightness(isDark ? 0.16 : 0.2)
        .toColor();
  }

  /// The palette for content that sits on [band]: white type, a soft mint
  /// accent, translucent white lines and tracks. Wrap a subtree in a Theme
  /// with this so every widget under it reads its colours unchanged.
  PulseColors get onBand {
    const white = Color(0xFFFFFFFF);
    final mint = Color.lerp(accent, white, isDark ? 0.35 : 0.62)!;
    return PulseColors(
      bg: band,
      surface: band,
      surfaceElevated: white.withValues(alpha: 0.2),
      border: white.withValues(alpha: 0.2),
      textPrimary: white,
      textSecondary: white.withValues(alpha: 0.8),
      textTertiary: white.withValues(alpha: 0.62),
      accent: mint,
      onAccent: band,
      positive: Color.lerp(positive, white, 0.55)!,
      negative: Color.lerp(negative, white, 0.5)!,
      warning: const Color(0xFFF4D18A),
      tabs: [for (final _ in tabs) mint],
      isDark: true,
    );
  }

  /// Quiet fill for things that are fine: on-track bars and rings. Sits
  /// between the tertiary text and the accent so it never shouts.
  Color get calm => Color.lerp(textTertiary, accent, 0.45)!;

  /// Muted fill for past / background chart marks (e.g. TrendBars history
  /// bars): quiet next to the accent current bar, but still >= 3:1 on
  /// [bg] and [surface] (WCAG non-text), unlike a raw [surfaceElevated]
  /// fill at ~1.1-1.2:1. Guarded by test/design/contrast_test.dart.
  Color get chartMuted => Color.lerp(surfaceElevated, textTertiary, 0.75)!;

  /// Status colour for a budget-style ratio: on track (accent), nearing the
  /// limit (amber, from 85%), over (coral).
  Color forProgress(double p) =>
      p > 1 ? negative : (p >= 0.85 ? warning : calm);

  /// The words that go with [forProgress].
  static String statusLabel(double p) =>
      p > 1 ? 'Over' : (p >= 0.85 ? 'Nearing limit' : 'On track');
}

/// Spacing scale: a strict 4/8pt grid.
class Space {
  const Space._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;

  /// Screen side margin.
  static const double gutter = 20;

  /// Vertical gap between screen sections.
  static const double section = 32;
}

/// Corner radii: three values plus pill.
class Radii {
  const Radii._();
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 20;
  static const double pill = 999;
}

/// Motion tokens. Springs for anything the finger drives (interruptible),
/// short ease-outs for state changes.
class Motion {
  const Motion._();
  static const fast = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 240);
  static const slow = Duration(milliseconds: 400);
  static const curve = Curves.easeOutCubic;
}

extension PulseThemeX on BuildContext {
  PulseColors get pc => Theme.of(this).extension<PulseColors>()!;
  TextTheme get tt => Theme.of(this).textTheme;

  /// The accent of the tab this widget sits in (brand accent elsewhere).
  Color get tabAccent {
    final t = TabScope.maybeOf(this);
    final c = pc;
    return t == null ? c.accent : c.tabAccent(t);
  }

  /// Header/hero ink for the current tab.
  Color tabInk({double strength = 0.9}) =>
      pc.tabInk(TabScope.maybeOf(this), strength: strength);
}

/// Tells everything beneath a tab root which tab it belongs to, so headers,
/// hero figures, chips and washes pick up that tab's hue from the theme.
class TabScope extends InheritedWidget {
  const TabScope({super.key, required this.tab, required super.child});
  final PulseTab tab;

  static PulseTab? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabScope>()?.tab;

  @override
  bool updateShouldNotify(TabScope old) => old.tab != tab;
}

/// Wraps a tab root: sets the [TabScope] and paints a soft wash of the tab
/// hue fading out behind the header and hero area. The wrapped Scaffold is
/// made transparent so the wash shows through.
class TabBackdrop extends StatelessWidget {
  const TabBackdrop({super.key, required this.tab, required this.child});
  final PulseTab tab;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.pc;
    final theme = Theme.of(context);
    return TabScope(
      tab: tab,
      child: ColoredBox(
        color: c.bg,
        child: Stack(
          children: [
            Theme(
              data: theme.copyWith(scaffoldBackgroundColor: Colors.transparent),
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}
