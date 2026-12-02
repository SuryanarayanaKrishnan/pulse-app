# Core flow tests

Unit tests prove each piece. These prove the **journey**: a person does
something, and every screen that should show it does.

How they work

* `flow_harness.dart` opens the app the way production wires it (the real
  provider graph over an in-memory on-device database) with the clock pinned.
  Never hand-wire a service here: that is how a screen and its data source
  came to disagree and nothing noticed.
* Each test acts through the same providers/repository a screen uses, then
  reads back through **every** place the result shows (Budget tab, Home
  safe-to-spend, overview, why-sheet, charts) and compares.
* Dates are parameterised: paydays 1/15/25/28-31, month, year and February
  edges, a payment just either side of midnight in Dubai, and CI runs the
  whole directory under three time zones.

Rules for new features

1. A feature that shows a period ("this month", "left this cycle") reads it
   from `BudgetPlanService.currentMonth()` / `payCycleOn(toDubaiDate(AppClock.now()), payday)`.
   Never `DateTime.now()`, never the calendar month.
2. A figure that two screens show gets one source (`Transaction.spendAmount`,
   `countsAsSpend`), and a test here that compares the screens.
3. Add the journey to this directory before calling the feature done.

`date_source_guard_test.dart` fails the build if a data file reads the system
clock or takes a day from the phone's zone.
