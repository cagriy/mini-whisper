# Upcoming Milestones — Implementation Plan v12

**Status:** Draft
**Date:** 2026-12-02
**Design:** [feature-design-v12-Upcoming-milestones.md](./feature-design-v12-Upcoming-milestones.md)

## Overview

Timeline's Milestones panel gains a "Next" row of meters, one per ladder with a step left, closest to done first, and the Records panel loses its three meters. The pure logic lands first in `MWStats`, one piece per stage, each under `swift test`: the current streak (`Streaks.current(today:)`), progress figures that never round up (`StatFormat` `rounding:`), and every ladder's next step (`NextMilestone.best`, `Milestones.upcoming(today:)`). The app's wording follows as static helpers on `MilestonesPanel`, tested in `AppTests`. The last stage swaps the report shape (`TimelineReport.MilestoneSummary`, `Records.next` removed) and the two panels together, because the app stops compiling the moment the report type changes. Five stages, all serial; design §5's seven components each have a stage, and all ten requirements of §3 are mapped.

## Development strategy — Test-Driven Development

Every behavior-changing stage in this plan follows the TDD cycle:

1. **Write the test first.** Add the test(s) that describe the new behavior.
2. **Run the test and confirm it fails.** Capture the failure to prove the test exercises the new behavior.
3. **Write the implementation.** The minimum code needed to satisfy the test.
4. **Run the test and confirm it passes.** Plus the surrounding suite, to catch regressions.

Stages that fit a sanctioned non-red-first category — non-TDD (scaffolding | config-only | integration-verified), behaviour-preserving refactor/deletion, characterization/guard tests, platform-only/UI wiring, external prerequisite (gated) — are labeled with that category and a one-line justification.

**Swift's first red is a build error.** A test that calls an API not yet written fails to compile before any assertion runs. Each stage records that compile error as its expected initial failure, then adds the smallest stub (an empty body returning `nil`, `[]` or the unchanged value), re-runs to confirm the red is now an assertion failure, and only then implements.

**Runners and baselines** (each run once on 2026-12-02, on `main` at `b8bcb0e` plus the uncommitted `design/specimen.html`):

| Layer | Command | Baseline |
|---|---|---|
| Core package, all | `cd Packages/MiniWhisperCore && swift test` | exit 0; 20 test-target runs, 1,720 tests in 156 suites, all passed; 28 skipped (opt-in integration tests behind `MW_INTEGRATION`, none in `MWStatsTests`) |
| Core, one module | `cd Packages/MiniWhisperCore && swift test --filter MWStatsTests` | `✔ Test run with 184 tests in 16 suites passed` |
| Core, one suite | `cd Packages/MiniWhisperCore && swift test --filter StreaksTests` | `✔ Test run with 10 tests in 1 suite passed` |
| App build and tests | `xcodegen generate && xcodebuild -project "Mini Whisper.xcodeproj" -scheme MiniWhisper -destination 'platform=macOS' -derivedDataPath .dd test` | `✔ Test run with 615 tests in 57 suites passed`, `** TEST SUCCEEDED **`, exit 0 |
| App, one suite | the same `xcodebuild … test -only-testing:AppTests/<Suite>` | verified with `SettingRowTests`: `✔ Test run with 2 tests in 1 suite passed` |

`CLAUDE.md`'s Stage 1 baseline (12 tests) is long out of date; the figures above are the ones to compare against. Read the `✔/✘ Test run with …` lines, not XCTest's `Executed 0 tests`.

- **Registration.** No new target. New test cases go into existing `MWStatsTests` files, which `Package.swift` already registers. The one new file, `AppTests/MilestonesPanelTests.swift`, is picked up by xcodegen's folder source for `AppTests` (`project.yml:98-104`) on the next `xcodegen generate`, which the app command runs first.
- **Build-only check.** The app target has no compile coverage from `swift test`. Every stage that touches `MWStats` therefore also runs the app command above, so the app keeps compiling between stages.
- **Concurrency.** Two `swift test` runs in one checkout serialise on SwiftPM's `.build` lock, and two `xcodebuild` runs share `.dd`. Nothing in this plan runs in parallel, so this only matters to a developer running the suites by hand.
- **Locale.** Core figure tests pass `Locale(identifier: "en_US")`, as `StatFormatTests` does. App wording tests do the same through a defaulted `locale:` parameter (Planning decision 4).
- **No clock.** Every test works on fixed day keys and fixed `now` strings, as `MilestonesTests` and `TimelineStatsTests` already do. No sleep, no `VirtualClock` needed.

