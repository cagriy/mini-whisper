# Upcoming Milestones — Design v12

**Status:** Draft
**Date:** 2026-12-02

## 1. Summary

Timeline's Milestones panel shows only the eight latest milestones reached, so it reads as finished history. This feature adds the next step of every ladder (meetings, hours, words, dictations, streak) under the reached rail as a row of meters, closest to done first, so the panel shows what comes next. The three next-milestone meters move here from the Records panel, which keeps only records.

## 2. Goals and non-goals

- **Goals**
  - Show the next milestone of all five ladders, with progress, in the Milestones panel.
  - Keep one place for milestones: the Records panel loses its meters.
  - Make streak progress accurate: only the current streak can reach the next streak step.
- **Non-goals**
  - New ladders or new steps. The v11 ladders stay as they are (`Milestones.swift:18`).
  - Announcing a milestone outside Timeline (notification, meeting page). Deferred by v11 and still deferred.
  - Changing which reached milestones show. The rail keeps the eight latest.

## 3. Requirements

1. **R1 Upcoming set.** For each ladder with a step left, the panel shows exactly one upcoming milestone: that ladder's next step. An exhausted ladder (meetings or hours at 1,000, words at 1M, dictations at 10,000, streak at 100) shows none.
2. **R2 First steps.** A ladder with nothing yet shows its first step at zero, e.g. "First meeting · 0 of 1".
3. **R3 Order.** Upcoming milestones are ordered by share done, highest first; equal shares fall back to ladder order (meetings, hours, words, dictations, streak).
4. **R4 Streak.** The streak's step is the first step above the longest streak. Its progress is the current streak: the run whose last day is today or yesterday (local), else 0. The best streak is named beside the progress only when it is longer than the current one.
5. **R5 Progress text.** Meetings and dictations: "21 of 25". Words: page numbers, "142.6k of 250k". Hours: the page's duration format, "40 m of 1 h", "13.2 h of 25 h". Streak: "2 of 7 · best 5", or "5 of 7" on the best run. A progress figure never rounds up to read as the step.
6. **R6 Placement.** As in the accepted mockup (§5 Interfaces): the reached rail unchanged, then "Next", then one row of meters.
7. **R7 Records.** The Records panel no longer shows meters; its records are unchanged.
8. **R8 Threshold.** The Milestones panel still appears from one reached milestone. With none reached it stays hidden, upcoming included.
9. **R9 Accessibility.** Each meter is one element read as "Next milestone <title>: <progress>", the streak adding ", best <n> days" when named.
10. **R10 Motion.** Meters draw in as the Records meters do today; Reduce Motion shows them filled at once.

## 4. Background and context

- `Packages/MiniWhisperCore/Sources/MWStats/Milestones.swift:18` holds the ladders and steps; `Milestones.latest` (`:110`) is the eight latest reached; `next(_:)` (`:113`) gives a ladder's next step and running total, the streak's total being the **longest** streak.
- `Packages/MiniWhisperCore/Sources/MWStats/Streaks.swift` has `runs` and `longest`, and no notion of a current streak.
- `Packages/MiniWhisperCore/Sources/MWStats/TimelineStats.swift:54` reports `milestones: [Milestone]?`; `:206` `Records.next` holds meetings, hours and dictations only (`:273`); `today` is already computed in `compute` (`:236`).
- `App/Timeline/TimelinePanelsMore.swift:234-262` draws the Records meters; their label maps every ladder but meetings and hours to "dictation", which is why words and streak were never passed. `:332` `MilestonesPanel` draws `MilestoneStrand` (`App/Design/MilestoneStrand.swift`), four to a row.
- `App/Design/Charts.swift:297` `MeterBar`: 6 px, `color.accent` on `color.hover`, staggered on play.
- `StatFormat.duration` and `pageNumber` (`Packages/MiniWhisperCore/Sources/MWStats/StatFormat.swift:9,28`) round to nearest, so 24.97 h reads "25 h".
- Prior design: [v11 Timeline and sidebar statistics](../feature-v11-Timeline-and-sidebar-statistics/feature-design-v11-Timeline-and-sidebar-statistics.md), §5 panel table rows 8 (Records) and 10 (Milestones). This feature supersedes the "then the next milestone … as meters" part of row 8 and extends row 10.
- No storm ran; requirements came from the conversation and Step 4.

## 5. Design

### Architecture / components

| Component | Change | Responsibility | Depends on |
|---|---|---|---|
| `Streaks` (MWStats) | add `current(today:)` | The live run | — |
| `NextMilestone` (MWStats) | add `best: Double?` | One upcoming step and its progress | — |
| `Milestones` (MWStats) | add `upcoming(today:)` | Every ladder's next step, streak by current run, ordered | `Streaks` |
| `StatFormat` (MWStats) | add a `rounding` parameter to `pageNumber` and `duration` | Progress figures that never round up | — |
| `TimelineReport` / `TimelineStats` (MWStats) | `milestones` becomes `MilestoneSummary?`; `Records.next` removed | Report shape | `Milestones` |
| `MilestonesPanel` (App) | draws the "Next" meters; owns titles and progress text | The panel | `MilestoneStrand`, `MeterBar` |
| `RecordsPanel` (App) | meters and `meter(_:index:)` removed | Records only | — |

