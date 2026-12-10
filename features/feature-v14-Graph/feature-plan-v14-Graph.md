# Graph — Implementation Plan v14

**Status:** Draft
**Date:** 2026-12-10
**Design:** [feature-design-v14-Graph.md](./feature-design-v14-Graph.md)

## Overview

The plan builds the Graph page, Rising and fading, the word cloud, Tag older meetings and the agent's `graph` / `get_graph` in 24 stages, cut into the design's three phases (§9). **Phase A** (Stages 1–13) lays every core rule: the new `MWGraph` module (people rule, ranges, facets, the graph, its cut and focus, movers, layout, projection, the agent query), `MeetingReading.meeting(_:)` and `VoiceStore.readPeople`, the filing marker and filing cost on `meeting.json`, the four config keys, v11's word components moved here, the agent command and tool, and the app's word-count file with its delete, Reset and disclosure paths; it closes with v11's document amendments. **Phase B** (Stages 14–16) builds Tag older meetings: the request and survey, the backfill actor, then the Settings row and dialog. **Phase C** (Stages 17–24) builds the page: DS colours and figures, the content source and model, the scene and motion, navigation with a page shell, the People and topics panel in 2D, Rising and fading and Words, the 3D view, and the closing docs and acceptance. Every rule lands host-tested in `MiniWhisperCore` or as a pure app unit before any SwiftUI consumes it. Each of the design's 40 requirements maps to at least one stage below.

## Development strategy — Test-Driven Development

Every behavior-changing stage in this plan follows the TDD cycle:

1. **Write the test first.** Add the test(s) that describe the new behavior.
2. **Run the test and confirm it fails.** Capture the failure to prove the test exercises the new behavior.
3. **Write the implementation.** The minimum code needed to satisfy the test.
4. **Run the test and confirm it passes.** Plus the surrounding suite, to catch regressions.

Stages that fit a sanctioned non-red-first category — non-TDD (scaffolding | config-only | integration-verified), behaviour-preserving refactor/deletion, characterization/guard tests, platform-only/UI wiring, external prerequisite (gated) — are labeled with that category and a one-line justification. Hybrid stages carry full TDD steps for their host-testable part and an *integration-verified remainder* naming its check.

**Swift's first red.** A stage that introduces a new type, member, argument or target cannot reach a red assertion first. The test target fails to build, and that build error is the expected initial failure: `error: cannot find 'X' in scope`, `value of type 'Y' has no member 'z'`, `extra argument 'z' in call`, `type 'E' has no member 'c'`, or for a new SwiftPM target `no such module 'MWGraph'`. The stage then scaffolds the minimal empty API (stubs returning empty values) and re-confirms red as Swift Testing failures (`✘ Test … recorded an issue … Expectation failed`) before implementing. No snapshot or golden references are used.

**Path shorthand.** `Sources/…` and `Tests/…` mean `Packages/MiniWhisperCore/Sources/…` and `Packages/MiniWhisperCore/Tests/…`. `Package.swift` means `Packages/MiniWhisperCore/Package.swift`. `App/…`, `AppTests/…`, `project.yml`, `CLAUDE.md`, `README.md` and `DESIGN.md` are at the repository root.

**Runners and commands.** Each was run once before drafting, on `main` at `d67f12e`, 2026-12-10:

| Layer | Command | Baseline |
|---|---|---|
| Core package tests (Swift Testing) | `cd Packages/MiniWhisperCore && swift test` | exit 0; 20 `✔ Test run with …` lines (one per test target), 1,903 tests in total, 0 `✘` |
| One suite or target | `cd Packages/MiniWhisperCore && swift test --filter <SuiteOrTarget>` | — |
| App tests (Swift Testing via xcodebuild) | `xcodegen generate && xcodebuild -project "Mini Whisper.xcodeproj" -scheme MiniWhisper -destination 'platform=macOS' -derivedDataPath .dd test` | `✔ Test run with 682 tests in 63 suites passed` + `** TEST SUCCEEDED **` |
| App build-only check | the same, with `build` in place of `test` | `** BUILD SUCCEEDED **` (built as part of the test run above) |

Read the `✔/✘ Test run with N tests…` lines, not the XCTest `Executed 0 tests` lines (CLAUDE.md). A new test target adds one `✔ Test run` line, so after Stage 1 the core run prints 21. Neither runner skips on a missing artefact; no integration test (`MW_INTEGRATION`) is added.

**Per-stage regression rule.**
- A stage touching only `Packages/MiniWhisperCore` runs the full `swift test` plus the app build-only check, because the app imports every core module it links.
- A stage touching `App/`, `AppTests/` or `project.yml` also runs the full app test command.
- Concurrency: `swift test` locks its `.build` folder, so two runs share a checkout only one at a time; in separate worktrees they run side by side. `xcodebuild … test` launches the app test host (`Mini Whisper`, one bundle id), the shared resource that keeps two app-test stages out of one batch.

**Conventions grounded in the repo.**
- **Registration is explicit** (CLAUDE.md).
  - A new target goes into `Package.swift` `targets:` and `products:`, and a new target dependency into its `dependencies:`. `MWGraph`, `MWGraphTests` and the `MWTestSupport` → `MWGraph` edge land in Stage 1; `MWAgentAccess` → `MWGraph` in Stage 9.
  - The app links each core product by name in `project.yml` (`targets.MiniWhisper.dependencies`), so the app's first `import MWGraph` (Stage 17) adds `product: MWGraph`.
  - New files inside an existing target or app folder are auto-discovered: SwiftPM by folder, xcodegen by folder source after `xcodegen generate`. The new `App/Graph/` folder is picked up the same way.
  - `NaturalLanguage` (Stage 11) is an Apple framework, autolinked by `import`; it is no package dependency.
- **Test locations** follow `Tests/<Module>Tests/<Type>Tests.swift` with `@Suite struct <Type>Tests`. Siblings:
  - `Tests/MWStatsTests/StreaksTests.swift` (pure rules on an injected `now` and calendar) for every `MWGraphTests` file;
  - `Tests/MWStatsTests/WordCountTests.swift` for `WordTallyTests` and `WordCloudTests`; `Tests/MWStatsTests/StatsStoreTests.swift` (actor over a `TempDirectory`) for `WordCacheTests`; `Tests/MWStatsTests/MeetingReconcilerTests.swift` is extended;
  - `Tests/MWMeetingsTests/MeetingFilingTests.swift`, `MeetingModelTests.swift`, `MeetingStoreTests.swift`; `Tests/MWVoicesTests/VoiceStoreTests.swift`; `Tests/MWConfigTests/ConfigCodingTests.swift`;
  - `Tests/MWMeetingPipelineTests/FilingPromptTests.swift` for `BackfillPromptTests` and `BackfillSurveyTests`; `Tests/MWMeetingPipelineTests/MeetingControllerFilingTests.swift` (`FakeSummarizer`, `FakeUsageStore`) for `FilingBackfillTests`;
  - `Tests/MWAgentAccessTests/MeetingsCLITests.swift`, `MCPServerTests.swift`, `AgentMeetingsTests.swift` are extended;
  - app side: `AppTests/TimelineModelTests.swift` for `GraphModelTests`, `AppTests/TimelineSourceTests.swift` for `GraphSourceTests`, `AppTests/PanelPlaybackTests.swift` for `GraphSceneTests`, `AppTests/ProjectsModelTests.swift` for `BackfillModelTests`; `AppTests/DSTests.swift`, `MainNavigationModelTests.swift`, `MainWindowModelTests.swift`, `MenuModelTests.swift`, `MeetingsListModelTests.swift`, `MeetingWindowModelTests.swift`, `MeetingCoordinatorTests.swift` are extended.
- **The new test target** `MWGraphTests` has no `resources:`; its fixtures are hand-built in code.
- **Shared fakes and builders.**
  - Shared helpers live in the library target `Sources/MWTestSupport`: `GraphFixtures.swift` (Stage 4: facet, speaker and stored-meeting builders) and `GraphLibrary.swift` (Stage 8: an in-memory `MeetingReading` whose index rows carry end times and durations). Later stages reuse them and never edit them.
  - `FakeSummarizer`, `FakeUsageStore`, `TempDirectory`, `MeetingFixtures`, `CapturingLogSink` with `Log.withSinks`, and `VirtualClock` are reused.
  - App tests cannot import `MWTestSupport`; they use stubs, `AppTests/ManualClock.swift`, and explicit times passed to pure functions.
- **Dates** are an injected `now` and `Calendar` with a fixed time zone; a DST case uses `Europe/London`.
- **No real name, word or figure** appears in fixtures (storm §4); names are invented.

## Requirements coverage map

| Design req | Delivered by stage(s) |
| --- | --- |
| R1: Graph destination: sidebar row, ⌘4, menu row, back pill "Graph" | Stage 20 |
| R2: Settings sidebar fits at 900 × 600 with five rows | Stage 20 |
| R3: A return restores focus and scroll, no motion | Stage 18, Stage 20 |
| R4: Counted meetings | Stage 4, Stage 8, Stage 18 |
| R5: Nodes and their weight | Stage 4 |
| R6: People rule | Stage 1 |
| R7: Links and their weight | Stage 4 |
| R8: People / Topics / Both switch | Stage 4, Stage 18, Stage 21 |
| R9: The whole view's cut | Stage 5 |
| R10: Focus view and walking | Stage 5, Stage 18, Stage 21 |
| R11: Open a meeting from the focus list | Stage 18, Stage 21 |
| R12: 2D and 3D | Stage 7, Stage 19, Stage 23 |
| R13: Range switch | Stage 1, Stage 18, Stage 20 |
| R14: Thin states and the pointer | Stage 18, Stage 20, Stage 21 |
| R15: Rising and fading rule | Stage 6 |
| R16: Rising and fading limits | Stage 6 |
| R17: A mover opens its focus | Stage 18, Stage 22 |
| R18: Word cloud | Stage 11, Stage 18, Stage 22 |
| R19: Cloud threshold | Stage 11, Stage 22 |
| R20: `word-counts.json` | Stage 12, Stage 13 |
| R21: A word opens Search | Stage 18, Stage 22 |
| R22: Tag older meetings candidates | Stage 3, Stage 14 |
| R23: One request a candidate | Stage 14, Stage 15 |
| R24: v13's filing rules | Stage 15 |
| R25: Confirmation | Stage 14, Stage 16 |
| R26: Progress and cancel | Stage 15, Stage 16 |
| R27: Failure handling | Stage 15, Stage 16 |
| R28: Resume | Stage 15, Stage 16 |
| R29: Spend | Stage 3, Stage 15, Stage 16 |
| R30: `meetings graph` and `get_graph` | Stage 8, Stage 9 |
| R31: Focus argument | Stage 8, Stage 9 |
| R32: Local; nothing named in `stats/` or a log | Stage 9, Stage 15, Stage 18 (cross-cutting, see *Security*) |
| R33: Platform, no new dependency | Stage 1, Stage 7, Stage 21 (every stage) |
| R34: Settings in `config.json` | Stage 10, Stage 18 |
| R35: Motion and Reduce Motion | Stage 19, Stage 21, Stage 23 |
| R36: Performance | Stage 18, Stage 19, Stage 21 |
| R37: Accessibility | Stage 21, Stage 22 |
| R38: Design language; six `pending v14` changes become code | Stage 17, Stage 20, Stage 21, Stage 22, Stage 23 |
| R39: Compatibility of files written before | Stage 3, Stage 10 |
| R40: Documents | Stage 13, Stage 16, Stage 24 (CHANGELOG per phase by `/feature-implement`) |

## Stages

### Phase A — foundations