## Requirements coverage map

| Design req | Delivered by stage(s) |
| --- | --- |
| R1: one upcoming milestone per ladder with a step left; an exhausted ladder shows none | Stage 3, Stage 5 |
| R2: a ladder with nothing yet shows its first step at zero ("First meeting · 0 of 1") | Stage 3, Stage 4 |
| R3: ordered by share done, highest first; ties in ladder order | Stage 3 |
| R4: streak step above the longest; progress is the current run (today or yesterday), else 0; best named only when longer | Stage 1, Stage 3, Stage 4 |
| R5: progress text per ladder; a figure never rounds up to read as the step | Stage 2, Stage 4 |
| R6: rail unchanged, then "Next", then one row of meters | Stage 5 |
| R7: Records shows no meters; its records are unchanged | Stage 5 |
| R8: panel appears from one reached milestone; hidden with none, upcoming included | Stage 5 |
| R9: each meter one element, "Next milestone <title>: <progress>", streak adding ", best <n> days" | Stage 4, Stage 5 |
| R10: meters draw in as Records' do today; Reduce Motion shows them filled at once | Stage 5 |

## Stages

### Stage 1 — The current streak

**Goal:** `Streaks.current(today:)` returns the run whose last day is today or yesterday, else nil.
**Design references:** §3 R4; §5 Architecture (`Streaks`), Data model, Testing strategy (`StreaksTests`) of feature-design-v12-Upcoming-milestones.md
**Touches:** `Packages/MiniWhisperCore/Sources/MWStats/Streaks.swift`, `Packages/MiniWhisperCore/Tests/MWStatsTests/StreaksTests.swift`

**Steps (TDD):**
1. Write tests in `Packages/MiniWhisperCore/Tests/MWStatsTests/StreaksTests.swift`, using the suite's `dictated(_:)` and `streaks(meetings:days:)` helpers:
   - `theCurrentStreakEndsToday`: active 2026-03-01 to 03-05 and 03-08 to 03-10; `current(today: "2026-03-10") == Streak(days: 3, first: "2026-03-08", last: "2026-03-10")`.
   - `theCurrentStreakMayEndYesterday`: the same days, `current(today: "2026-03-11")` is that run.
   - `aStreakEndingTwoDaysAgoIsNotCurrent`: `current(today: "2026-03-12") == nil`.
   - `noActiveDaysHaveNoCurrentStreak`: `streaks().current(today: "2026-03-10") == nil`.
   - `theCurrentStreakCrossesAMonthAndAYearEnd`: active 2026-12-30, 12-31, 2027-01-01; `current(today: "2027-01-02")` is the three-day run (yesterday is counted on the calendar, as `Streaks.day(_:after:)` already does).
   Expected initial failure: build error `value of type 'Streaks' has no member 'current'`.
2. Run `swift test --filter StreaksTests` — confirm the build error. Add `public func current(today: String) -> Streak? { nil }` and re-run: the two "is the run" cases and the year-end case fail as `#expect` failures, the nil cases pass.
3. Implement in `Streaks.swift`: take `runs.last`; return it when its `last == today` or `Self.day(1, after: last) == today`, else nil. Doc comment as in design §5 Data model.
4. Run `swift test --filter StreaksTests` — confirm pass. Run `swift test --filter MWStatsTests` — 184 + 5 passed. Run the app command — `** TEST SUCCEEDED **`.

**Definition of done:**
- Five new `StreaksTests` cases pass; every earlier `MWStatsTests` case still passes.
- `current(today:)` is public and documented; `runs`, `longest` and `activeDays` unchanged.
- The app builds and its 615 tests pass.

**Risks specific to this stage:** None.

### Stage 2 — Figures that never round up

**Goal:** `StatFormat.pageNumber` and `StatFormat.duration` take a `rounding:` rule, defaulting to today's, so a progress figure can round down.
**Design references:** §3 R5; §5 Architecture (`StatFormat`), Data model (`StatFormat` paragraph), Failure and edge cases ("Near the step"), Testing strategy (`StatFormatTests`)
**Touches:** `Packages/MiniWhisperCore/Sources/MWStats/StatFormat.swift`, `Packages/MiniWhisperCore/Tests/MWStatsTests/StatFormatTests.swift`

