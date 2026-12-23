# PR #645 screenshots

Rendered from the real app (`launchApp` in test/qa/harness.dart) with the app's own fonts (Inter, Fraunces, Material icons), on commit 498ad3e of `feature/stack-wave3`. Sample data only: an empty ledger, five synthetic payments for Activity, and the built-in demo household for the demo bar. Phone sizes are in points; images are 2 px per point. Clock fixed at 22 Dec 2026, 10:00 Dubai. No framework errors (overflow or layout) were logged while any of these rendered.

| Image | Screen | Home currency | Theme | Text size | Phone |
|---|---|---|---|---|---|
| wealth_intro_light_1x.png | Wealth tab, intro card (#556) | INR | Light | 1x | 390 x 844 |
| wealth_intro_light_2x.png | Wealth tab, intro card (#556) | INR | Light | 2x | 390 x 844 |
| wealth_intro_dark_1x.png | Wealth tab, intro card (#556) | INR | Dark | 1x | 390 x 844 |
| wealth_intro_dark_2x.png | Wealth tab, intro card (#556) | INR | Dark | 2x | 390 x 844 |
| setup_currency_light_1x.png | Setup, money step, INR picked (#578) | INR | Light | 1x | 390 x 844 |
| setup_currency_light_2x.png | Setup, money step, INR picked (#578) | INR | Light | 2x | 390 x 844 |
| setup_currency_dark_1x.png | Setup, money step, INR picked (#578) | INR | Dark | 1x | 390 x 844 |
| setup_currency_dark_2x.png | Setup, money step, INR picked (#578) | INR | Dark | 2x | 390 x 844 |
| activity_inr_light_1x.png | Activity ledger (#579, #635) | INR | Light | 1x | 390 x 844 |
| activity_inr_light_2x.png | Activity ledger, top | INR | Light | 2x | 390 x 844 |
| activity_inr_light_2x_rows.png | Activity ledger, scrolled to the rows | INR | Light | 2x | 390 x 844 |
| activity_inr_dark_1x.png | Activity ledger | INR | Dark | 1x | 390 x 844 |
| activity_inr_dark_2x.png | Activity ledger, top | INR | Dark | 2x | 390 x 844 |
| activity_inr_dark_2x_rows.png | Activity ledger, scrolled to the rows | INR | Dark | 2x | 390 x 844 |
| activity_aed_light_1x.png | Activity ledger, same payments, for comparison | AED | Light | 1x | 390 x 844 |
| activity_aed_light_2x.png | Activity ledger, top, for comparison | AED | Light | 2x | 390 x 844 |
| activity_aed_light_2x_rows.png | Activity ledger, rows, for comparison | AED | Light | 2x | 390 x 844 |
| insurance_empty_320_light_2x.png | Insurance, no policies (#638) | AED | Light | 2x | 320 x 568 |
| insurance_empty_320_dark_2x.png | Insurance, no policies (#638) | AED | Dark | 2x | 320 x 568 |
| demo_bar_390_light_2x.png | Demo bar on Wealth (#638) | AED (demo) | Light | 2x | 390 x 844 |
| demo_bar_390_dark_2x.png | Demo bar on Wealth (#638) | AED (demo) | Dark | 2x | 390 x 844 |

Activity sample payments: Carrefour AED 245.50, BigBasket ₹1,250, Salik AED 38, Netflix India ₹649, Talabat AED 89 (all synthetic).