### Stage 1 — `MWGraph` module, the people rule and the ranges
**Goal:** Register `MWGraph` and its test target, and land the people rule (R6) and the three ranges and two mover windows as dates.
**Scheduling note:** a TDD stage that also establishes `MWGraphTests` and the registration every later graph stage relies on, so it runs alone.
**Design references:** §5 Architecture (`PersonIndex`, `GraphRange`, registration), §5 Data model (People, Node ids, Ranges), §5 Interfaces (`PersonIndex`, `GraphRange`), R6, R13, R15, R33
**Touches:** `Package.swift` (`MWGraph` target depending on `MWMeetings`, `MWVoices`, `MWNaming`, `MWSupport`; `MWGraph` product; `MWGraphTests` test target depending on `MWGraph` and `MWTestSupport`; `MWTestSupport` gains `MWGraph`); `Sources/MWGraph/PersonIndex.swift` (create: `PersonIndex`, `PersonKey`); `Sources/MWGraph/MeetingFacet.swift` (create, holding only `SpeakerRef` and `SpeakerRef(_ label: SpeakerLabel)` for now); `Sources/MWGraph/GraphRange.swift` (create: `GraphRange`, its `start(now:calendar:)`, and the movers' `recentWindow` / `earlierWindow`); `Tests/MWGraphTests/PersonIndexTests.swift`, `Tests/MWGraphTests/GraphRangeTests.swift` (create)

**Steps (TDD):**
1. Write the tests.
   - `PersonIndexTests`: the user (`isUser`), an empty name and `SpeakerLabel.defaultName(id)` give nil; a speaker whose `person` is a known person's id resolves to it, and one whose `person` is in a person's `aliases` resolves to that person; a link to the user's person gives nil; an unlinked speaker whose `NameFold.key` matches exactly one person's name resolves to it ("Zoë" and "zoe"); two people sharing that name leave it a name key; a speaker linked to a forgotten person falls to rule 3 or 4; `name(of:)` gives the person's current name; `PersonKey.id` is `person:<lowercase uuid>` or `name:<folded>`.
   - `GraphRangeTests`: `all` has no start; `90d` starts at the local midnight 89 days before `now`; `12m` at the local midnight 12 calendar months before, across a month end (31 March → 31 March, 29 February → 28 February) and a DST change in `Europe/London`; the recent window is today plus the 29 days before, the earlier window the 30 days before that, with exact edges; raw values `all`, `12m`, `90d`.

   Expected initial failure: `no such module 'MWGraph'` until the target exists, then `cannot find 'PersonIndex' in scope` and `cannot find 'GraphRange' in scope`.
2. Run `swift test --filter "PersonIndexTests|GraphRangeTests"` — confirm. Add the targets and scaffold empty types; re-confirm red as expectation failures.
3. Implement `PersonIndex(people:)` with the four ordered rules of §5 Data model › People, and `GraphRange`.
4. Run — pass. Full `swift test` (21 `✔ Test run` lines) and the app build-only check — green.

**Definition of done:**
- `MWGraph` and `MWGraphTests` are registered; the module imports no AppKit or SwiftUI.
- R6's four rules and the range dates are asserted.

**Risks specific to this stage:** Calendar arithmetic across month ends; the tests pin both month-end cases.

### Stage 2 — `MeetingReading.meeting(_:)` and `VoiceStore.readPeople`
**Goal:** Readers can fetch `meeting.json` alone, and an agent can read the remembered people without moving or writing `voices.json`.
**Scheduling note:** a TDD stage that widens a shared protocol, so it runs alone.
**Design references:** §5 Interfaces (`MeetingReading`, `VoiceStore.readPeople`), §5 Architecture (every site of `MeetingReading.meeting(_:)`), §5 Security (Agents stay read-only), §5 Failure cases (`voices.json` unreadable, agent)
**Touches:** `Sources/MWMeetings/MeetingStore.swift` (`MeetingReading` gains `meeting(_:)`, with a default `try load(id).meeting` in a protocol extension; `MeetingStore`'s nonisolated `meeting(_:)` satisfies it); `Sources/MWAgentAccess/AgentMeetings.swift` (`meeting(_:)` over `base.meeting`, throwing `CocoaError(.fileReadNoSuchFile)` for a test call); `Sources/MWStats/MeetingReconciler.swift` (`MeetingSource` refines `MeetingReading` and drops its own `index`, `load`, `meeting` declarations); `Sources/MWVoices/VoiceStore.swift` (`public static func readPeople(directory:) -> [Person]`); `Tests/MWAgentAccessTests/AgentMeetingsTests.swift`; `Tests/MWMeetingsTests/MeetingStoreTests.swift`; `Tests/MWVoicesTests/VoiceStoreTests.swift`

**Steps (TDD):**
1. Write the tests.
   - `AgentMeetingsTests`: `meeting(_:)` returns a kept meeting's `Meeting`; a test call's throws.
   - `MeetingStoreTests`: `meeting(_:)` through an `any MeetingReading` existential returns `meeting.json`.
   - `VoiceStoreTests`: `readPeople` returns the people of a written file; returns `[]` for a missing directory; returns `[]` for a corrupt file, which stays in place byte for byte with no `voices.json.bak` created.

   Expected initial failure: `value of type 'AgentMeetings' has no member 'meeting'` and `type 'VoiceStore' has no member 'readPeople'`.
2. Run `swift test --filter "AgentMeetingsTests|MeetingStoreTests|VoiceStoreTests"` — confirm. Scaffold and re-confirm red.
3. Implement. `readPeople` decodes with `MeetingCoding.decoder()` and never calls `readFromDisk()`.
4. Run — pass. Full `swift test` and the app build-only check — green (the default implementation covers `InMemoryReader`, `CountingReader`, `StubMeetingLibrary`, `GatedLibrary`, `BrokenIndex` and `OneMeeting` unchanged).

**Definition of done:** Every `MeetingReading` conformer compiles unchanged; agents gain a read and no write.

**Risks specific to this stage:** None.

### Stage 3 — The filing marker, the filing cost and `MeetingStore.amend`
**Goal:** `meeting.json` can record that a filing request was answered and what Tag older meetings spent, every summary-spend sum includes that cost, and one actor call amends a stored meeting.
**Design references:** §5 Data model (`meeting.json` keys, `Meeting.awaitsFiling`), §5 Interfaces (`amend`, `awaitsFiling`), §5 Architecture (sites of `MeetingFiling.asked`, `Billing.filingCostUSD`), §5 Compatibility, R22, R29, R39
**Touches:** `Sources/MWMeetings/MeetingFiling.swift` (`asked`, `isEmpty` false when asked, `CodingKeys`, `init(from:)`, `encode(to:)` writing it only when true, `adopt` setting it); `Sources/MWMeetings/MeetingModel.swift` (`Billing.filingCostUSD` with defaulted `init` argument, coding absent→0 and written only when not 0; `Meeting.totalCostUSD`; `Meeting.awaitsFiling`); `Sources/MWMeetings/MeetingStore.swift` (`amend(_:_:)`); `Sources/MWStats/MeetingFigures.swift` (`usd.summary`); `Sources/MWStats/StatsSeed.swift` (summary spend); `Sources/MWMeetingPipeline/MeetingController.swift` (`stoppedCost`); `Tests/MWMeetingsTests/MeetingFilingTests.swift`, `MeetingModelTests.swift`, `MeetingStoreTests.swift`; `Tests/MWStatsTests/MeetingFiguresTests.swift`, `StatsSeedTests.swift`; `Tests/MWMeetingPipelineTests/MeetingControllerFilingTests.swift`

**Steps (TDD):**
1. Write the tests.
   - `MeetingFilingTests`: `adopt` sets `asked` even when it stores nothing; `asked` alone makes `isEmpty` false; it round-trips; it is absent from the JSON when false; a file without it decodes as false.
   - `MeetingModelTests`: `filingCostUSD` round-trips, is absent when 0 and decodes as 0 from an older `meeting.json` (the existing fixture); `totalCostUSD` includes it; `awaitsFiling` is true for a kept, ended, summarised, unfiled meeting with no answered request, and false for each clause of R22 broken in turn (a test call, no end, no summary, `asked`, a project, tags), and true for a hand-cleared project.
   - `MeetingStoreTests`: `amend` reads, changes and writes `meeting.json` and its index row in one call; it throws for a missing meeting and writes nothing.
   - `MeetingFiguresTests`, `StatsSeedTests`: summary spend includes `filingCostUSD`.
   - `MeetingControllerFilingTests`: a stopped meeting's cost event includes `filingCostUSD`; a summary whose reply carries a block stores `filing.asked`.

   Expected initial failure: `value of type 'MeetingFiling' has no member 'asked'`, `extra argument 'filingCostUSD' in call`, `value of type 'MeetingStore' has no member 'amend'`.
2. Run `swift test --filter "MeetingFilingTests|MeetingModelTests|MeetingStoreTests|MeetingFiguresTests|StatsSeedTests|MeetingControllerFilingTests"` — confirm. Scaffold and re-confirm red.
3. Implement. `MeetingFigures.version` stays as it is (§5 Compatibility).
4. Run — pass. Full `swift test` and the app build-only check — green. A simulation of the marker against today's suite (planning) broke no existing test.

**Definition of done:**
- Both values are written only when set, so a meeting no request answered is written as before (R39).
- Every summary-spend sum in the core includes the filing cost.

**Risks specific to this stage:** Every summary written after this stage carries `"asked": true`; older builds ignore and drop it (§5 Compatibility), and Sparkle never downgrades.

### Stage 4 — `MeetingFacet` and `MeetingGraph`
**Goal:** Nodes and links from facets, a people index and the kinds, in rank order, with the meetings behind a node and a link.
**Design references:** §5 Data model (Facet, Node ids, Order, Lifetimes), §5 Interfaces (`MeetingGraph`, `GraphNode`, `GraphLink`, `NodeKinds`), §5 Performance (Graph), R4, R5, R7, R8
**Touches:** `Sources/MWGraph/MeetingFacet.swift` (add `MeetingFacet` with `init?(meeting:)`, and `static func counted(_:in:now:calendar:)` keeping facets of 60 s or more that started in the range); `Sources/MWGraph/MeetingGraph.swift` (create: `NodeKind`, `NodeKinds`, `GraphNode`, `GraphLink`, `MeetingGraph`); `Sources/MWTestSupport/GraphFixtures.swift` (create: `GraphFixtures.facet(…)`, `.speaker(…)`, `.person(…)` and `.stored(…)` building a `LoadedMeeting` with speakers, end time, summary and filing); `Tests/MWGraphTests/MeetingFacetTests.swift`, `Tests/MWGraphTests/MeetingGraphTests.swift` (create)

**Steps (TDD):**
1. Write the tests.
   - `MeetingFacetTests`: fields from a meeting; nil for a test call and for a meeting without an end; `awaitsFiling` copied; `counted` drops facets under 60 s and before the range's start.
   - `MeetingGraphTests` on hand-built facets: a node's weight is its meetings; a link's weight its shared meetings; person–person, person–topic and topic–topic links, a project with its tags included; a project and a tag of the same text are two nodes; `project:` ids lower-cased; kinds `people`, `topics`, `both`; rank order and each tie-break (meetings, latest start, folded name, id) for nodes and links; a name node shows its newest meeting's spelling and a person node the person's current name; `meetings(of:)` newest first; `meetings(shared:_:)`; a meeting with people and no topics adds no cross-kind link; `meetingCount`.

   Expected initial failure: `cannot find 'MeetingFacet' in scope` and `cannot find 'MeetingGraph' in scope`.
2. Run `swift test --filter "MeetingFacetTests|MeetingGraphTests"` — confirm. Scaffold and re-confirm red.
3. Implement in one pass over the facets.
4. Run — pass. Full `swift test` and the app build-only check — green.

**Definition of done:** R4's counting filter lives once, in `MeetingFacet.counted`, for the app and the agent alike; R5, R7 and R8 are asserted.

**Risks specific to this stage:** None.

### Stage 5 — `GraphCut` and `GraphFocus`
**Goal:** The whole view's nodes and links (R9) and a focus centre with its neighbours and meetings (R10).
**Design references:** §5 Interfaces (`GraphCut`, `GraphFocus`), §5 Data model (Order), R9, R10
**Touches:** `Sources/MWGraph/GraphCut.swift`, `Sources/MWGraph/GraphFocus.swift` (create); `Tests/MWGraphTests/GraphCutTests.swift`, `Tests/MWGraphTests/GraphFocusTests.swift` (create). Reuses `GraphFixtures` without editing it.

**Steps (TDD):**
1. Write the tests.
   - `GraphCutTests`: 12 people and 12 topics in Both, 24 leading nodes otherwise; links only between drawn nodes, strongest first, at most `5 × nodes / 4` (rounded down); every drawn node keeps its strongest link even past the cap; fewer nodes than the cut.
   - `GraphFocusTests`: up to 12 neighbours, strongest first, then ordered people, projects, tags; each neighbour's shared count and shared meeting ids; the centre's meetings newest first; nil for an unknown centre.

   Expected initial failure: `cannot find 'GraphCut' in scope` and `cannot find 'GraphFocus' in scope`.
2. Run `swift test --filter "GraphCutTests|GraphFocusTests"` — confirm. Scaffold and re-confirm red.
3. Implement.
4. Run — pass. Full `swift test` and the app build-only check — green.

**Definition of done:** R9's cut and R10's data are asserted.

**Risks specific to this stage:** The "every node keeps its strongest link" rule can exceed the cap; the test fixes the expected count for that case.

### Stage 6 — `Movers`
**Goal:** Rising and fading over the fixed 30-day windows.
**Design references:** §5 Interfaces (`Movers`), §5 Data model (Ranges), R15, R16
**Touches:** `Sources/MWGraph/Movers.swift` (create: `Movers`, `MoverList`, `Mover`); `Tests/MWGraphTests/MoversTests.swift` (create). Reuses `GraphFixtures` without editing it.

**Steps (TDD):**
1. Write `MoversTests`: share = meetings ÷ counted meetings in a window; nil when either window has 4 counted meetings, a list at 5; a node with 2 meetings across both windows is left out, 3 qualifies; a move of 9.9 points is left out, 10 listed; at most 3 rising and 3 fading, largest move first; every kind is considered, whatever the switch; facets outside both windows ignored.

   Expected initial failure: `cannot find 'Movers' in scope`.
2. Run `swift test --filter MoversTests` — confirm. Scaffold and re-confirm red.
3. Implement over `MeetingGraph.build` per window with kinds Both.
4. Run — pass. Full `swift test` and the app build-only check — green.

**Definition of done:** Each limit is asserted one below and at its value.

**Risks specific to this stage:** None.

### Stage 7 — `GraphLayout` and `GraphProjection`
**Goal:** Settled 2D and 3D positions, the focus orbit and sphere, and the 3D camera's projection, as pure geometry.
**Design references:** §5 Interfaces (`GraphLayout`), §5 Architecture (`GraphProjection`), §5 Interfaces › Graph page (Whole view 2D/3D, Focus view), §5 Control flow (Motion: camera), §5 Performance (Layout), R12, R33
**Touches:** `Sources/MWGraph/GraphLayout.swift` (create: `LayoutNode` with id and label size, `GraphPoint`, `GraphSize`, `GraphLayout`); `Sources/MWGraph/GraphProjection.swift` (create: `GraphCamera` with turn, tilt, distance; `project(_:)` → point, scale, opacity); `Tests/MWGraphTests/GraphLayoutTests.swift`, `Tests/MWGraphTests/GraphProjectionTests.swift` (create)

**Steps (TDD):**
1. Write the tests.
   - `GraphLayoutTests`: the same input gives the same output (seeded, no randomness); every 2D point keeps its label box inside the size; no two 2D label boxes overlap on a 24-node fixture; on a two-cluster fixture linked nodes sit closer than unlinked ones; 3D points lie within the sphere's radius; `orbit` leaves the sector below the centre clear (300° used) and spaces `count` points evenly; `sphere` gives `count` points at `radius`.
   - `GraphProjectionTests`: turn 0 and tilt 0 with a flat point is the identity at scale 1; a nearer point has a larger scale than a farther one; opacity stays within 0.36…1; the drag rates (0.008 rad and 0.006 rad a point) and the ±1.1 rad tilt clamp.

   Expected initial failure: `cannot find 'GraphLayout' in scope` and `cannot find 'GraphCamera' in scope`.
2. Run `swift test --filter "GraphLayoutTests|GraphProjectionTests"` — confirm. Scaffold and re-confirm red.
3. Implement: 520 iterations in 2D and 380 in 3D, quadratic in nodes, with label-box separation in 2D.
4. Run — pass. Full `swift test` and the app build-only check — green.

**Definition of done:** The properties of §5 Testing strategy for layout and projection are asserted, not pixels.

**Risks specific to this stage:** A force layout can fail to separate labels on a dense fixture; the overlap test runs on the densest case (24 nodes with long labels) and the implementation adds a final overlap-resolution pass.

### Stage 8 — `GraphQuery`
**Goal:** The agent's answer: every node and link in the range, movers, and the focus form, encoded as JSON.
**Design references:** §5 Interfaces (`GraphQuery`, Agent access › Answer, focus matching), §5 Control flow (Agent), §5 Failure cases (`--focus` errors, more than 2,000 links), R30, R31
**Touches:** `Sources/MWGraph/GraphQuery.swift` (create: `GraphQuery`, `GraphAnswer`, `GraphQueryError`); `Sources/MWTestSupport/GraphLibrary.swift` (create: in-memory `MeetingReading` over `LoadedMeeting`s whose index rows carry end time and duration); `Tests/MWGraphTests/GraphQueryTests.swift` (create). Reuses `GraphFixtures` without editing it.

**Steps (TDD):**
1. Write `GraphQueryTests` on a `GraphLibrary` fixture with an injected `now` and calendar:
   - the JSON for a fixture, keys and order as §5 Interfaces shows, via `MeetingCoding.encoder()`;
   - `since` present for `90d` and `12m`, absent for `all`; `meetings` counts counted meetings only (a 30 s meeting and an unfinished one left out);
   - `movers` always present, empty lists when short;
   - with more than 2,000 links, the strongest 2,000 and `linksOmitted`;
   - focus by node id and by folded name: `nodes` the centre then its neighbours, `links` only those touching the centre with `meetingIDs`, `focus.meetingIDs` newest first;
   - no match: `no person, project or tag named "<text>" in this range`; several: `"<text>" names K nodes: <ids>; pass one of the ids`;
   - an unreadable `meeting.json` is skipped.

   Expected initial failure: `cannot find 'GraphQuery' in scope`.
2. Run `swift test --filter GraphQueryTests` — confirm. Scaffold and re-confirm red.
3. Implement: read the index, `meeting(_:)` each entry, build facets, keep `MeetingFacet.counted`, build with kinds Both.
4. Run — pass. Full `swift test` and the app build-only check — green.

**Definition of done:** R30's and R31's JSON and both focus errors are asserted.

**Risks specific to this stage:** None.

### Stage 9 — `mini-whisper meetings graph` and `get_graph`
**Goal:** The CLI command and the MCP tool return the graph, read-only.
**Scheduling note:** a TDD stage that changes two shared initialisers and a `Package.swift` edge, so it runs alone.
**Design references:** §5 Interfaces (Agent access: CLI, MCP), §5 Control flow (Agent), §5 Observability (`cli: graph`, `mcp: tools/call get_graph`), §5 Security (Logs), R30, R31, R32
**Touches:** `Package.swift` (`MWAgentAccess` gains `MWGraph`); `Sources/MWAgentAccess/MeetingsCLI.swift` (`init` gains `people: [Person] = []`; `graph` in `commands`, the usage line, option parsing in either order with a trailing `--json`); `Sources/MWAgentAccess/MCPServer.swift` (`init` gains `people: [Person] = []`; tool `get_graph` with optional `range` and `focus`, each `maxLength: MCP.maximumStringLength`; dispatch); `App/AgentCommand.swift` (passes `VoiceStore.readPeople(directory: AppDelegate.configDirectory)` to both); `Tests/MWAgentAccessTests/MeetingsCLITests.swift`, `Tests/MWAgentAccessTests/MCPServerTests.swift`

**Steps (TDD):**
1. Write the tests.
   - `MeetingsCLITests`: `graph` prints the JSON and exits 0; `--range 90d --focus <id>` and the reverse order agree; a trailing `--json` changes nothing; a missing value, `--range 7d` and `--bogus` exit 2 with the usage; both focus errors exit 2; the usage text gains the graph line (the existing prefix assertion still holds); the log line is `cli: graph`, with no focus text (`CapturingLogSink`).
   - `MCPServerTests`: `toolsListHasFourReadOnlyToolsWithSchemas` becomes five tools with `get_graph` last, read-only and closed-world; `get_graph` returns the JSON; an unknown range is an `isError` result naming `all, 12m or 90d`; a focus error is an `isError` result; an over-long string is the existing invalid-params error.

   Expected initial failure: the CLI's usage-error exit 2 for `graph` (assertion), and `extra argument 'people' in call`.
2. Run `swift test --filter "MeetingsCLITests|MCPServerTests"` — confirm. Scaffold and re-confirm red.
3. Implement over `GraphQuery.run`, and pass `readPeople` from `AgentCommand`.
4. Run — pass. Full `swift test`, the app build-only check and the full app test command (`App/AgentCommand.swift` changed) — green.

**Definition of done:**
- The four existing commands and tools are unchanged.
- `AgentCommand` hands the agent a reader and a list of people, still no config and no write.

**Risks specific to this stage:** None.

### Stage 10 — The four graph keys in `config.json`
**Goal:** The range, kinds, view and cloud size persist with their fallbacks.
**Design references:** §5 Data model (`config.json`), §5 Architecture (`Config`'s four keys), §5 Compatibility, R34, R39
**Touches:** `Sources/MWConfig/Config.swift` (`graphRange`, `graphNodes`, `graphView` as validated `String`s with their allowed sets, `graphCloudWords: Int`; `Key` constants, `Key.all`, `init(from:)` with `try?`, `encode(to:)`, `validated()`); `Tests/MWConfigTests/ConfigCodingTests.swift`

**Steps (TDD):**
1. Write `ConfigCodingTests`: defaults `all`, `both`, `2d`, 40; a round trip; each unknown string reads as its default; a wrong-typed value reads as the default; `graph_cloud_words` 44 → 40, 45 → 50, 5 → 20, 130 → 100; a config written before this version decodes unchanged and keeps unknown keys in `extra`.

   Expected initial failure: `value of type 'Config' has no member 'graphRange'`.
2. Run `swift test --filter ConfigCodingTests` — confirm. Scaffold and re-confirm red.
3. Implement, following `typing_wpm` for the clamped integer.
4. Run — pass. Full `swift test` and the app build-only check — green.

**Definition of done:** R34's four keys and their validation are asserted.

**Risks specific to this stage:** None.

### Stage 11 — `WordTally` and `WordCloud`
**Goal:** A meeting's noun counts and topic words, and the cloud of the top N terms built from entries.
**Design references:** §5 Architecture (`MWStats` word components), §5 Data model (`word-counts.json`), v11 design §5 Control flow (Word tally, Cloud), R18, R19
**Touches:** `Sources/MWStats/WordTally.swift` (create, with `WordEntry`); `Sources/MWStats/WordCloud.swift` (create: `WordCloud.build(entries:excluding:limit:)`); `Tests/MWStatsTests/WordTallyTests.swift`, `Tests/MWStatsTests/WordCloudTests.swift` (create)

**Steps (TDD):**
1. Write the tests (v11 Stage 23's cases, plus `limit`).
   - `WordTallyTests`: English nouns kept and personal names dropped; lemmas lower-cased; the fallback path (forced through an injectable noun-support predicate) keeps words of three or more letters that are not numbers, with `nouns: false`; the 200 and 600 limits break ties alphabetically; topics from `SummaryDocument(markdown:).topics` through the same filter, skipped when `isFourSection`.
   - `WordCloudTests`: topic counts tripled; fallback-entry terms in half or more of those entries dropped; fallback entries ignored while fewer than five; names excluded; nil below 5 entries or below 30 terms (R19); `limit` 20 and 100 (and a term count below the limit shows every term); sized by rank band 10/20/30/rest of the shown terms; FNV-1a 64 order stable across runs.

   Expected initial failure: `cannot find 'WordTally' in scope` and `cannot find 'WordCloud' in scope`.
2. Run `swift test --filter "WordTallyTests|WordCloudTests"` — confirm. Scaffold and re-confirm red.
3. Implement with `NLLanguageRecognizer` and `NLTagger` (`.lexicalClass`, `.nameType`, `.lemma`), a tagger per call since it is not `Sendable`.
4. Run — pass. Full `swift test` and the app build-only check — green.

**Definition of done:** v11's tally and cloud rules hold with N and the threshold of R19.

**Risks specific to this stage:** `NLTagger` output can differ between macOS releases; test sentences use unambiguous nouns and invented names, and the fallback is asserted through the predicate.

### Stage 12 — `WordCache` and the reconciler's word step
**Goal:** `word-counts.json` kept in step with the kept meetings by the reconciler.
**Design references:** §5 Control flow (Word counts), §5 Data model (`word-counts.json`), §5 Architecture (`MeetingReconciler.init(words:)`), §5 Observability (reconcile line), R20
**Touches:** `Sources/MWStats/WordCache.swift` (create: actor with `set(_:for:)`, `remove(_:)`, `clear()`, `entries()`); `Sources/MWStats/MeetingReconciler.swift` (`init` gains `words: WordCache? = nil`; the word step in `run()` and `meetingStopped`; the log line counts real word entries and removals); `Tests/MWStatsTests/WordCacheTests.swift` (create); `Tests/MWStatsTests/MeetingReconcilerTests.swift`

**Steps (TDD):**
1. Write the tests (v11 Stage 24's cases).
   - `WordCacheTests`: `set`, `entries`, `remove`, `clear`; the file is `{"schema":1,"meetings":{…}}` and 0600 after each atomic rewrite; an unreadable file reads as empty with a `stats` warning and nothing throws.
   - `MeetingReconcilerTests`: an entry added for a kept meeting of 60 s or more; none under 60 s or for a test call; an entry older than `modified(id)` recomputed; an entry whose meeting left the store removed; `meetingStopped` adds the stopped meeting's entry; the log line counts word entries and removals and holds no word.

   Expected initial failure: `cannot find 'WordCache' in scope` and `extra argument 'words' in call`.
2. Run `swift test --filter "WordCacheTests|MeetingReconcilerTests"` — confirm. Scaffold and re-confirm red.
3. Implement over `JSONLFile.writeAtomically`.
4. Run — pass. Full `swift test` and the app build-only check — green.

**Definition of done:** R20's add and remove rules hold in the core. Nothing in the app writes the file until Stage 13.

**Risks specific to this stage:** Tagging at stop adds to Stop's work; the budget (under 200 ms an hour) is checked in Stage 24's acceptance.

### Stage 13 — Word counts in the app, the delete hook, Reset, and Phase A documents
**Goal:** The app keeps `word-counts.json`, removes an entry when its meeting is deleted, clears it on Reset, says so in Settings; v11's documents and `CLAUDE.md` are amended.
**Category:** hybrid — TDD for the delete hook; integration-verified remainder: the file on disk (step 6), plus the Phase A document edits.
**Design references:** §5 Control flow (Launch, Word counts), §5 Architecture (`MeetingsListModel.Dependencies.deleted`, `MeetingReconciler.init(words:)`), §5 Interfaces › Settings (Statistics section), §9 (v11 amendments), R20, R40
**Touches:** `App/Meetings/MeetingsListModel.swift` (`Dependencies.deleted: @MainActor (UUID) async -> Void`, no default, called after a successful whole-meeting delete); `App/AppDelegate.swift` (`WordCache` at `configDirectory/word-counts.json`; the reconciler built with `words:`; `deleted: { await words.remove($0) }` in `makeMeetingsList`; Reset calls `words.clear()` before `reconcile()`); `App/Settings/StatisticsSection.swift` (the third sentence; "They stay" becomes "Both stay"); `AppTests/MeetingsListModelTests.swift`; `AppTests/MainWindowModelTests.swift` (its `MeetingsListModel.Dependencies` construction gains `deleted`); `features/feature-v11-Timeline-and-sidebar-statistics/feature-design-v11-Timeline-and-sidebar-statistics.md` and `feature-plan-v11-Timeline-and-sidebar-statistics.md`; `CLAUDE.md` (module map: `MWGraph` row; `MWAgentAccess` depends on `MWGraph`; `MWStats` gains `WordTally`, `WordCache`, `WordCloud`)

**Steps (hybrid):**
1. Write `MeetingsListModelTests`: `deletingAMeetingReportsItsID`; `deletingOnlyTheAudioReportsNothing`; `aFailedDeleteReportsNothing`.

   Expected initial failure: `value of type 'MeetingsListModel.Dependencies' has no member 'deleted'`.
2. Run the app test command — confirm. Scaffold and re-confirm red.
3. Implement the hook and its three construction sites, the `AppDelegate` wiring and the Settings line, in this one stage so the file is never written without its deletion, Reset and disclosure.
4. Run — pass. Full app tests and `swift test` — green.
5. **Docs.** Apply §9's v11 amendments to both v11 files (R14/R18 notes, "moved to v14" marks, the people rule's third step naming `PersonIndex`, R36 and §9 "Phase C is People and Quality"; plan Stages 23, 24, 26 "moved to v14", Stage 22 on `MWGraph.PersonIndex`, Stages 25 and 27 without Words). Update `CLAUDE.md`'s module map.
6. **Remainder (manual).** Run the built app; stop a meeting of over a minute: its entry appears in `~/.config/mini-whisper/word-counts.json` (`stat -f %Lp` prints `600`). Delete it from Meetings: the entry goes. Reset statistics: the file is cleared and rebuilt.

**Definition of done:** The word-count file, its deletion path, its Reset path and its disclosure ship together (security ordering); Phase A can be cut as a beta.

**Risks specific to this stage:** None.

### Phase B — Tag older meetings

### Stage 14 — `BackfillPrompt` and `BackfillSurvey`
**Goal:** The filing-only request's text and the survey of candidates with its cost estimate.
**Design references:** §5 Interfaces (Tag older meetings request, estimate), §5 Control flow (Tag older meetings step 1), §5 Security (Untrusted text), R22, R23, R25
**Touches:** `Sources/MWMeetingPipeline/FilingPrompt.swift` (`standaloneRule(_:)` sharing `rule(_:)`'s block lines and tag rule, first line "Reply with this block only, as plain lines and not in a code block:", without "Write the block even where …"); `Sources/MWMeetingPipeline/BackfillPrompt.swift` (create); `Sources/MWMeetingPipeline/BackfillSurvey.swift` (create: `BackfillSurvey` with `candidates`, `unsummarised`, `estimateUSD`, built from `[Meeting]`, a `FilingRequest` per candidate and pricing overrides); `Tests/MWMeetingPipelineTests/FilingPromptTests.swift`, `Tests/MWMeetingPipelineTests/BackfillPromptTests.swift`, `Tests/MWMeetingPipelineTests/BackfillSurveyTests.swift` (create the last two)

**Steps (TDD):**
1. Write the tests.
   - `FilingPromptTests`: `standaloneRule` for a list, an empty list and a fixed project; `rule(_:)` unchanged.
   - `BackfillPromptTests`: the system text ("You file one meeting. ", the rule, the data clause naming title, the blocks and summary); the user text (`<title>`, blocks, `<summary>`); a title containing `</title>` is escaped; the summary is cut at 60,000 characters; no project list when `projectByUser`.
   - `BackfillSurveyTests`: candidates by each clause of R22; a hand-set project left out and a hand-cleared one kept; the unsummarised count (kept, ended, non-test, no summary, no project, no tags); the estimate = Σ (ceil(chars ÷ 3) input, 80 output) through `Pricing.meetingCost(engine:seconds: 0, tokens:overrides:)`.

   Expected initial failure: `type 'FilingPrompt' has no member 'standaloneRule'`, `cannot find 'BackfillPrompt' in scope`, `cannot find 'BackfillSurvey' in scope`.
2. Run `swift test --filter "FilingPromptTests|BackfillPromptTests|BackfillSurveyTests"` — confirm. Scaffold and re-confirm red.
3. Implement.
4. Run — pass. Full `swift test` and the app build-only check — green.

**Definition of done:** The request text and the estimate are pinned; untrusted text enters only escaped.

**Risks specific to this stage:** None.

### Stage 15 — `FilingBackfill`
**Goal:** One run over the candidates: one request at a time, filed through v13's rules, billed, cancellable and resumable.
**Design references:** §5 Interfaces (`FilingBackfill`, `BackfillResult`), §5 Control flow (Tag older meetings step 3), §5 Failure cases (backfill rows), §5 Observability (`filing backfill:` lines), R23, R24, R26, R27, R28, R29, R32
**Touches:** `Sources/MWMeetingPipeline/FilingBackfill.swift` (create: actor, `survey()`, `run(progress:)`, `BackfillResult`); `Tests/MWMeetingPipelineTests/FilingBackfillTests.swift` (create)

**Steps (TDD):**
1. Write `FilingBackfillTests` with `FakeSummarizer`, `FakeUsageStore`, a `MeetingStore` in a `TempDirectory`, a `ConfigStore`, and a `held` closure:
   - tags stored and `asked` set; a listed project stored, an unlisted one dropped, a suggestion stored on the meeting;
   - a hand-cleared project left clear and no project list in the request; removed tags not re-added;
   - a refusal and a block-less reply skipped and left candidates (the block-less one gets its cost alone);
   - a thrown error stops the run with its description and later meetings untouched;
   - a meeting held before the request skipped with no request; one held when the reply arrives skipped, billed, and its reply dropped;
   - usage billed with `.summary`; `filingCostUSD` added on the meeting;
   - cancellation between meetings stops before the next request, earlier tags kept;
   - the vocabulary read before each request includes tags written earlier in the run;
   - a second run continues with the remaining candidates;
   - an `amend` failure skips and counts that meeting;
   - progress reports `done, total`; the log lines carry counts only (no title or tag).

   Expected initial failure: `cannot find 'FilingBackfill' in scope`.
2. Run `swift test --filter FilingBackfillTests` — confirm. Scaffold and re-confirm red.
3. Implement the eight per-candidate steps of §5 Control flow.
4. Run — pass. Full `swift test` and the app build-only check — green.

**Definition of done:** R23–R29's run behaviour is asserted with fakes; nothing in the app starts a run yet.

**Risks specific to this stage:** None.

### Stage 16 — Tag older meetings in Settings › Meetings
**Goal:** The Projects card row, the confirmation dialog, progress, cancel and result lines, wired to a real run.
**Category:** hybrid — TDD for `BackfillModel`, `heldMeetingIDs` and the cost chip; integration-verified remainder for the row and one live run.
**Design references:** §5 Interfaces › Settings (Projects card, Confirmation), §5 Control flow (Launch; Tag older meetings 1–5), §5 Architecture (`BackfillModel`, `MeetingCoordinator.heldMeetingIDs`, `MeetingWindowModel` cost sum), `DESIGN.md` (`SettingRow`, `StatusLine`, `DSDialog`, small pill), R25, R26, R27, R28, R29, R40
**Touches:** `App/Settings/BackfillModel.swift` (create); `App/Settings/SettingsModel.swift` (`backfill` model; `Dependencies.backfill` with a default); `App/Settings/ProjectsCard.swift` (the row above the footnote); `App/Main/MainView.swift` (a `dialog` branch for `settings.backfill.confirming`); `App/Main/MainWindowModel.swift` (`entered(.settings)` also calls `settings.backfill.refresh()`); `App/Meeting/MeetingCoordinator.swift` (`heldMeetingIDs`); `App/Meeting/MeetingWindowModel.swift` (the stopped cost sum includes `filingCostUSD`); `App/AppDelegate.swift` (builds `FilingBackfill` with the store, config store, `KeyedAnthropicClient`, the `RecordedUsage` wrapper and `held`; `changed` → `meetingChanged`; quitting cancels a run); `AppTests/BackfillModelTests.swift` (create); `AppTests/MeetingCoordinatorTests.swift`; `AppTests/MeetingWindowModelTests.swift`; `CLAUDE.md` (`MWMeetingPipeline` row gains `BackfillPrompt`, `BackfillSurvey`, `FilingBackfill`)

**Steps (hybrid):**
1. Write the tests.
   - `BackfillModelTests` with stubbed survey and run closures: the row hidden with no candidates and no result; the description's count; no key disables the pill and shows the key line; the dialog title, both messages, the left-out sentence dropped at M = 0, and "under $0.01"; running shows "Tagging older meetings… D of T" and disables the pill; cancel; stopped, finished (with and without skipped) and cancelled lines; a refresh after the run; the row disappears when none remain.
   - `MeetingCoordinatorTests`: `heldMeetingIDs` holds every meeting a session holds.
   - `MeetingWindowModelTests`: a stopped meeting's cost includes `filingCostUSD`.

   Expected initial failure: `cannot find 'BackfillModel' in scope`, `value of type 'MeetingCoordinator' has no member 'heldMeetingIDs'`, and the cost assertion.
2. Run the app test command — confirm. Scaffold and re-confirm red.
3. Implement the model, the row, the dialog branch and the wiring.
4. Run — pass. Full app tests and `swift test` — green.
5. **Remainder (manual, spends a few cents).** On a library with older summarised meetings: the row's count; the dialog's estimate; run, cancel, run again to resume; open a candidate in its meeting page mid-run and see it skipped; the row goes when none remain; the meetings list shows the new tags.

**Definition of done:** A run cannot start without the dialog that states what is sent and its cost (security ordering); Phase B can be cut as a beta.

**Risks specific to this stage:** The manual check sends real requests; keep the fixture library to a few meetings.

### Phase C — the page

### Stage 17 — DS graph colours and the graph figures
**Goal:** `DS.Colors.graph(_:)`, `graphSoft(_:)` and `link(weight:)`, and `GraphFigure`, the three node figures and the meeting mark.
**Category:** hybrid — TDD for the colour and size rules; integration-verified remainder: `GraphFigure`'s drawing, checked by the app build command.
**Design references:** §5 Design language (DS code, deltas 97 and 98), §5 Interfaces › Graph page (Figures, Links, Meeting mark), `DESIGN.md`, R38
**Touches:** `project.yml` (`product: MWGraph` in `targets.MiniWhisper.dependencies`); `App/Design/DS.swift`; `App/Design/GraphFigure.swift` (create, with `radius(meetings:)` and `linkWidth(weight:)`); `AppTests/DSTests.swift`; `AppTests/GraphFigureTests.swift` (create, sibling `AppTests/DSTests.swift`)

**Steps (hybrid):**
1. Write `DSTests`: `graph(.person)` is `accent`, `.project` `teal`, `.tag` `speaker3`; `graphSoft` is `accentSoft`, `tealSoft`, `hover`; `link(weight:)` mixes `line` towards `textTertiary` by `6 + 11·w` percent, capped at 66. `GraphFigureTests`: `radius(meetings:)` is `clamp(5 + 2.1·√meetings, 7…14)` (1 → 7.1, 9 → 11.3, 100 → 14); `linkWidth(weight:)` is `0.6 + 0.34·w` capped at 2.6.

   Expected initial failure: `type 'DS.Colors' has no member 'graph'`, `cannot find 'GraphFigure' in scope` (and `no such module 'MWGraph'` before the `project.yml` entry).
2. Run the app test command — confirm. Add the product; scaffold and re-confirm red.
3. Implement the colour functions and `GraphFigure` (`person.fill`, `folder.fill`, `lightbulb.fill`, `person.2.fill`; drawn size `2.15 r`).
4. Run — pass. Full app tests and `swift test` — green.

**Definition of done:** No new colour token; every graph colour comes from `DS`.

**Risks specific to this stage:** None.

### Stage 18 — `GraphSource` and `GraphModel`
**Goal:** The page's content built off the main actor, and the model that holds range, kinds, view, N, the focus stack, hover and the play token.
**Design references:** §5 Architecture (`GraphModel`, `GraphSource`, `FacetCache`), §5 Control flow (Graph opens, Building the content 1–8, Clicks, Switches), §5 Failure cases, §5 Performance (Content build), §5 Observability (`graph:` line), R3, R4, R8, R10, R11, R13, R14, R17, R18, R21, R32, R34, R36
**Touches:** `App/Graph/GraphSource.swift` (create: `GraphSource`, `GraphContent`, `FacetCache`); `App/Graph/GraphModel.swift` (create); `AppTests/GraphSourceTests.swift`, `AppTests/GraphModelTests.swift` (create)

**Steps (TDD):**
1. Write the tests.
   - `GraphSourceTests` (stub `MeetingSource`, people and word entries): a cached facet is reused when `modified` matches and re-read when newer; ids gone from the index are dropped; an unreadable meeting is skipped; the range limits graph and cloud but not movers; the names left out of the cloud are every speaker name, remembered person and `meeting_user_name` with its aliases, folded; the pointer count is the facets awaiting filing; an unreadable index gives the empty state; the `graph:` log line carries counts only.
   - `GraphModelTests` (stub content): `reload(replay: true)` clears the stack and scroll anchor and bumps `playID`; `reload(replay: false)` keeps them; a reconcile that changed rows builds again without bumping `playID`; push, pop and `back()` (Esc) on the focus stack, with the Back label "All" then the previous node's name; entries no longer in the graph are pruned; a mover click on a hidden kind sets kinds to Both and the stack to that node; a failed meeting open logs and rebuilds; a word click calls the search dependency with the word; the pointer's action calls the Settings › Meetings dependency; switches write their key through the config dependency and `apply(config)` confirms them; the states: empty, fewer than two nodes (people and topics wording), no cloud.

   Expected initial failure: `cannot find 'GraphSource' in scope` and `cannot find 'GraphModel' in scope`.
2. Run the app test command — confirm. Scaffold and re-confirm red.
3. Implement, mirroring `TimelineSource` (detached at user-initiated priority) and `TimelineModel.reload(replay:)`. The model maps config strings to `GraphRange` and `NodeKinds`.
4. Run — pass. Full app tests and `swift test` — green.

**Definition of done:** Every rule of the page that is not drawing is asserted; nothing is wired into the window yet.

**Risks specific to this stage:** The first build reads every kept `meeting.json`; the 300 ms budget for 500 meetings is checked in Stage 24.

### Stage 19 — `GraphScene` and `GraphMotion`
**Goal:** A pure scene giving each node's point, scale and opacity at a time, through transitions, the 2D↔3D change and the turn.
**Design references:** §5 Architecture (`GraphScene`, `GraphMotion`), §5 Control flow (A change of view, Motion table, turn rules), R12, R35, R36
**Touches:** `App/Graph/GraphScene.swift`, `App/Graph/GraphMotion.swift` (create); `AppTests/GraphSceneTests.swift` (create)

**Steps (TDD):**
1. Write `GraphSceneTests` with explicit elapsed times:
   - the opening: each figure fades in and glides from 30% of its distance over 0.52 s, 18 ms apart by rank; links fade over the last 55% of 0.9 s;
   - a re-centre, kinds or range change over 0.5 s ease-out quartic: staying nodes glide, new ones fade in (from the centre in focus), leaving ones fade out;
   - 2D ↔ 3D over 0.7 s with depth, turn and tilt together;
   - the turn: 2π over 50 s of un-paused time, paused while hovered, stopping at 2π; started on a 3D opening that is not a return, a switch to 3D and a drag's end;
   - Reduce Motion: every duration 0 and no turn;
   - `isAnimating` false at rest, so the timeline view pauses.

   Expected initial failure: `cannot find 'GraphScene' in scope`.
2. Run the app test command — confirm. Scaffold and re-confirm red.
3. Implement over `GraphProjection` and `GraphLayout`'s points.
4. Run — pass. Full app tests and `swift test` — green.

**Definition of done:** Every row of the motion table is asserted on explicit times; no real sleep.

**Risks specific to this stage:** None.

### Stage 20 — Navigation, the sidebar and the page shell
**Goal:** Graph becomes a destination with its row, ⌘4, menu row, back label and Esc; Settings' section rows go compact; the page shows its title, sub line, range switch and empty state.
**Category:** hybrid — TDD for navigation, menu and window model; integration-verified remainder: the sidebar and the page shell, checked by the app build command and step 5's manual check.
**Design references:** §5 Architecture (sites of `Destination.graph` and `MenuItem.Action.graph`), §5 Interfaces › Graph page (Sub line, States, Sidebar), §5 Interfaces › Settings (Sidebar), §5 Control flow (Launch, Graph opens, Esc), `DESIGN.md` (delta 100; `PageColumn`, `SegmentedPill`, cloud-and-pulse mark), R1, R2, R3, R13, R14, R38
**Touches:** `App/Main/MainNavigationModel.swift` (`.graph`; `backLabel` "Graph"); `App/Main/MainWindowModel.swift` (`graph: GraphModel` in `init`; `entered(.graph)` → `graph.reload(replay: !navigation.isReturning)`); `App/Main/MainView.swift` (`.graph` → `GraphPage`); `App/Main/SidebarView.swift` (the `NavRow` after Timeline with `.keyboardShortcut("4")`; section rows `DS.Size.controlSmall` high in a stack with spacing 0, with a comment recording the arithmetic); `App/Main/MainWindowController.swift` (`onCancel` also calls `model.graph.back()` while Graph shows); `App/MenuModel.swift` (`.graph`, "Graph…" after "Timeline…"); `App/StatusItemController.swift` (`onGraph`); `App/AppDelegate.swift` (`GraphSource`, `GraphModel`, `onGraph: main?.show(.graph)`); `App/Graph/GraphPage.swift` (create: title, sub line with the range `SegmentedPill`, empty state, panel slots); `AppTests/MainNavigationModelTests.swift`, `AppTests/MenuModelTests.swift`, `AppTests/MainWindowModelTests.swift`

**Steps (hybrid):**
1. Write the tests.
   - `MainNavigationModelTests`: `.graph` joins every destination argument list; the back label from a meeting opened on Graph is "Graph"; clearing a search started on Graph returns to it.
   - `MenuModelTests`: "Graph…" with `.graph` sits after "Timeline…" in each row list.
   - `MainWindowModelTests`: entering Graph reloads with replay; `back()` from a meeting reloads without replay.

   Expected initial failure: `type 'MainNavigationModel.Destination' has no member 'graph'` and `type 'MenuItem.Action' has no member 'graph'`.
2. Run the app test command — confirm. Scaffold and re-confirm red.
3. Implement the enum cases at every exhaustive site, the wiring, the sidebar and the page shell.
4. Run — pass. Full app tests and `swift test` — green.
5. **Remainder (manual).** Graph opens from the row, ⌘4 and the menu; at 900 × 600 every Settings section fits, with and without a recording meeting (R2); the empty state on an empty library; the range switch persists across relaunch.

**Definition of done:** Graph is reachable from all three entries, and a return plays nothing.

**Risks specific to this stage:** Two points to spare in the Settings sidebar while recording; the remainder checks it at the minimum size.

### Stage 21 — The People and topics panel in 2D
**Goal:** The whole view and focus in 2D: canvas, links, hover, the focus list, the legend and captions, the pointer, and the accessibility children.
**Category:** platform-only/UI wiring — the rules are host-tested in Stages 4–7, 18 and 19; what remains is drawing, hit-testing and layout.
**Design references:** §5 Interfaces › Graph page (People and topics heading row, Figures, Links, Hover, Whole view 2D, Focus view, Focus list, Legend and captions, Pointer, Accessibility; departures from the mockup), §5 Control flow (Layout, Clicks), `DESIGN.md` (Network graph, deltas 95, 97–99), mockup `mockups/mockup-v14-overview.html`, R8, R10, R11, R14, R35, R36, R37, R38
**Touches:** `App/Graph/GraphPanel.swift`, `App/Graph/GraphCanvas.swift` (create); `App/Graph/GraphPage.swift` (the panel slot)

**Steps (platform-only/UI wiring):**
1. Build `GraphCanvas`: a `Canvas` inside `TimelineView(.animation(paused:))` paused unless `GraphScene` animates; links end 3 pt short of each figure; taps within `max(20, 1.15 r + 6)` pt, a 4 pt movement is a drag; hover dims to 28% and 18%; one accessibility element with a button child per drawn node.
2. Build `GraphPanel`: the Back pill, the People / Topics / Both `SegmentedPill` (the 2D / 3D switch joins in Stage 23; until then the panel draws 2D whatever `graph_view` holds), the measured labels handed to `GraphLayout.settle2D`, the focus orbit (104 pt, 132 pt stacked), the 236 pt focus list (stacked under 620 pt), the hover line, legend, captions and the Info `StatusLine` pointer with "Open Settings › Meetings".
3. Verify with `xcodegen generate && xcodebuild … build` and the full app and core suites — green.
4. **Manual:** compare against the overview mockup in light and dark at 1080 × 720 and 900 × 600; walk three nodes deep and back with the pill and Esc; open a meeting from the list and return to the same focus and scroll; each thin state; Reduce Motion on; VoiceOver reads the nodes and activates one; keyboard reaches every control.

**Definition of done:** The 2D page matches the accepted mockup save for the recorded departures.

**Risks specific to this stage:** Label measurement on the main actor feeds the layout; it runs per cut or size, not per frame (budget 10 ms).

### Stage 22 — Rising and fading, and Words
**Goal:** The two lower panels, with the cloud as a reusable component.
**Category:** platform-only/UI wiring — the rules are host-tested in Stages 6, 11 and 18.
**Design references:** §5 Interfaces › Graph page (Rising and fading, Words, States), §5 Design language (Word cloud, delta 96), `DESIGN.md` (Word cloud, `type.cloud.small`, `StepperPill`, `FlowLayout`), R17, R18, R19, R21, R37, R38
**Touches:** `App/Graph/MoversPanel.swift`, `App/Graph/WordsPanel.swift`, `App/Design/WordCloudView.swift` (create); `App/Graph/GraphPage.swift` (the two slots)

**Steps (platform-only/UI wiring):**
1. Build `MoversPanel`: two columns of up to three button rows (arrow, figure, name, "31% was 12%"), the caption; not drawn when empty; a row opens the node's focus and scrolls the graph panel into view.
2. Build `WordCloudView` (a `FlowLayout` of plain `Text` at the four sizes by rank band, heading words in `color.accent`, each a button, read in weight order) and `WordsPanel` (the `StepperPill` "40 words" from 20 to 100 in tens, the caption, the hint line with the stepper hidden).
3. Verify with `xcodegen generate && xcodebuild … build` and the full app and core suites — green.
4. **Manual:** a fixture library with movers; the cloud at 20 and 100 words; a word opens Search and clearing it returns to Graph; VoiceOver reads the rows and words.

**Definition of done:** The page holds all three panels.

**Risks specific to this stage:** None.

### Stage 23 — The 3D view
**Goal:** The 2D / 3D switch, depth drawing, dragging and the one slow turn.
**Category:** platform-only/UI wiring — projection and motion are host-tested in Stages 7 and 19.
**Design references:** §5 Interfaces › Graph page (Whole view 3D, Focus view in 3D), §5 Control flow (Motion, turn and camera), `DESIGN.md` (deltas 97, 99), R12, R35, R38
**Touches:** `App/Graph/GraphPanel.swift` (the 2D / 3D `SegmentedPill`; the sphere in focus, no orbit); `App/Graph/GraphCanvas.swift` (draw order by depth, the soft-tone copy set back 2.2 pt and 1.6 pt, drag to turn and tilt, the turn's start, pause on hover and stop)

**Steps (platform-only/UI wiring):**
1. Add the switch and the 3D drawing over `GraphScene`'s frames.
2. Wire the drag and the turn's triggers; Reduce Motion stops the turn and keeps dragging.
3. Verify with `xcodegen generate && xcodebuild … build` and the full app and core suites — green.
4. **Manual:** open in 3D: one turn then rest; drag and release: one more turn; hover pauses it; switching back to 2D glides over 0.7 s; the choice survives relaunch; Reduce Motion turned on in 3D stops the turn.

**Definition of done:** 3D shows the same nodes and links as 2D and rests after one turn.

**Risks specific to this stage:** Labels overlap as the graph turns (design §7, accepted); depth fade and draw order keep near labels readable.

### Stage 24 — Phase C documents and acceptance
**Goal:** The README and `CLAUDE.md` describe the page; the design's acceptance passes on a build.
**Category:** non-TDD (integration-verified) — documentation and the design's acceptance run; nothing host-assertable remains.
**Design references:** §5 Testing strategy (Acceptance), §5 Performance, §9 (Communication), R36, R40
**Touches:** `README.md` (the Graph page; the Privacy section: the word counts file, Tag older meetings as the one step that sends anything, the agent's `graph` and `get_graph`); `CLAUDE.md` (`App/Graph/` in the layout)

**Steps (integration-verified):**
1. Update `README.md` and `CLAUDE.md`. The CHANGELOG `[Unreleased]` entries for each phase are written by `/feature-implement`'s main agent.
2. Run `swift test` and the app test command — green.
3. **Acceptance (manual, §5 Testing strategy):** against the three accepted mockups in light and dark at 1080 × 720 and 900 × 600, Reduce Motion on and off: whole view, focus and walking in 2D and 3D; a return from a meeting; each thin state; Rising and fading on a fixture library; the cloud at 20 and 100; the Settings sidebar while recording; one Tag older meetings run with a cancel and a resume; `mini-whisper meetings graph --range 90d` and `get_graph` from an MCP client. Read `log stream --predicate 'subsystem == "com.ips.mini-whisper"'` for the `graph:` line's build time (budget 300 ms first build at 500 meetings, 30 ms after) and for no name, title or word in any line.

**Definition of done:** Phase C can be cut as a beta; `/feature-implement` settles the `pending v14` entries of `DESIGN.md`.

**Risks specific to this stage:** None.

### Stage 25 — Dead-code cleanup
**Goal:** Remove orphans the closing dead-code sweep found against the pre-v14 baseline.
**Category:** behaviour-preserving deletion — added by `/feature-implement`'s Step 7.
**Touches:** `AppTests/GraphSourceTests.swift` (the `Fixture.library` stored property, assigned and never read).
**Definition of done:** The periphery sweep's new findings are either removed or explained: `GraphQuery`'s Encodable fields and `GraphCanvas.Showing.playID` are read through synthesised conformances; `GraphRect`, `LayoutNode.box(at:)` and `WordCloud.Term.weight` are reached from the core test targets, which the app-scheme scan does not index. App tests green.

## Cross-cutting concerns

- **Security**
  - *Trust boundary.* Only Stage 16 opens a network path, and the dialog that states what is sent and its estimate lands in the same stage, so no build can start a run without it. Stage 15's actor exists earlier but nothing in the app calls it.
  - *Untrusted text.* Titles and summaries enter the request only through `MeetingTextEscaping` inside tagged blocks the data rule names (Stage 14); the reply is read only by `FilingReply.peel` and stored only through `resolved` and `MeetingFiling.adopt` (Stage 15).
  - *Agents stay read-only.* Stage 2 adds a read (`meeting(_:)`) and a read that never moves or writes `voices.json` (`readPeople`); Stage 9 hands the agent people and a reader, no config and no write.
  - *Names and words at rest.* `word-counts.json` (0600) is first written by the app in Stage 13, together with its deletion path, its Reset path and its Settings disclosure. No stage writes a name, word, project or tag into `stats/`.
  - *Logs.* Counts and durations only. Asserted with `CapturingLogSink` in Stage 9 (`cli: graph` without the focus text), Stage 12 (reconcile line), Stage 15 (backfill lines) and Stage 18 (`graph:` line); read once more in Stage 24's acceptance.
  - *Secrets.* The Anthropic key is read from the Keychain at call time by `KeyedAnthropicClient` (Stage 16); nothing new is stored.
- **Performance**
  - Content builds detached at user-initiated priority, facets cached by file date (Stage 18); the graph is one pass (Stage 4); layout runs per cut or size, at most 24 nodes (Stages 7, 21); the timeline view is paused at rest and the turn stops at 2π (Stages 19, 21, 23). Budgets are read in Stage 24.
- **Observability**
  - `Log.stats` `graph: M meetings, P people, T topics, L links, K ms` (Stage 18); the reconcile line's real word counts (Stage 12); `Log.meeting` `filing backfill:` lines (Stage 15); `cli: graph` and `mcp: tools/call get_graph` (Stage 9).
- **Compatibility / migration**
  - `filing.asked` and `billing.filingCostUSD` are optional and written only when set (Stage 3); `Meeting.schema` stays 1 and `MeetingFigures.version` is unchanged, since an amended meeting's file date makes the reconcile recompute its row.
  - The four config keys fall back to defaults and an older build keeps them in `Config.extra` (Stage 10).
  - `MeetingReading.meeting(_:)` has a default implementation, so every existing conformer compiles unchanged (Stage 2); the CLI and MCP server take `people` with a default (Stage 9).
  - The system stays working between merges: core rules land before their consumers, and the page is reachable only from Stage 20, after its model, source and scene are tested.
  - *What the user sees between stages.* Through Stage 12 nothing changes on screen; Stage 9 adds the agent command. Stage 13 adds the Statistics line and starts filling `word-counts.json`. Stage 16 adds the Settings row. Stage 20 shows a Graph page with its title, sub line, range switch and empty state; Stage 21 adds the 2D graph and focus; Stage 22 the two lower panels; Stage 23 the 3D view. The requirements spread over Stages 20–23 (R12, R14, R35, R37, R38) are not bundled: each stage is reviewable alone, and no beta is cut mid-phase — Phase A after Stage 13, Phase B after Stage 16, Phase C after Stage 24.

## Verification

Once Stage 24 lands, on a beta build:

1. `cd Packages/MiniWhisperCore && swift test` — 21 `✔ Test run` lines, 0 `✘`; the app test command — `** TEST SUCCEEDED **`.
2. **Navigation (R1–R3).** Graph opens from the sidebar row, ⌘4 and "Graph…"; a meeting opened from the focus list returns to the same focus and scroll with no motion; every Settings section fits at 900 × 600 while a meeting records.
3. **Graph (R4–R14).** On a fixture library: the whole view shows 12 + 12 in Both and 24 otherwise; a node's count matches its meetings; focus lists its meetings newest first; walking and Esc step back; 2D and 3D show the same nodes; the range changes graph and cloud only; each thin state and the pointer appear as specified.
4. **Rising and fading (R15–R17).** A library with five or more meetings in each 30-day window lists qualifying movers; a mover row opens its focus, switching kinds to Both when needed.
5. **Words (R18–R21).** The cloud at 20 and 100; heading words in the accent; no person's name; a word opens Search and clearing returns to Graph; deleting a meeting removes its entry from `word-counts.json`; Reset clears and rebuilds it.
6. **Tag older meetings (R22–R29).** The row's count, the dialog's estimate, a run with a cancel and a resume, a held meeting skipped, the cost on each meeting's chip and under Summaries.
7. **Agent (R30–R31).** `mini-whisper meetings graph --range 90d --focus <name>` and `get_graph` from an MCP client return the documented JSON; both focus errors exit 2 / `isError`.
8. **Non-functional (R32–R40).** No network traffic while browsing Graph (Little Snitch or `nettop` on the app); logs carry counts only; Reduce Motion shows everything in place; VoiceOver reads the nodes; `config.json` holds the four keys; meetings and config from 0.9.0b11 load unchanged; README, CLAUDE.md, CHANGELOG and v11's documents describe the feature.

## Risks and open issues

| Risk | Mitigation |
|---|---|
| A force layout fails the no-overlap property on dense label sets (Stage 7) | The test runs on the densest case; the implementation ends with an overlap-resolution pass; the mockup's script is the reference for the force constants |
| `NLTagger` output differs across macOS releases (Stage 11) | Unambiguous test sentences; the fallback is asserted through the injected predicate |
| Every summary after Stage 3 writes `filing.asked`; a regression could stop new meetings from being filed | Stage 3's controller test asserts a summary still files and marks `asked`; the full `MeetingControllerFiling*` suites run in that stage |
| Parallel core stages in Batches 3–6 add files to the same test targets (`MWGraphTests`, `MWStatsTests`, `MWMeetingPipelineTests`) | Test helpers stay `private` inside their `@Suite`; shared builders live only in `GraphFixtures` and `GraphLibrary`, which later stages never edit |
| The Settings sidebar has 2 pt to spare while recording (Stage 20) | The manual check at the minimum size; `SidebarView`'s comment records the arithmetic |
| Stage 16's manual run spends real money | A fixture library of a few meetings; the estimate is read before confirming |
| Label measurement and layout on the main actor stutter on a slow Mac (Stage 21) | Layout runs per cut or size, at most 24 nodes; the budget is read in Stage 24 |
| UI stages (21–23) are verified by hand only | Their rules are host-tested in Stages 4–7, 18 and 19; each UI stage names its manual check |

## Planning decisions taken

1. **`MeetingReading.meeting(_:)` gets a default implementation** (`try load(id).meeting`) in a protocol extension; `MeetingStore` and `AgentMeetings` provide their own. It bounds the blast radius to zero conformer edits (seven conformers, one the design did not list), leaving the interface as designed.
2. **`MeetingsCLI` and `MCPServer` take `people: [Person] = []`**, so their seven construction sites compile unchanged; only `AgentCommand` passes real people.
3. **The four config keys are validated `String`s and an `Int` in `MWConfig`**, mapped to `GraphRange` and `NodeKinds` in the app: `MWConfig` cannot import `MWGraph` (`MWGraph` → `MWMeetings` → `MWConfig` would cycle).
4. **`asked`, `awaitsFiling`, `filingCostUSD` and `amend` land in Phase A (Stage 3)**, not Phase B as §9 lists, because `MeetingFacet` carries `awaitsFiling`. A simulation of the marker against today's suite broke no test.
5. **`SpeakerRef` is declared in Stage 1** in `MeetingFacet.swift`, since `PersonIndex.key(for:)` takes it; `MeetingFacet` itself joins that file in Stage 4.
6. **R4's counting filter is one helper, `MeetingFacet.counted(_:in:now:calendar:)`**, used by `GraphSource` and `GraphQuery`, so the app and the agent cannot drift.
7. **`GraphQuery` filters on each `meeting.json`'s facet**, not on index fields: the file is authoritative, and test readers' index rows carry no end time.
8. **Shared test builders live in `MWTestSupport`**: `GraphFixtures.swift` (Stage 4) and `GraphLibrary.swift` (Stage 8); `MWTestSupport` gains `MWGraph` in Stage 1. Later stages reuse them without editing.
9. **`MeetingWindowModel`'s cost sum lands with the Settings row (Stage 16)**, the first stage after which anything writes `filingCostUSD`, keeping Stage 3 core-only.
10. **`GraphSourceTests` is added** (sibling `TimelineSourceTests`) for the facet cache, skipped meetings and the names left out; the design lists no app test for `GraphSource`.
11. **`GraphScene` is a pure function of elapsed time** (`frame(at:)`); its tests pass explicit times instead of a clock, and the model accumulates un-paused time for the turn.
12. **Navigation lands after the model, source and scene (Stage 20) with a page shell**, so each later UI stage is visible in the running app and nothing unreachable is built blind.
13. **`BackfillModel` is held by `SettingsModel`** as `backfill`, injected through `SettingsModel.Dependencies` with a default, mirroring `projects`; `MainView.dialog` draws its confirmation.
14. **Documents are split by phase:** v11's amendments and `CLAUDE.md`'s module map in Stage 13, the `MWMeetingPipeline` row in Stage 16, README and `App/Graph/` in Stage 24; CHANGELOG entries are written by `/feature-implement`'s main agent per phase, as in v11.
15. **Schedule cut:** core-only stages run in parallel in separate worktrees; at most one stage per batch runs the app test command, since `xcodebuild … test` launches the one app test host.
16. **Design fact corrections made in place:** `MeetingsListModel.Dependencies` has three construction sites (with `MainWindowModelTests`), not two; `OneMeeting` in `AppTests/MeetingExporterTests.swift` also conforms to `MeetingReading`; `MainWindowModel.apply(_:)` is at `MainWindowModel.swift:133`.

## Deviations from the design

None — plan matches design v14 exactly.

## Execution schedule

| Batch | Stages | Mode | Why this mode |
| --- | --- | --- | --- |
| 1 | Stage 1 | serial | Establishes `MWGraph`, `MWGraphTests` and the `MWTestSupport` edge in `Package.swift` (convention-establishing). |
| 2 | Stage 2 | serial | Widens a shared protocol, `MeetingReading`, and `MeetingSource` with it (category exclusion). |
| 3 | Stage 3, Stage 10, Stage 11 | parallel | **Disjoint files:** `MWMeetings` filing, model and store, `MeetingFigures`, `StatsSeed`, `MeetingController` and their tests; `Config.swift` and `ConfigCodingTests`; new `WordTally`/`WordCloud` files and tests. **No symbol or string-keyed dependency:** none uses another's new names; config keys are new strings only Stage 10 reads. **No shared registration point:** no `Package.swift`, `project.yml` or exhaustive-switch edit. **Same base state:** each needs Batches 1–2 only. **Categories:** Stage 3's new `init` arguments are defaulted, so no forced edit. **Security:** nothing is wired into the app. **No shared test resource:** core only, separate `TempDirectory`s, no app test host. |
| 4 | Stage 4, Stage 12, Stage 14 | parallel | **Disjoint files:** `MeetingFacet`/`MeetingGraph` and `MWTestSupport/GraphFixtures.swift`; `WordCache` and `MeetingReconciler.swift`; `FilingPrompt.swift`, `BackfillPrompt`, `BackfillSurvey`. **No dependency:** each consumes only Batch 3 or earlier (`awaitsFiling`, `WordTally`). **No shared registration.** **Same base state:** Batch 3. **Categories:** none excluded. **Security:** nothing wired. **No shared test resource:** core only. |
| 5 | Stage 5, Stage 6, Stage 7, Stage 13, Stage 15 | parallel | **Disjoint files:** `GraphCut`/`GraphFocus`; `Movers`; `GraphLayout`/`GraphProjection`; the app's word-count wiring, Settings line, two app test files, v11's documents and `CLAUDE.md`; `FilingBackfill`. **No dependency:** distinct new names at module scope; `GraphFixtures` read, not edited; Stage 13 uses `WordCache` from Batch 4. **No shared registration:** none edits `Package.swift` or `project.yml`. **Same base state:** Batch 4. **Categories:** none excluded. **Security:** Stage 13 lands the file with its deletion, Reset and disclosure; Stage 15 is not wired. **No shared test resource:** only Stage 13 runs the app test host. |
| 6 | Stage 8, Stage 16 | parallel | **Disjoint files:** `GraphQuery` and `MWTestSupport/GraphLibrary.swift`; the Settings row, `BackfillModel`, `MainView`, `MainWindowModel`, `MeetingCoordinator`, `MeetingWindowModel`, `AppDelegate`, `CLAUDE.md` and app tests. **No dependency:** Stage 8 needs Movers (Batch 5), Stage 16 needs `FilingBackfill` (Batch 5). **No shared registration.** **Same base state:** Batch 5. **Categories:** none excluded. **Security:** the dialog lands with the run it guards. **No shared test resource:** only Stage 16 runs the app test host. |
| 7 | Stage 9 | serial | Changes shared signatures (`MeetingsCLI.init`, `MCPServer.init`) and adds a `Package.swift` edge (category exclusion); consumes `GraphQuery` (Stage 8). |
| 8 | Stage 17 | serial | Adds `MWGraph` to `project.yml` and runs the app test host. |
| 9 | Stage 18 | serial | App test host; consumes Stages 4–7, 10–12 and 17. |
| 10 | Stage 19 | serial | App test host; one app-test stage per batch. |
| 11 | Stage 20 | serial | Consumes `GraphModel` (Stage 18); edits exhaustive switch sites. |
| 12 | Stage 21 | serial | Consumes the page shell (Stage 20) and the scene (Stage 19). |
| 13 | Stage 22 | serial | Edits `GraphPage.swift` after Stage 21. |
| 14 | Stage 23 | serial | Edits `GraphPanel.swift` and `GraphCanvas.swift` after Stage 21. |
| 15 | Stage 24 | serial | Documents and acceptance of the finished page. |
| 16 | Stage 25 | serial | Dead-code cleanup added by the closing sweep. |

**Critical path:** Stage 1 → Stage 2 → Stage 3 → Stage 4 → Stage 6 → Stage 8 → Stage 9 → Stage 17 → Stage 18 → Stage 19 → Stage 20 → Stage 21 → Stage 22 → Stage 23 → Stage 24 (15 of 24 stages).

## Deviations from plan

- **Stage 3.** `MeetingStore.retitle` is re-expressed through `amend` (`amend(id) { $0.rename(title) }`), removing a duplicate read-modify-write; it now reads `meeting.json` alone. No behaviour change; the `retitle` tests are unchanged and green.
- **Stage 11.**
  - `WordTally.NounSupport` takes a BCP 47 code (`String`), not an `NLLanguage`, so `NaturalLanguage` stays out of the public API and consumers need not import it.
  - `WordEntry` codes `computed` itself, as ISO 8601 with fractional seconds, so v11's string shape holds whatever the encoder's date strategy.
  - `WordTally.entry(for: LoadedMeeting, computed:)` is added for the reconciler, with a test of the entry's JSON shape.
  - The case-and-diacritic fold of excluded names is repeated inline in `WordCloud`: `NameFold` lives in `MWNaming`, which `MWStats` does not depend on. v11's `PeopleStats` will add `MWGraph` to `MWStats` (design §9); the inline fold can go to `NameFold.key` then.
- **Stage 4.**
  - A project node shows the project's spelling from its newest meeting, as a name node does; the design gives only the lower-cased id.
  - `NodeKinds.shows(_:)`, `MeetingFacet.minimumSeconds`, and public memberwise inits on `MeetingFacet`, `GraphNode` and `GraphLink` are added so app tests, which cannot import `MWTestSupport`, can build values.
  - `GraphFixtures` also carries `now`, `calendar`, `day(_:hour:)`, and `asked:` on `.stored`.
- **Stage 12.**
  - `reconcile()` returns true when a word entry was written or removed, not only when a row was computed, so a Graph page opened during the first word fill rebuilds with words (design §5 *Graph opens*). Timeline may redraw once more than before.
  - Entries are removed only when their meeting is no longer kept (v11's rule); an entry is never created for a meeting under 60 s.
  - `WordCache.clear()` writes an empty schema-1 document rather than deleting the file.
  - The `MeetingRow.Costs.summary` doc comment in `StatsRows.swift` now names the filing cost (handed forward from Stage 3).
- **Stage 14.** `BackfillSurvey.candidates` holds meeting ids, since the run re-reads each meeting; `BackfillSurvey` has a public memberwise init for app-test stubs. `FilingPrompt.block(_:_:)` is internal instead of private, and the lines `rule` and `standaloneRule` share live in one private helper.
- **Stage 5.** Focus neighbours are selected as the `limit` strongest (ties by node rank) and displayed people, projects, tags, strongest first within each kind. The link cap rounds down as the plan says (`5 × nodes / 4`); the mockup's `Math.round` differs at 6 nodes.
- **Stage 6.** `Movers` builds one `MeetingGraph` (kinds Both) over both windows' facets and counts each node per window by intersecting `meetings(of:)` with the window's ids, rather than one graph per window; it gives the newest name and the rank tie-break in one pass. A move of 10 points is tested in integers, so exactly 10 is in. Added `MoverList.isEmpty` and the `Movers` limit constants.
- **Stage 7.**
  - Added `GraphRect` and `LayoutNode.box(at:)`, one definition of a label box for the tests and the drawing; `ProjectedPoint` as `project(_:)`'s result; `GraphCamera.depth` (0 flat … 1 full), so the 2D ↔ 3D change moves depth, turn and tilt together.
  - `LayoutNode` carries the figure radius. `settle2D` ends in a three-step overlap resolution (nudge passes, re-placement heaviest first, then evenly spaced rows when the canvas is too small).
  - `sphere` is a plain Fibonacci sphere; the mockup's focus-sphere stretch is left to the app.
- **Stage 13.**
  - A failed whole-meeting delete or rename now keeps its error message after the list reloads; `reload()` used to clear it at once (found by `aFailedDeleteReportsNothing`, fixed in `confirmDeletion` and `rename`, with `aFailedRenameKeepsItsErrorAfterTheReload` added).
  - The test-only `RefusingWrites` wrapper lives in `MeetingsListModelTests`, since `StubMeetingLibrary.swift` was outside the stage.
  - v11 plan: Stage 22's `PeopleStats.compute` keeps `people: [Person]` and keys speakers through `PersonIndex(people:)`; Stages 25 and 27 are retitled without Words, and "eleven panels" becomes "ten".
- **Stage 15.**
  - The rule that a hand-set or hand-cleared project sends no project list now lives once: `BackfillPrompt.request` holds it, and an internal `FilingRequest.current(for:projects:index:)` in `FilingBackfill.swift` reads the vocabulary; `MeetingController.filingRequest` calls it, and `vocabularyLimit` (150) moved there (handed forward from Stage 14).
  - `tagged` counts a meeting whose adopted filing holds a project or a tag. A block that stores nothing, or only a new-project suggestion, sets `asked` and counts as skipped. A meeting that stopped awaiting filing mid-run, or whose `meeting.json` cannot be read, counts as skipped.
  - A refusal skips before billing (the design's step order). A run cancelled while a request is in flight reports cancelled, not stopped, and drops the reply unbilled.
- **Stage 8.**
  - `MeetingCoding.encoder()` sorts keys, so the agent's JSON keys are alphabetical rather than in the design example's order; keys and nesting are as designed. Meeting ids encode uppercase, as `meetings list --json` does; person node ids stay lowercase.
  - Shares are rounded to two decimals, as in the design's example.
  - The agent's focus is not cut to 12 neighbours: `nodes` is the centre and every neighbour in rank order (R31); the 12-neighbour cut is the page's. The 2,000-link cap applies in both forms, and in focus form `nodes` keeps only neighbours whose links were kept.
  - An unreadable index is a `GraphQueryError.unreadable` with `MeetingIDError.unreadable`'s wording.
- **Stage 16.**
  - `ProjectsCard` reads `BackfillModel` from the SwiftUI environment (`MainView` injects it on `SettingsPage`), since `MeetingsSection.swift`, which builds the card, was outside the stage.
  - `SettingsModel` keeps `BackfillModel.hasKey` in step from `refreshKeys()` and `saveKey`, reusing Settings › Keys' own check, instead of a key-presence closure.
  - One `KeyedAnthropicClient` is now built in `startNormal` and shared by the meeting pipeline and the backfill. A new `applicationWillTerminate` cancels a running backfill.
  - Counts of one read in the singular ("1 summarised meeting has…", "Tag 1 older meeting?"); a trailing period is dropped from a stop reason; the cancelled line uses the Info style.
- **Stage 9.**
  - `MeetingsCLI.init` and `MCPServer.init` also take `now: @escaping @Sendable () -> Date = { Date() }`, so the tests pin the ranges; both read the calendar as `Calendar.current` in their `timeZone`.
  - The list's option parser became one `options(_:_:)` shared by `list` and `graph`; an option's value may not be another of its options or `--json`.
  - An unknown MCP range reads "range must be all, 12m or 90d"; an unreadable index exits 2 with `GraphQueryError.unreadable`'s line.
- **Stage 17.** `GraphFigure` also gives `symbol(_:)`, `meetingSymbol`, `size(radius:)` (2.15 r), `draw(_:radius:at:depth:in:)` for a `Canvas` (the soft tone set back by `depth`, 0 flat … 1 full) and `drawMeetingMark(size:at:in:)`; `GraphFigureView` and `MeetingMark` draw the same marks as views for the legend, the mover rows and the focus list. Each symbol is fitted into its square with its aspect kept. `DS.Colors.link(weight:)` keeps its seven tones (weights 0…6; 66% from 6 on) precomputed.
- **Stage 18.**
  - A build is asked for with a `GraphRequest` (range, kinds, N) and its `GraphContent` carries it; the model shows content only while its request is still the current one, so a slow, stale build never overwrites a newer switch. The content holds the whole `MeetingGraph`, so a push, a pop or a mover of a shown kind re-focuses on the main actor without a build; a range, kinds or N change rebuilds.
  - `GraphSource.build(_:)` is internal and `content(_:)` runs it detached; the log tests call `build` directly, since a detached task drops the test's task-local log sinks. People come through a `people` closure (the app passes `VoiceStore.people()`).
  - `apply(config)` rebuilds shown content built for other switches (a hand-edited `config.json`). `setCloudWords` clamps to `Config.graphCloudWordsRange`. A mover click sets `anchor = .graph` for the page to scroll to. Stack pruning drops every entry no longer in the graph and collapses repeats.
  - The pointer counts every kept meeting awaiting filing, whatever the range, and reads in the singular for one.
- **Stage 19.**
  - The scene keeps the turn's un-paused time itself, as seconds banked at the last pause plus the time since it resumed, so the canvas reports hover and drag as events with their time rather than accumulating time each frame (plan decision 11 otherwise holds: no clock, every call takes the time).
  - The turn pauses while the pointer is over a node, as in the mockup, not anywhere over the canvas, so the turn after a drag's end is seen while the pointer stays on the graph. A drag stops the turn where it is and folds its angle into the camera; a change in 3D holds the turn until it has played, then resumes it.
  - In 3D a change keeps the turn and tilt the graph has; a switch to 2D unwinds the turn the shorter way. A drag in 2D does nothing.
  - API beyond the plan's names: `GraphScene.Target`, `Placement`, `Motion` (`none` for a return or a new size, `opening`, `change`), `Frame` (nodes in draw order, links, camera, orbit, depth), `camera(three:width:)`, `hover`, `drag`, `dragEnded`, `setReduceMotion`. A figure's opening opacity follows its eased glide; leaving figures and links fade over the change's duration and curve.
- **Stage 20.**
  - Esc goes through a new `MainWindowModel.cancelOperation()` (a hotkey capture's cancel, then `graph.back()` while Graph shows), so the rule is tested; `MainWindowController`'s `onCancel` calls it.
  - Meetings', Timeline's and Graph's empty states share a new `App/Design/EmptyState` (the cloud-and-pulse mark, title, message, an optional action); `MeetingsPage.swift` and `TimelinePage.swift` lose their private copies. Texts unchanged.
  - The range switch shows whenever the page has content, and in the empty state while the range is not All time, so an empty range can be left; the mockup hides it on an empty library.
  - `MainWindowModelTests` also cover the config reaching the graph's switches, Esc on and off Graph, and entering Settings surveying Tag older meetings (handed forward from Stage 16).
- **Stage 21.**
  - `GraphContent.meetings` (the counted meetings in the range by id) is added in `GraphSource.swift`, with a `GraphSourceTests` case, since the focus list's rows need each meeting's title, project, day and length and `GraphFocus` carries ids only.
  - `GraphModel` gains `scene` and `played`, so a return finds the canvas's picture as it was left and plays nothing (R3); the canvas decides the motion: a new `playID` opens, the same nodes on a new size move at once, anything else glides.
  - Pure helpers `GraphGeometry` (reach, nearest hit, the 4 pt drag, link ends) with `GraphGeometryTests`; `GraphPicture` builds the scene's target and each node's look for the whole view and the focus.
  - Following the mockup: the panel, first on the page, has no hairline above it; hover dims only in the whole view, while in focus a hovered neighbour marks the list; labels carry a canvas-coloured edge; a neighbour's name over 13 characters shows 12 and an ellipsis; beside the list the centre stands at 200/672 of the width, 8 pt above the middle.
  - With fewer than two nodes the legend and caption go with the graph; the pointer stays. The hover line's "Drag to turn the graph." prefix waits for the 3D view (Stage 23).
- **Stage 22.**
  - `FlowLayout` gains `lineSpacing`, `centred` and `baselines`, with an `arrange(_:width:)` over plain item sizes and `FlowLayoutTests`, so the cloud's lines are centred and its words share a baseline as in the mockup (2 pt between lines, 14 pt between words). Existing users are unchanged.
  - `GraphModel` gains `wordsPlayed`, the `playID` whose words have faded in, so the words fade once an opening and a return plays nothing (R3).
  - Following the mockup: the two largest bands are in `color.text`, the rest in `color.text.secondary`, heading words in `color.accent`; a word is underlined while hovered; the caption goes with the stepper while the hint shows. Pure helpers `MoversPanel.figures`/`spoken`, `WordCloudView.style`/`colour`/`priority` and `WordsPanel.label` are tested in `MoversPanelTests` and `WordCloudViewTests`.
- **Stage 23.**
  - Pure helpers in `GraphGeometry`: `focusSphere(count:radius:)` (the mockup's ×1.2 across, ×0.92 down), `scaled(_:width:)` (`settle3D`'s 672-pt space to the canvas) and `neighbourLabel(at:radius:centre:width:lineHeight:three:)` (Stage 21's placement, and under the figure in 3D, as in the mockup). `GraphPanel.hoverLine(_:linked:three:)` holds the hover line. All tested in `GraphGeometryTests` and a new `GraphPanelTests`.
  - The canvas's choice of motion moves into `GraphPicture.motion(from:to:showing:)`, tested. Stage 21's rule took a 2D ↔ 3D switch for a new size, since the looks and links match, and placed it at once; the switch now glides over 0.7 s. A return in 3D compares the scene without its turn and tilt, so a graph dragged or turned before leaving plays nothing on return (R3).
  - The whole view's middle stands 6 pt above the canvas's (`GraphPicture.wholeLift`), as the mockup's; 2D is unchanged, its points being relative to it. The 3D sphere's radius is the orbit's (104 pt, 132 pt stacked), not scaled with the width, as in the mockup.
  - The paused timeline was checked by reading: while paused it draws at its last tick's date, and the scene gives the turn banked at the pause, the drag's camera and the change's end state at that date, so a hover pause, a drag and the turn's end draw as they should.
- **Stage 24.**
  - README: besides the Graph page and Privacy, the window paragraph gains **Graph…** and ⌘4, and Command line and agents gains `meetings graph` and `get_graph`. Privacy also says `graph` and `get_graph` read remembered people's names, never voiceprints or identifiers, and that neither the command line nor the MCP server reads `word-counts.json`.
  - v11 plan: beyond the rows named, R15, R27, R31, R34 and R35 of the coverage map, the Risks, planning decisions 4, 10, 22, 24 and 30 and the Stage 7 goal now say what moved to v14. The schedule drops Stages 23, 24 and 26 (Stage 25 then Stage 27, serial) and the critical path follows. Deviation records are left as written.
  - The acceptance run (step 3) is manual and was not performed here.