**Steps (TDD):**
1. Write tests in `Packages/MiniWhisperCore/Tests/MWStatsTests/StatFormatTests.swift`, with the suite's `english` locale:
   - `pageNumbersRoundDownWhenAsked`, arguments `(249_960, "249.9k")`, `(142_600, "142.6k")`, `(9_999.7, "9,999")`, `(999_999, "999.9k")`, `(1_419_999, "1.41M")`, `(21, "21")`: `pageNumber(value, locale: english, rounding: .down) == expected`.
   - `durationsRoundDownWhenAsked`, arguments in seconds `(89_892, "24.9 h")` (24.97 h), `(2_400, "40 m")`, `(3_599, "59 m")`, `(35_999, "9 h 59 m")`, `(359_999, "99.9 h")`, `(47_520, "13.2 h")`: `duration(value, locale: english, rounding: .down) == expected`.
   - `roundingDownIgnoresFloatingPointNoise`: hours carried as `seconds / 3_600` and multiplied back come out a hair short — measured on this toolchain, 205 of the first 6,000 whole minutes and 277 of 9,900 tenths of an hour do. `duration(3_900.0 / 3_600 * 3_600, locale: english, rounding: .down) == "1 h 5 m"` (the product is 3,899.9999999999995) and `duration(59_040.0 / 3_600 * 3_600, locale: english, rounding: .down) == "16.4 h"` (59,039.99999999999).
   - The existing `pageNumbers`, `sidebarNumbers`, `countsFormatAsTheirValue` and duration cases stay unchanged: they pin the default rule.
   Expected initial failure: build error `extra argument 'rounding' in call`.
2. Run `swift test --filter StatFormatTests` — confirm the build error. Add the parameter to both functions (and to the `Int` overload of `pageNumber`) without using it; re-run: the `.down` cases fail as `#expect` failures (`"250k"`, `"25 h"`, `"1 m"`-style round-ups), the default cases pass.
3. Implement in `StatFormat.swift`: `pageNumber(_:locale:rounding:)` (both overloads) and `duration(_:locale:rounding:)` with `rounding: FloatingPointRoundingRule = .toNearestOrAwayFromZero`; pass the rule into the private `compact` and into the minute rounding of `duration`. For a rule other than `.toNearestOrAwayFromZero`, a private `round(_:_:)` first snaps a quotient lying within `1e-9 × max(1, |q|)` of a whole number onto it, then applies the rule; the default rule takes the existing path untouched, so default output is byte-identical. Extend the type's doc comment: a rounding rule may be passed; `.down` keeps a figure below the next step. `sidebarNumber` is not changed.
4. Run `swift test --filter StatFormatTests` — confirm pass. Run `swift test --filter MWStatsTests` and the app command — no regressions (23 existing call sites compile unchanged; none passes `StatFormat.pageNumber` or `.duration` as a function value, which a new parameter would break).

**Definition of done:**
- All `.down` cases and both floating-point cases pass; every existing `StatFormatTests` case passes unchanged.
- Default output unchanged for every caller; `sidebarNumber` untouched.
- The app builds and its tests pass.

**Risks specific to this stage:** The snap tolerance is far below any figure's precision (a tenth of an hour is 360 s; the tolerance is about 1e-9 of the quotient), so it cannot lift a real shortfall onto a step; the 3,599 s and 89,892 s cases pin that.

### Stage 3 — Every ladder's next step

**Goal:** `Milestones.upcoming(today:)` lists the next step of every ladder with one left, the streak's progress taken from the current run, ordered by share done.
**Design references:** §3 R1–R4; §5 Architecture (`NextMilestone`, `Milestones`), Data model, Performance, Failure and edge cases, Testing strategy (`MilestonesTests`)
**Touches:** `Packages/MiniWhisperCore/Sources/MWStats/Milestones.swift`, `Packages/MiniWhisperCore/Tests/MWStatsTests/MilestonesTests.swift`

