# Feature intros

One scheduler decides when Pulse introduces a feature: walkthroughs, tab
tips, the quick-button tip, Home "worth knowing" cards and in-screen cards.
At most one intro is up at a time, a person gets a small number a day, and a
feature they have not used is re-introduced a few weeks later. Code lives in
`lib/features/tour/intro/` (#661).

## Rules

| Rule | Value |
|------|-------|
| Never | demo, sample data, before setup, storage unreadable, remote flag `intros_off`, while another intro, a walkthrough, a sheet, the keyboard or an important prompt is up, or the asking screen is not in front |
| Per session | 1 intro, 1 blocking walkthrough (a session is a cold start or a return after 30+ min away) |
| Per day | 1 intro; the first-visit intro for the screen in front may use a 2nd slot (never 2 in one session) |
| Light intros | tab tips and the quick-button tip skip the session and day budget, but not the "never" rules |
| Priority | contextual, first visit, what's new, queue, re-intro, spotlight (every 5 days) |
| Re-intro | still unused, 21 days since last shown (per intro), at most 2, stops after 2 dismissals in a row, waits if the feature was opened since |
| Stop for good | tapped, or the feature is used (`introSignalsProvider`, #662) |
| Asked for | `IntroRequest.replay(id)` skips every budget; it only waits for another intro to close |

## API

```dart
final intros = ref.read(introProvider.notifier);
final pick = intros.requestSlot(IntroRequest(
  surface: IntroSurface.homeCard, screen: '/home',
  covered: introCovered(context)));
if (pick != null) {
  intros.markShown(pick.id);   // once it is really on screen
  // later, one of:
  intros.markTapped(pick.id);  // never again
  intros.markDismissed(pick.id);
  intros.release(pick.id);     // went away unanswered; call from dispose
}
```

| Call | Use |
|------|-----|
| `requestSlot` / `decide` / `peek` | ask (decide also says why not; peek reserves nothing) |
| `IntroRequest.forIntro(id, screen:)` | may this one intro show now |
| `isBlockingSlotAvailable(screen:)` | may a walkthrough start now |
| `markShown` / `markTapped` / `markDismissed` / `markUsed` / `markOpened` | record what happened (sends `intro_*` analytics with consent) |
| `markCovered(id)` | another intro said the same (a walkthrough covers its tab tip): seen, no budget, no analytics |
| `release(id)` | give the slot back; free if not shown; a grant unshown for 30 s is released by itself |
| `resume(id)` | a card shown this session is in front again (Home after another tab): takes the slot back, counting nothing |
| `holdPrompt(reason)` | an important prompt is up; `release()` the hold |
| `promptLock` / `ref.watch(introProvider).lock` | check before opening a sheet by itself: `lock.any`, `lock.walkthroughUp` |
| `resetSeen(ids:)` | Settings > Reset: keeps tapped and used |

### Settings > Tips and walkthroughs ("Show me")

`/settings/tips` (`tips_screen.dart`) lists every registered intro by tab with
New / Seen / Using (`introStatus`) and its `label`. "Show me" records the
id with `introReplayProvider.request(id)` and opens the intro's screen (a
Home card opens its feature). The surface that draws it there takes the
request (`take(id)`) once its screen is in front and shows it with
`IntroRequest.replay`; `CoachHost` and `TipDock` do. A request lapses after
10 s, and while one is pending no first-visit walkthrough starts. A new
surface that can replay its intro checks `isPending(id)` the same way.

## Adding intros

Add entries to the area file under `areas/` (`home`, `walkthroughs`,
`wealth`, `plus`, `whats_new`), or a new area file plus one line in
`intro_registry.dart`. Add each new id to `AnalyticsSchema.introIds` (a test
checks). An intro that replaces an old one keeps the old id below.

## Storage and upgrades

`intro.rec.<id>` (a superset of the Home cards' `nudge.rec.<id>`, same field
letters) and `intro.budget`, in the settings store. On start the old keys are
read and merged in, so an update from build 4c9b43d replays nothing:

| Intro id | Old key |
|----------|---------|
| `tour` | `tour.seen` |
| `tip_<tab>` | `tips.seen.<tab>` |
| `walkthrough_<screen>` | `coach.seen.<screen>` |
| `card_<id>` | `nudge.rec.<id>`, `nudge.seen.<id>`, `nudge.opened.<id>`; `nudge.last`, `nudge.spotlight` into the budget |
| `quick_button` | `quick_button_coach_seen` |
| `wealth_kinds` | `intro.wealth_kinds` |

A flag with no time counts as shown at the upgrade, so its re-intro waits
the full gap. For one release every mark also writes the old key, so a build
that reads only those agrees. The scheduler never changes the old
controllers' in-memory state; a surface moved onto it keeps them in step.

## Tests

`test/features/tour/intro/`. Widget tests of surfaces run on sample data
(no ledger), where intros never show: override `introEnvironmentProvider`.
