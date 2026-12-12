# Bundled fonts (#342)

## Direction

One professional sans everywhere (titles, hero figures, body), Meta-like
in feel. Meta's Optimistic is **not licensable** for third-party apps —
do not bundle, copy or rename it. The legally usable close match is
**Inter** by Rasmus Andersson: SIL Open Font License 1.1, which allows
bundling/embedding in commercial apps provided the copyright notice and
licence travel with the files and the font is not sold on its own. Inter
carries tabular figures (`tnum`), which Pulse requires on every amount.

## What Duet lands (binary step)

Muse's GitHub route cannot push binary files, so the font files
themselves are Duet's step; everything else (tokens, fallback chain,
tabular figures, tests) is already wired in `lib/core/theme/theme.dart`
(`PulseType`).

1. Download Inter 4.1 from the official release (rsms/inter), static
   cuts: Regular 400, Medium 500, SemiBold 600, Bold 700.
2. Add them here as `Inter-Regular.ttf` etc. plus Inter's `LICENSE.txt`
   (keep the existing Fraunces `OFL.txt` only while those files remain;
   the serif is retired as display face and can be removed in the same
   change, or kept for a future optional theme).
3. Register in `pubspec.yaml`:

   ```yaml
   fonts:
     - family: PulseSans
       fonts:
         - asset: assets/fonts/Inter-Regular.ttf
           weight: 400
         - asset: assets/fonts/Inter-Medium.ttf
           weight: 500
         - asset: assets/fonts/Inter-SemiBold.ttf
           weight: 600
         - asset: assets/fonts/Inter-Bold.ttf
           weight: 700
   ```

4. In `PulseTheme._font`, set `fontFamily: PulseType.uiFamily` and
   delete the `GoogleFonts.inter` fetch (offline + privacy: no network
   font request on first launch). Keep `PulseType.fallback` so Arabic
   text still falls back to the platform Arabic face. Decide with the
   same change whether iOS keeps SF Pro or also uses bundled Inter for
   one voice across platforms; record the choice in the PR.
5. Remove `google_fonts` from `pubspec.yaml` if nothing else uses it.
6. Refresh goldens deliberately and review the diff screen by screen
   (titles/hero figures change voice); never weaken a golden tolerance
   to make the change pass. Re-check text scaling to at least 1.3x and
   the large-text tests, since Inter metrics differ from Fraunces.