**Steps (TDD):**
1. Write tests in `Packages/MiniWhisperCore/Tests/MWStatsTests/MilestonesTests.swift`, with the suite's `day(_:)`, `meeting(_:duration:words:)`, `milestones(meetings:days:)` and `milestones(_:total:)` helpers:
   - `upcomingStartsEveryEmptyLadderAtItsFirstStep`: one delivered dictation on `day(0)`, `upcoming(today: day(0))` equals `[streak 7 at 1, dictations 100 at 1, meetings 1 at 0, hours 1 at 0, words 10_000 at 0]` — every ladder present, empty ones at their first step and zero (R1, R2), shares 1/7 and 1/100 first, then the zeros in ladder order (R3).
   - `equalSharesFallBackToLadderOrder`: five meetings of one hour on `day(0)` — meetings 5 of 10 and hours 5 of 10 — so `.meetings` precedes `.hours`.
   - `anExhaustedLadderIsLeftOut`: `milestones(.dictations, total: 10_000).upcoming(today: day(0))` has no `.dictations`, and `milestones(.streak, total: 100)` has no `.streak`.
   - `theStreakStepComesFromTheLongestAndProgressFromTheCurrentRun`: dictations on `day(0)…day(7)` (longest 8) and `day(10)…day(12)` (current 3). `today: day(12)` and `today: day(13)` give `NextMilestone(ladder: .streak, step: 30, total: 3, best: 8)`; `today: day(14)` gives `total: 0, best: 8`.
   - `onTheBestRunNoBestIsNamed`: dictations on `day(0)…day(4)`, `today: day(4)` gives `NextMilestone(ladder: .streak, step: 7, total: 5)` with `best == nil`.
   - The existing `next(_:)` tests (`theNextStepCarriesTheRunningTotal`, `aStepReachedExactlyMovesTheNextStepOn`, `aLadderMetersItsLastStepUntilItIsExhausted`) stay unchanged: `next(.streak)` still reports the longest.
   Expected initial failure: build errors `value of type 'Milestones' has no member 'upcoming'` and `extra argument 'best' in call`.
2. Run `swift test --filter MilestonesTests` — confirm the build errors. Add `public var best: Double?` with `init(ladder:step:total:best: Double? = nil)` and `public func upcoming(today: String) -> [NextMilestone] { [] }`; re-run: the new cases fail as `#expect` failures, the existing ones pass.
3. Implement in `Milestones.swift`:
   - `NextMilestone`: `best` with the design's doc comment; the 14 existing three-argument constructions compile unchanged.
   - `Milestones`: store `private let streaks: Streaks` from `init` (both are `Equatable`, so the synthesised conformance holds). `upcoming(today:)` maps `Milestone.Ladder.allCases` through `next(_:)`; for `.streak` it keeps the step, sets `total` to `Double(streaks.current(today: today)?.days ?? 0)` and `best` to the longest when greater; it sorts by `fraction` descending, then `ladder.rawValue` ascending.
4. Run `swift test --filter MilestonesTests` — confirm pass. Run `swift test --filter MWStatsTests` and the app command — no regressions (`TimelineStats` still calls `next(_:)` for `Records.next` until Stage 5).

**Definition of done:**
- Five new `MilestonesTests` cases pass; every `next(_:)` test passes unchanged.
- `upcoming(today:)` makes no new pass over the snapshot: five `next(_:)` lookups plus `current(today:)`.
- The app builds and its tests pass.

**Risks specific to this stage:** None.

### Stage 4 — Milestone wording in the app

**Goal:** `MilestonesPanel` gains the static helpers that word an upcoming milestone: its title, its progress and its VoiceOver label.
**Design references:** §3 R2, R4, R5, R9; §5 Interfaces (Titles, Progress, Accessibility), Testing strategy (`AppTests/MilestonesPanelTests`); `DESIGN.md` Copy Tone
**Touches:** `App/Timeline/TimelinePanelsMore.swift` (`MilestonesPanel` static helpers only), `AppTests/MilestonesPanelTests.swift` (new)

**Steps (TDD):**
1. Create `AppTests/MilestonesPanelTests.swift`, shaped like `AppTests/SettingRowTests.swift` (`import Testing`, `@testable import MiniWhisper`, `@MainActor @Suite struct MilestonesPanelTests`, since `MilestonesPanel` is a `View`), with `private let english = Locale(identifier: "en_US")`:
   - `progressReadsPerLadder`, arguments of `NextMilestone` and expected text: meetings 21 of 25 → `"21 of 25"`; meetings 0 of 1 → `"0 of 1"`; dictations 1 of 100 → `"1 of 100"`; words 142,600 of 250,000 → `"142.6k of 250k"`; words 249,960 → `"249.9k of 250k"`; hours `2_400.0 / 3_600` of 1 → `"40 m of 1 h"`; hours 13.2 of 25 → `"13.2 h of 25 h"`; hours `89_892.0 / 3_600` of 25 → `"24.9 h of 25 h"`; hours `3_900.0 / 3_600` of 10 → `"1 h 5 m of 10 h"`; streak 2 of 7, best 5 → `"2 of 7 · best 5"`; streak 5 of 7 → `"5 of 7"`; streak 0 of 7, best 5 → `"0 of 7 · best 5"`.
   - `titlesUseTheReachedWording`: `title(.meetings, 1) == "First meeting"`, `(.meetings, 25) "25 meetings"`, `(.hours, 1) "First hour recorded"`, `(.hours, 25) "25 hours recorded"`, `(.words, 250_000) "250,000 words"`, `(.words, 1_000_000) "1 million words"`, `(.dictations, 1) "First dictation"`, `(.dictations, 100) "100 dictations"`, `(.streak, 7) "7-day streak"`, `(.streak, 100) "100-day streak"`, all with `locale: english`.
   - `aReachedMilestoneIsTitledAsBefore`: `title(Milestone(ladder: .words, value: 1_000_000, day: "2026-01-01")) == "1 million words"`.
   - `eachMeterIsOneSpokenLine`: `spoken(NextMilestone(ladder: .meetings, step: 25, total: 21)) == "Next milestone 25 meetings: 21 of 25"`; `spoken(streak 2 of 7, best 5) == "Next milestone 7-day streak: 2 of 7, best 5 days"`; `spoken(streak 0 of 7, best 1)` ends `", best 1 day"`.
   Expected initial failure: build error `type 'MilestonesPanel' has no member 'progress'` (and `'spoken'`, and no `title` overload taking a ladder and a value).