Pure logic stays in MWStats, where every piece is unit-tested with no UI. The app owns wording only, tested in AppTests.

### Data model

No stored data changes. Everything is computed from the existing `StatsSnapshot` on each report.

```swift
// Streaks
/// The run whose last day is `today` or the day before; nil when the last active day is older.
public func current(today: String) -> Streak?

// NextMilestone
/// Streak only: the longest streak in days, when longer than `total`. Nil otherwise.
public var best: Double?
public init(ladder:step:total:best: Double? = nil)

// Milestones
/// The next step of every ladder with one left, the streak's total being the current run,
/// highest `fraction` first; equal fractions in ladder order.
public func upcoming(today: String) -> [NextMilestone]

// TimelineReport
public struct MilestoneSummary: Sendable, Equatable {
    /// The eight latest reached, oldest first.
    public let reached: [Milestone]
    /// `Milestones.upcoming(today:)`.
    public let next: [NextMilestone]
}
/// From one reached.
public let milestones: MilestoneSummary?
```

`Milestones` keeps a private copy of `Streaks` so `upcoming` can ask for the current run. `next(_:)` keeps its contract (streak total = longest); `upcoming` takes the streak's step from it and swaps the total for `current(today:)?.days ?? 0`, setting `best` to the longest when it is greater. `Records.next` is deleted, and so is the `[.meetings, .hours, .dictations]` call at `TimelineStats.swift:273`.

`StatFormat`: `pageNumber(_:locale:rounding:)` and `duration(_:locale:rounding:)` with `rounding: FloatingPointRoundingRule = .toNearestOrAwayFromZero`; the private `compact` and the minute rounding in `duration` take the rule. Existing callers are unchanged.

### Interfaces

