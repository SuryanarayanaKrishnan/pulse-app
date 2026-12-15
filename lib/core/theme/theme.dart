import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:flutter/services.dart';

import 'tokens.dart';

/// Font tokens (#342): one professional sans everywhere — titles, hero
/// figures and body — in the Meta-like direction the user asked for.
/// Meta's own Optimistic is not licensable for third-party apps, so the
/// legally usable close match is Inter (SIL OFL 1.1, tabular `tnum`
/// figures), bundled in assets/fonts as [uiFamily] with its licence; it is
/// never fetched over the network. Arabic text falls back to the platform
/// Arabic face instead of tofu or a mismatched Latin cut.
class PulseType {
  const PulseType._();

  /// Bundled Inter family name (target state; see assets/fonts/README.md).
  static const uiFamily = 'PulseSans';

  /// Fallback chain after the primary face: Latin first, then Arabic.
  static const fallback = <String>[
    'Inter',
    'Noto Sans Arabic',
    'Geeza Pro',
    'SF Arabic',
  ];

  /// Every amount, title and label: tabular figures, always.
  static const tabular = [FontFeature.tabularFigures()];
}

/// The theme direction's type feel: display weights and how much the
/// optical tracking tightens. Same bundled Inter, no new fonts.
class TypeFeel {
  const TypeFeel._();
  static const displayStrong = FontWeight.w600;
  static const displaySoft = FontWeight.w500;
  static const titleWeight = FontWeight.w600;
  static const tracking = 1.15;
}

/// Builds Material themes wired with [PulseColors].
///
/// Type: bundled Inter on every platform, one sans for
/// display and UI alike (#342 retired the serif display face). One scale
/// on a 4pt rhythm: 40 / 32 / 24 / 20 / 17 / 15 / 13, plus 11 for the tab
/// bar only. Every style uses tabular figures so numbers align and never
/// jitter — hero figures included.
class PulseTheme {
  const PulseTheme._();

  /// Uses the bundled sans ([PulseType.uiFamily]). Turned off in unit
  /// tests so text measures with the test font. The name is kept from when
  /// Inter came from Google Fonts; nothing is fetched any more.
  static bool useGoogleFonts = true;

  /// Test hook: a font family to use when Google Fonts is off (screenshots
  /// register a real font under this name; unit tests leave it null).
  static String? testFontFamily;

  /// Test hook for the display face (screenshots register a real font
  /// under this name; when null display uses the UI sans like everything
  /// else, #342).
  static String? testDisplayFamily;

  /// Legacy bundled serif family (Fraunces, SIL OFL 1.1). No longer the
  /// display face (#342); kept only so the bundled files stay addressable
  /// as a future optional theme until Duet removes them with the binary
  /// font change. Nothing in the default theme references it.
  static const displayFamily = 'PulseDisplay';

  static TextStyle _font(TextStyle base) {
    final s = base.copyWith(
      fontFeatures: PulseType.tabular,
      fontFamilyFallback: PulseType.fallback,
    );
    if (!useGoogleFonts && testFontFamily != null) {
      return s.copyWith(fontFamily: testFontFamily);
    }
    if (!useGoogleFonts) return s;
    // Bundled Inter on every platform, iOS included, so the app has one
    // voice and one set of tabular figures. No network font fetch.
    return s.copyWith(fontFamily: PulseType.uiFamily);
  }

  /// Display style: the same professional sans as the UI, semibold with
  /// tight tracking and tabular figures, so a hero amount lines up with
  /// the list under it instead of switching voice (#342).
  static TextStyle display(
    Color color, {
    required double size,
    FontWeight weight = FontWeight.w600,
    double? height,
  }) {
    final base = TextStyle(
      color: color,
      fontSize: size,
      fontWeight: weight.value >= 600
          ? TypeFeel.displayStrong
          : TypeFeel.displaySoft,
      letterSpacing: _tracking(size),
      height: height ?? 1.15,
    );
    if (testDisplayFamily != null) {
      return base.copyWith(
        fontFamily: testDisplayFamily,
        fontFeatures: PulseType.tabular,
        fontFamilyFallback: PulseType.fallback,
      );
    }
    return _font(base);
  }

  /// Largest figures (a balance, a total due) use the display face; the
  /// rest keep tabular UI figures so lists align.
  static const heroFigureSize = 32.0;