2. Run `xcodegen generate && xcodebuild … test -only-testing:AppTests/MilestonesPanelTests` — confirm the build error. Add stubs returning `""`; re-run: every case fails as an `#expect` failure.
3. Implement in `App/Timeline/TimelinePanelsMore.swift`, inside `MilestonesPanel`:
   - `static func title(_ ladder: Milestone.Ladder, _ value: Int, locale: Locale = .current) -> String`: today's switch, moved from `title(_ milestone:)`, formatting with `.number.locale(locale)`. `title(_ milestone:)` calls it.
   - `static func progress(_ next: NextMilestone, locale: Locale = .current) -> String`: meetings, dictations and words `StatFormat.pageNumber(next.total, locale:, rounding: .down) + " of " + StatFormat.pageNumber(next.step, locale:)`; hours `StatFormat.duration(next.total * 3_600, locale:, rounding: .down) + " of " + StatFormat.duration(Double(next.step) * 3_600, locale:)`; streak `"\(Int(next.total)) of \(next.step)"` plus `" · best \(Int(best))"` when `best` is set.
   - `static func spoken(_ next: NextMilestone, locale: Locale = .current) -> String`: `"Next milestone \(title): \(progress without the best part)"`, the streak adding `", best " + TimelineText.count(best, "day", "days")` when `best` is set.
4. Run the suite — confirm pass. Run the full app command — 615 + new cases pass. `swift test --filter MWStatsTests` unaffected.

**Definition of done:**
- `MilestonesPanelTests` passes; the full app suite passes.
- The panel still draws exactly as before: the helpers have no caller in a view yet except `title(_ milestone:)`, whose output is unchanged.

**Risks specific to this stage:** None.

### Stage 5 — The report carries upcoming milestones; the meters move to Milestones