The surface, as accepted in [Upcoming milestones options](./mockups/mockup-v12-milestones-options.html#meters-below) ([artifact](https://claude.ai/artifact/Lk5UKwE33JEDoyaMRUVEPp#meters-below)), option B "Meters below":

- **Rail.** `MilestoneStrand` with `summary.reached`, unchanged.
- **Next label.** "Next" in `type.meta`, `color.text.tertiary`, `space.9` (24 px) below the rail, `space.5` (10 px) above the meters. Shown only when `summary.next` is non-empty. The label and meters fade in with `.timelineFade(reached.count)`, after the rail's last item.
- **Meters.** Five equal columns, `space.8` (18 px) apart, bottom-aligned in one row so bars line up; each column a stack, `space.3` (6 px) between its parts: title (`type.body` medium, `color.text`, up to two lines), `MeterBar` (6 px, `index` for the stagger, as Records passes it today), progress (`type.meta`, `color.text.secondary`, monospaced digits, one line). Empty columns stay as clear cells so a meter's width does not depend on how many ladders are left. (Corrected by the v12 plan: a three-row `Grid` was named here, but a `Grid` column is not one view, so it cannot be the one accessibility element R9 requires.)
- **Titles.** `MilestonesPanel.title(_ ladder:, _ value:)`, the wording reached milestones already use: "First meeting", "25 meetings", "First hour recorded", "25 hours recorded", "250,000 words", "1 million words", "First dictation", "100 dictations", "7-day streak". `title(_ milestone:)` calls it.
- **Progress.** `MilestonesPanel.progress(_ next:) -> String` per R5: meetings and dictations `pageNumber(total, rounding: .down) of pageNumber(step)`; words the same; hours `duration(total × 3600, rounding: .down) of duration(step × 3600)`; streak `"\(Int(total)) of \(step)"` plus `" · best \(Int(best))"` when `best` is set.
- **Accessibility.** Each column is one element, `.accessibilityLabel("Next milestone \(title): \(progress)")`, the streak ending ", best \(n) days" instead of the " · best n" text. The panel's headline label is unchanged.
- **Records panel.** The meter `HStack` and `meter(_:index:)` are removed; its doc comment drops "then how far the next milestones are".

Departure from the mockup: the mockup drew 22 px above "Next"; the design uses `space.9` (24 px) to stay on the spacing scale.

### Design language

Follows [DESIGN.md](../../DESIGN.md) and the [specimen](../../design/specimen.html) ([artifact](https://claude.ai/artifact/WwtdFm3B6EEUxCKMZ3b4PB)). It reuses Timeline panel, Milestone strand and Meter bar unchanged and introduces no token. Language deltas: none. Recorded drift (Earlier runs sheet) does not touch this surface.

### Control flow

1. `TimelineModel` asks for a report as today; `TimelineStats.compute` builds `Streaks`, then `Milestones`.
2. `compute` sets `milestones` to `MilestoneSummary(reached: latest, next: upcoming(today: today))` when `latest` is non-empty, else nil.
3. `TimelinePage` passes the summary to `MilestonesPanel`, which draws the rail, then "Next" and the meters.

### Failure and edge cases

- **All ladders exhausted.** `next` is empty: no "Next" label, no meters.
- **Current streak broken.** Last active day two or more days ago: total 0, best named, e.g. "0 of 7 · best 5".
- **On the best run.** Current equals longest: "5 of 7", no best.
- **Longest already past a step.** Longest 8, current 3: step 30, "3 of 30 · best 8".
- **Today not yet active, yesterday active.** The run still counts as current.
- **Near the step.** 24.97 h reads "24.9 h of 25 h"; 249,960 words "249.9k of 250k".
- **Page left open past midnight.** Figures refresh with the next report, as every Timeline figure does today.

### Security

Not applicable: no input, storage, network or trust boundary. All values come from the local statistics already shown.

### Performance

`upcoming` is five constant-time lookups over totals already summed, plus one look at the last streak run. No new pass over the snapshot.

### Observability

Not applicable: a pure view of existing figures, with no failure mode to log.

### Compatibility / migration

No stored format changes. `TimelineReport.milestones` changes type and `Records.next` disappears; both are internal to MWStats and the app, and every use is updated in this change (`TimelineStats.swift`, `TimelinePage.swift:104-106`, `TimelinePanelsMore.swift`, `TimelineStatsTests.swift`). `TimelineModel.swift:124` (`report.milestones == nil`) compiles unchanged.

### Testing strategy

All on fixed day keys; no clock or sleep.

- **`StreaksTests`**: `current(today:)` returns the last run when it ends today, when it ends yesterday, nil when it ended two days ago, nil with no active days.
- **`MilestonesTests`**: `upcoming` lists all five ladders, first steps at zero (only dictations: meetings 1 at 0, hours 1 at 0, …); order by fraction, ties in ladder order; an exhausted ladder is left out; streak step from the longest, total from the current run, `best` set only when longer; `next(_:)` tests unchanged.
- **`StatFormatTests`**: `.down` keeps "24.9 h" and "249.9k" below a step; defaults unchanged.
- **`TimelineStatsTests`**: `milestones.reached` keeps today's two tests; `milestones.next` equals `upcoming(today:)` for the report's day; `theNextMilestonesOfMeetingsHoursAndDictations` is replaced by a test on `milestones.next`.
- **`AppTests/MilestonesPanelTests`** (new): `progress` for each ladder per R5, including "40 m of 1 h", "142.6k of 250k", "2 of 7 · best 5", "5 of 7"; `title(_:_:)` for first steps, 1 million words and streaks.
- **Acceptance**: open Timeline with data. The Milestones panel shows the rail, then "Next" with up to five meters, closest first. The Records panel has no meters.

## 6. Alternatives considered

- **A. Strand continues** ([mockup](./mockups/mockup-v12-milestones-options.html#strand-continues), [artifact](https://claude.ai/artifact/Lk5UKwE33JEDoyaMRUVEPp#strand-continues)): upcoming on the same rail with hollow dots. Rejected: cuts reached history to 3 and needs a new strand variant.
- **C. Next first** ([mockup](./mockups/mockup-v12-milestones-options.html#next-first), [artifact](https://claude.ai/artifact/Lk5UKwE33JEDoyaMRUVEPp#next-first)): goals as rows above four reached. Rejected by the user in favour of B.
- **Keep the meters in Records as well.** Rejected: the same figures would show twice on one page.
- **Streak progress by longest streak** (what `next(.streak)` returns). Rejected: a past run cannot reach the next step, so it overstates progress; the user chose the current run with the best named beside it.
- **Hours as whole hours rounded down** (today's meter). Rejected: "0 of 1" while the bar is partly filled.

## 7. Risks and issues

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| Five titles in ~120 pt columns wrap | Medium | Low | Titles take up to two lines, bottom-aligned in a `Grid` so bars stay level |
| Streak drops to 0 after one missed day, which may read as discouraging | Medium | Low | Best streak named beside it; the user chose this rule |
| A progress figure reads as the step while short of it | Low | Low | `.down` rounding on every progress figure, tested |
| Report-type change misses a use | Low | Low | The compiler rejects every stale use of `[Milestone]?` and `Records.next` |

## 8. Open questions

None — all decisions closed.

## 9. Rollout plan

Ships in the next beta with a `### Changed` CHANGELOG entry under `[Unreleased]`: "Timeline › Milestones shows the next milestone of each kind, closest first; the next-milestone meters moved there from Records." No flag: a read-only view of existing figures. Rollback is a revert.
