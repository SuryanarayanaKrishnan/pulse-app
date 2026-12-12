# Colour in Pulse

One palette for every chart, one meaning per colour. The tokens live in
`lib/core/theme/tokens.dart` (`PulseColors`), and the category mapping in
`lib/core/icons/category_tint.dart`.

## The four jobs

| Job | Tokens | Rule |
|---|---|---|
| Category / series (identity) | `series[0..7]`, `seriesOther` | Fixed order, never cycled. A ninth item folds into neutral "Other". |
| Status (good / bad / watch) | `positive`, `negative`, `warning` | Only for state: over budget, saved, due. Never a category. |
| Text | `textPrimary`, `textSecondary`, `textTertiary` | Labels, values and legends wear text inks, never a series colour. |
| Background marks | `chartMuted`, `border` | History bars, tracks, grid. Recessive. |

## The series palette

| Slot | Name | Light | Dark |
|---|---|---|---|
| 0 | blue | `#3260A3` | `#5283CD` |
| 1 | orange | `#C16E2D` | `#D6874F` |
| 2 | teal | `#02948C` | `#3AB2A9` |
| 3 | indigo | `#474B96` | `#636AB8` |
| 4 | sky | `#3691BA` | `#50A8D3` |
| 5 | plum | `#9E4B75` | `#C26C96` |
| 6 | ochre | `#A7841D` | `#BB983E` |
| 7 | violet | `#7F5FAB` | `#A281D1` |
| Other | neutral | `#868882` | `#6F706B` |

The same eight colours are used in the Sage and Stone moods, so charts keep
their colour when the accent turns to grey ink.

There is no pure green or red in the palette, so a category never reads as
"good" or "bad".

## Validation

Checked with the dataviz palette validator (OKLCH band, chroma floor, Machado
colour-blind simulation, WCAG contrast) on the real page and card surfaces.

| Check | Target | Light | Dark |
|---|---|---|---|
| Lightness band (OKLCH L) | light 0.43–0.78, dark 0.48–0.70 | all in band | all in band |
| Chroma | ≥ 0.10 | pass | pass |
| Neighbour colour-blind ΔE (worst) | ≥ 8 | 11.1 (deutan) | 9.0 |
| Neighbour normal-vision ΔE (worst) | ≥ 15 | 19.4 | 16.6 |
| First three slots, every pair, colour-blind | ≥ 8 | 12.4 | 12.5 |
| Contrast on page and card | ≥ 3:1 | all pass | all pass |

`test/design/chart_palette_test.dart` and `test/design/contrast_test.dart`
keep these true.

## Category to slot

Each category token has a preferred slot. In one chart, the biggest item keeps
its slot; a smaller item whose slot is taken moves to the next free slot, so no
two items in one chart share a colour (`distinctCategoryColors`,
`distinctColors`).

| Token | Slot | Token | Slot |
|---|---|---|---|
| blue, teal (travel) | 0 | orange | 1 |
| emerald, green (groceries) | 2 | indigo | 3 |
| sky, cyan | 4 | red, rose, pink | 5 |
| lime, yellow, amber | 6 | violet, fuchsia | 7 |
| slate, gray, stone | neutral | | |

Asset kinds use the token of their icon (`WealthKind`), so a donut slice, a bar
and the icon beside it always match.

## Rules

1. Colour follows the thing, never its rank. Filtering a chart never repaints
   what is left.
2. Green and red mean good and bad, and nothing else.
3. "Other" and "last month" are neutral grey.
4. Every chart with two or more series has a legend or direct labels, so colour
   is never the only clue.
5. Faded marks still need 3:1 contrast. Show a selection with a label or
   readout, not by fading everything else.
6. Text on a coloured tile picks white or ink by WCAG contrast.