**Category:** hybrid — full TDD for the report change in `MWStats`, plus a **platform-only / UI wiring** remainder (the two panels' layout), which no host test can observe and is verified by build, the app suite and the manual check below.
**Atomic by necessity:** the report's type change and `Records.next`'s removal stop the app compiling until `TimelinePage`, `MilestonesPanel` and `RecordsPanel` are updated, and splitting the move would leave a merge where neither panel shows meters. Old and new cannot coexist, so this stays one stage.
**Goal:** `TimelineReport.milestones` becomes a `MilestoneSummary` of reached and upcoming milestones; the Milestones panel draws "Next" and its meters; the Records panel shows records only.
**Design references:** §3 R1, R6–R10; §5 Architecture (`TimelineReport`/`TimelineStats`, `MilestonesPanel`, `RecordsPanel`), Interfaces, Control flow, Compatibility, Testing strategy (`TimelineStatsTests`, Acceptance); `DESIGN.md` (Timeline panel, Milestone strand, Meter bar, decision 87 motion)
**Touches:** `Packages/MiniWhisperCore/Sources/MWStats/TimelineStats.swift`, `Packages/MiniWhisperCore/Tests/MWStatsTests/TimelineStatsTests.swift`, `App/Timeline/TimelinePanelsMore.swift` (`RecordsPanel`, `MilestonesPanel`), `App/Timeline/TimelinePage.swift`

**Steps (TDD, core):**
1. Adjust and write tests in `Packages/MiniWhisperCore/Tests/MWStatsTests/TimelineStatsTests.swift`:
   - Delete `theNextMilestonesOfMeetingsHoursAndDictations` (its subject, `Records.next`, is removed).
   - `milestonesAppearAtOneReached`: the first expectation (`… .milestones == nil` with a 59-second meeting and 9,999 words) stays — R8, upcoming included; the second becomes `.milestones?.reached == [Milestone(ladder: .meetings, value: 1, day: "2026-03-03")]`.
   - `milestonesAreTheEightLatestOldestFirst`: `result.milestones == […]` becomes `result.milestones?.reached == […]`.
   - New `theSummaryListsEveryLaddersNextStep`: three meetings of 5,400 s on 2026-01-01…03 (`now` 2026-11-25) give `milestones?.next == [hours 10 at 4.5, meetings 10 at 3, words 10_000 at 0, dictations 1 at 0, streak 7 at 0 best 3]`; with `DayRow(day: "2026-02-01", delivered: 10_000)` added, `.dictations` is absent.
   - New `theSummaryUsesTheReportsLocalDay`: two meetings at 09:00 UTC on 2026-11-22 and 2026-11-23, `now: "2026-11-25T03:00:00Z"`. In `zone: "UTC"` today is 11-25, the run ended two days ago, and the streak reads `step: 7, total: 0, best: 2`; in `zone: "America/Los_Angeles"` today is 11-24, the run ended yesterday, and it reads `step: 7, total: 2`, no best. In each, the whole list equals `Milestones(snapshot, streaks: Streaks(snapshot)).upcoming(today:)` for that day, built from the same rows.
   Expected initial failure: build errors `value of type '[Milestone]' has no member 'reached'` and `… has no member 'next'`.
2. Run `swift test --filter TimelineStatsTests` — confirm the build errors. Add `public struct MilestoneSummary: Sendable, Equatable { public let reached: [Milestone]; public let next: [NextMilestone] }` nested in `TimelineReport`, change `milestones` to `MilestoneSummary?` and build it with `next: []`; re-run: the reached tests pass and the two new tests fail as `#expect` failures.
3. Implement in `TimelineStats.swift`: `milestones: milestones.latest.isEmpty ? nil : TimelineReport.MilestoneSummary(reached: milestones.latest, next: milestones.upcoming(today: today))`, using the `today` `compute` already has (`:236`); delete `Records.next` and its `[.meetings, .hours, .dictations].compactMap(milestones.next)` argument (`:273`); update the `milestones` doc comment ("reached and upcoming; from one reached").
4. Run `swift test --filter MWStatsTests` — confirm pass. The app does not compile yet; continue with the wiring below, in the same stage.

**Integration-verified remainder (UI wiring):**
5. `App/Timeline/TimelinePage.swift:104-106`: pass `report.milestones` as `MilestonesPanel(summary:play:)`. `TimelineModel.swift:124` (`report.milestones == nil`) compiles unchanged.
6. `MilestonesPanel`: `let summary: TimelineReport.MilestoneSummary`. Inside `TimelinePanel("Milestones")`, one `VStack(alignment: .leading, spacing: 0)` (the panel spaces its own children by `space.6`): the unchanged `MilestoneStrand` over `summary.reached`; then, only when `summary.next` is non-empty, "Next" in `.meta`, `DS.Colors.textTertiary`, `.padding(.top, DS.Space.s9)`, and the meters `.padding(.top, DS.Space.s5)`, both `.timelineFade(summary.reached.count)`. Meters: `HStack(alignment: .bottom, spacing: DS.Space.s8)` of five equal columns (`frame(maxWidth: .infinity, alignment: .leading)`), each a `VStack(alignment: .leading, spacing: DS.Space.s3)` of the title (`DS.TextStyle.body.weight(.medium)`, `DS.Colors.text`, `lineLimit(2)`), `MeterBar(fraction: next.fraction, index: index)`, and the progress (`.meta`, `.monospacedDigit()`, `DS.Colors.textSecondary`, `lineLimit(1)`); then `.accessibilityElement(children: .ignore)` and `.accessibilityLabel(Self.spoken(next))`. Columns past `summary.next.count` are `Color.clear.frame(maxWidth: .infinity, maxHeight: 0)`, as `MilestoneStrand` pads its rows. Bottom alignment lines the bars up under titles of one or two lines (Planning decision 2). Doc comment: "The eight latest milestones on a rail, oldest first, then the next step of each ladder, closest first."
7. `RecordsPanel`: delete the `if !records.next.isEmpty { HStack … }` block and `meter(_:index:)`; doc comment becomes "The longest, busiest and most of everything. A record of a kept meeting opens it; one of a deleted meeting says so and is not a control."
8. Run the app command — `** TEST SUCCEEDED **`, all app tests (including `MilestonesPanelTests`) pass. Run `swift test` — whole core package green.
9. Manual check (the acceptance in design §5 Testing strategy): `xcodebuild … build`, launch `.dd/Build/Products/Debug/Mini Whisper.app`, open Timeline on a profile with data. Milestones shows the rail, then "Next" and up to five meters, closest first, two-line titles keeping the bars level; Records has no meters and the same records; with Reduce Motion on, the meters show filled at once; VoiceOver reads each meter as one line. With no milestone reached the panel is absent.

**Definition of done:**
- `MWStatsTests` and the whole core package pass; the app builds and the full app suite passes.
- `Records.next` and `RecordsPanel.meter(_:index:)` no longer exist (`grep -rn "records.next\|func meter(" App Packages/MiniWhisperCore/Sources` returns nothing).
- The manual check above holds.
- A `### Changed` entry under `[Unreleased]` in `CHANGELOG.md`, worded as design §9 gives it, is added by `/feature-implement`'s main agent with this stage.

**Risks specific to this stage:** Five titles at ~133 pt each may wrap; titles take two lines and bottom alignment keeps the bars level, checked in step 9.

## Cross-cutting concerns

- **Security** — Not applicable (design §5 Security): no input, storage, network or trust boundary; all figures are local statistics already shown. No stage logs anything.
- **Performance** — `upcoming(today:)` is five constant-time `next(_:)` lookups plus one look at the last streak run (Stage 3); the report adds no pass over the snapshot (Stage 5). `StatFormat`'s default path is unchanged (Stage 2).
- **Observability** — Not applicable (design §5): a pure view with no failure mode.
- **Compatibility / migration** — No stored format changes. `TimelineReport.milestones` changes type and `Records.next` disappears; both live in `MWStats` and the app only, and Stage 5 updates every use in one stage. `StatFormat` and `NextMilestone` gain defaulted parameters (Stages 2–3), so every existing caller compiles unchanged and the app stays green after each stage.
- **Design language** — No token is introduced; the panel reuses Timeline panel, Milestone strand and Meter bar with existing `DS` spacing (`s3`, `s5`, `s8`, `s9`), type (`.body` medium, `.meta`) and colours (`text`, `textSecondary`, `textTertiary`), per `DESIGN.md`.

## Verification

Once Stage 5 lands:

1. `cd Packages/MiniWhisperCore && swift test` — exit 0, every run `✔`: the baseline's 1,720 tests less `theNextMilestonesOfMeetingsHoursAndDictations`, plus 15 new (5 in Stage 1, 3 in Stage 2, 5 in Stage 3, 2 in Stage 5), so 1,734.
2. `xcodegen generate && xcodebuild -project "Mini Whisper.xcodeproj" -scheme MiniWhisper -destination 'platform=macOS' -derivedDataPath .dd test` — `** TEST SUCCEEDED **`, 615 + 4 tests (Stage 4).
3. Open Timeline with data and check against design §3: the Milestones panel shows the rail unchanged, then "Next", then one meter per ladder with a step left, closest first (R1, R3, R6); an empty ladder reads its first step at zero (R2); the streak reads the current run with the best beside it when longer (R4); figures read as R5 gives them and never show the step before it is reached; the Records panel has no meters and the same records (R7); with no milestone reached the panel is absent (R8); VoiceOver reads each meter as one element (R9); meters draw in, or show filled at once under Reduce Motion (R10).

## Risks and open issues

1. **Floating-point round trip on hours.** Hours travel as `seconds / 3_600` and come back as `total × 3_600`, which lands a hair below whole minutes or tenths for about 3–5 % of values, so plain `.down` would read "1 h 4 m" for 65 minutes. Mitigation: Stage 2's snap within 1e-9 of a whole quotient, tested with two measured cases.
2. **Locale-dependent app tests.** `title` and `progress` format with the current locale; on a German machine "250,000 words" would read "250.000 words". Mitigation: a defaulted `locale:` parameter, pinned to `en_US` in the tests, as core figure tests already do.
3. **Layout fit at the minimum window.** Five columns in the 736 px page column leave about 133 pt each; the longest progress string, "0 of 100 · best 99", fits on one line at `type.meta`. Mitigation: `lineLimit(1)` on progress, two lines for titles, and the manual check in Stage 5 at 900 × 600.

## Planning decisions taken

1. **All five stages serial.** Stage 2 and Stage 3 change shared signatures (`StatFormat`, 23 call sites; `NextMilestone.init`, 14), which the independence rule keeps serial; Stage 3 depends on Stage 1, Stage 4 on Stages 2–3, Stage 5 on Stages 3–4 and Stage 4's file.
2. **Meters as bottom-aligned per-column stacks, not a three-row `Grid`.** Design §5 Interfaces asked for a `Grid` of three rows and for each column to be one accessibility element; a `Grid` column is not a SwiftUI view, so it cannot be one element. R9 (§3) wins: each column is a `VStack`, the five sit in an `HStack(alignment: .bottom)`, which keeps titles bottom-aligned and bars level, as the accepted mockup's `.meters` grid of `.meter` blocks does and as `RecordsPanel` draws meters today. Design §5 Interfaces corrected in place.
3. **Float snap in `StatFormat`'s directed rounding** (Stage 2): measured, not assumed — without it R5's "40 m of 1 h"-style figures fail for a few percent of values.
4. **`locale:` parameters on the app helpers**, defaulting to `.current`, so `AppTests` pin `en_US` as `StatFormatTests` does.
5. **`MilestonesPanel.spoken(_:)`** added as the testable source of R9's label; design §5 named only `title` and `progress`.
6. **"best 1 day" singular** in the spoken label, through the existing `TimelineText.count`; the design's ", best <n> days" assumed n > 1 (best can be 1 when the current run is 0).
7. **`MilestoneSummary` nested in `TimelineReport`**, as every other report type is (`Totals`, `Records`, …); the design's sketch placed it under a `// TimelineReport` heading without saying.
8. **Report-shape swap and the panel move in one stage** (Stage 5): the app cannot compile across a split, and a split would leave a merge with no meters anywhere.
9. **Design fact corrected in place:** §5 Compatibility listed `TimelineModel.swift:124` as a use to update; `report.milestones == nil` compiles for any optional, so it needs no edit.

## Deviations from the design

None — plan matches design v12 exactly.

## Deviations from plan

1. **Stage 3, `anExhaustedLadderIsLeftOut`.** As listed ("has no `.dictations`", "has no `.streak`") it passed on the `[]` stub, so step 2's "the new cases fail" did not hold for it. It now pins the remaining ladders in order: `[.streak, .meetings, .hours, .words]` for dictations at 10,000 and `[.dictations, .meetings, .hours, .words]` for a 100-day streak. It still proves the exhausted ladder absent, and fails on the stub.
2. **Stage 4, `aReachedMilestoneIsTitledAsBefore`.** It passed on the `""` stubs, so step 2's "every case fails" did not hold for it: it guards the output of `title(_ milestone:)`, which the stubs leave untouched until the implementation routes it through `title(_:_:locale:)`. Kept as a guard; the other three tests failed on the stubs.
3. **Stage 5, `TimelineStatsTests`.** `theSummaryListsEveryLaddersNextStep` pins the ladders left with dictations at 10,000, `[.hours, .meetings, .words, .streak]`, rather than only "`.dictations` is absent", as deviation 1 does. `theSummaryUsesTheReportsLocalDay` takes its two zones as test arguments: one test, two cases. Step 9's live check was replaced by an offscreen render of the panel (eight reached, five upcoming); the live checks are left to a person.

## Execution schedule

Batches run in order; a batch starts only when the previous one has fully landed. `/feature-implement` follows this table and demotes any batch it cannot verify to serial.

| Batch | Stages | Mode | Why this mode |
| --- | --- | --- | --- |
| 1 | Stage 1 | serial | `Streaks.current(today:)` is consumed by Stage 3; Stage 2 could share a batch on files alone but changes a shared signature (`StatFormat`, 23 call sites) |
| 2 | Stage 2 | serial | changes a shared signature (`pageNumber`, `duration`) |
| 3 | Stage 3 | serial | consumes `Streaks.current(today:)` from Stage 1; changes a shared signature (`NextMilestone.init`) |
| 4 | Stage 4 | serial | consumes `rounding:` (Stage 2) and `NextMilestone.best` (Stage 3) |
| 5 | Stage 5 | serial | consumes `upcoming(today:)` (Stage 3) and the helpers of Stage 4; edits Stage 4's file `TimelinePanelsMore.swift` |

**Critical path:** Stage 1 → Stage 2 → Stage 3 → Stage 4 → Stage 5 (5 of 5 stages).