  /// Numeric style. Use for every amount.
  static TextStyle amount(
    Color color, {
    double size = 17,
    FontWeight weight = FontWeight.w600,
  }) => size >= heroFigureSize
      ? display(color, size: size, weight: weight, height: 1.1)
      : _font(
          TextStyle(
            color: color,
            fontSize: size,
            fontWeight: weight,
            letterSpacing: _tracking(size),
            height: 1.25,
          ),
        );

  /// Optical tracking: tighter as type gets larger.
  static double _tracking(double size) =>
      TypeFeel.tracking *
      (size >= 32
          ? -size * 0.025
          : size >= 20
          ? -size * 0.015
          : size >= 15
          ? -0.2
          : 0);

  static TextTheme _textTheme(PulseColors c) {
    TextStyle s(double size, FontWeight w, Color col, {double? height}) =>
        _font(
          TextStyle(
            fontSize: size,
            fontWeight: w,
            color: col,
            letterSpacing: _tracking(size),
            height: height ?? (size >= 24 ? 1.15 : 1.35),
          ),
        );
    return TextTheme(
      displayLarge: display(c.ink, size: 40),
      displayMedium: display(c.ink, size: 32),
      headlineMedium: display(c.ink, size: 26),
      headlineSmall: display(c.ink, size: 24, weight: FontWeight.w500),
      titleLarge: display(c.ink, size: 21, height: 1.25),
      titleMedium: s(17, TypeFeel.titleWeight, c.textPrimary),
      titleSmall: s(15, TypeFeel.titleWeight, c.textPrimary),
      bodyLarge: s(17, FontWeight.w400, c.textPrimary),
      bodyMedium: s(15, FontWeight.w400, c.textSecondary),
      bodySmall: s(13, FontWeight.w400, c.textSecondary),
      labelLarge: s(17, FontWeight.w600, c.textPrimary),
      labelMedium: s(13, FontWeight.w500, c.textSecondary),
      labelSmall: s(11, FontWeight.w500, c.textTertiary),
    );
  }

  static ThemeData build(PulseColors c) {
    final base = c.isDark
        ? ThemeData.dark(useMaterial3: true)
        : ThemeData.light(useMaterial3: true);
    final scheme = ColorScheme.fromSeed(
      seedColor: c.accent,
      brightness: c.isDark ? Brightness.dark : Brightness.light,
    ).copyWith(primary: c.accent, surface: c.surface, error: c.negative);
    final text = _textTheme(c);
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: c.bg,
      canvasColor: c.bg,
      textTheme: text,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      dividerColor: c.border,
      dividerTheme: DividerThemeData(
        color: c.border,
        thickness: 0.5,
        space: 0.5,
      ),
      extensions: [c],
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accent,
        selectionColor: c.accent.withValues(alpha: 0.3),
        selectionHandleColor: c.accent,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent),
      appBarTheme: AppBarTheme(
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: text.titleMedium,
        iconTheme: IconThemeData(color: c.accent),
        actionsIconTheme: IconThemeData(color: c.accent),
        systemOverlayStyle: c.isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.isDark ? c.surfaceElevated : c.textPrimary,
        contentTextStyle: text.bodyMedium!.copyWith(
          color: c.isDark ? c.textPrimary : c.bg,
        ),
        // On the dark light-mode snackbar the raw accent is only ~2.8:1;
        // lift it toward white so the action stays AA. In dark mode the
        // accent already passes on surfaceElevated.
        actionTextColor: c.isDark
            ? c.accent
            : Color.lerp(c.accent, Colors.white, 0.5),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
        ),
      ),
      // Thumb and track each reach 3:1 (#278). On: the thumb is white on the
      // dark light-mode green and page ink on the pale dark-mode green. Off:
      // an outlined track with a tertiary thumb, as Material 3 draws it.
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? (c.isDark ? c.bg : Colors.white)
              : c.textTertiary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? c.positive : c.surfaceElevated,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Colors.transparent
              : c.textTertiary,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          side: BorderSide(color: c.border, width: 0.5),
        ),
        textStyle: text.bodyLarge,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        },
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceElevated,
        hintStyle: text.bodyLarge!.copyWith(color: c.textTertiary),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.md,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  static ThemeData get dark => build(PulseColors.dark);
  static ThemeData get light => build(PulseColors.light);

  /// The theme for [mood] in the given brightness.
  static ThemeData forMood(PulseMood mood, {required bool dark}) =>
      build(PulseColors.of(mood, dark: dark));
}
