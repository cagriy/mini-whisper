# Meeting Tags — Implementation Plan v13

**Status:** Draft
**Date:** 2026-12-03
**Design:** [feature-design-v13-Meeting-Tags.md](./feature-design-v13-Meeting-Tags.md)

## Overview

Meetings gain one project (from a list kept in Settings › Meetings) and up to twelve tags, written by the summariser in the request that already writes the summary and the title, corrected by hand, and used to find meetings in the list, Search, exports and agent access. The plan builds the core first, bottom up through the module graph: the project list in `MWConfig` (Stage 1); the filing model, the index, the store sweep, search and export in `MWMeetings` (Stages 3–5); the CLI and MCP filters in `MWAgentAccess` (Stage 6); the prompt, reply peel and `Summariser` (Stage 7) and the controller (Stages 8–9) in `MWMeetingPipeline`. The app follows: the two design-system deltas (Stage 2, built beside Stage 1), the meeting window's model and coordinator (Stage 10), the meeting pages (Stage 11), the Settings Projects card with rename and delete (Stage 12), the Meetings list filter (Stage 13) and the Search page (Stage 14). Stage 15 runs one live summary and the acceptance pass. Each stage maps to the design's §5 units one to one or a few to one, and leaves both the package and the app building and green.

## Development strategy — Test-Driven Development

Every behavior-changing stage in this plan follows the TDD cycle:

1. **Write the test first.** Add the test(s) that describe the new behavior.
2. **Run the test and confirm it fails.** Capture the failure to prove the test exercises the new behavior.
3. **Write the implementation.** The minimum code needed to satisfy the test.
4. **Run the test and confirm it passes.** Plus the surrounding suite, to catch regressions.

Stages that fit a sanctioned non-red-first category — non-TDD (scaffolding | config-only | integration-verified), behaviour-preserving refactor/deletion, characterization/guard tests, platform-only/UI wiring, external prerequisite (gated) — are labeled with that category and a one-line justification.

**Compiled-language first red.** Swift 6, so a test that names a type or member that does not exist yet fails to *build* before any assertion runs. That build error (`cannot find 'X' in scope` / `value of type 'Y' has no member 'z'`) is the expected first red for every stage that introduces a new symbol; the stage then scaffolds the empty API (types and signatures returning empty values), re-runs, and confirms red as `#expect` failures before implementing.

**Runners and commands** (all executed once on 2026-12-03 against `3f55b01` plus the uncommitted `DESIGN.md`/specimen edits):

| Layer | Command | Baseline |
|---|---|---|
| Core tests | `cd Packages/MiniWhisperCore && swift test` (one module: `--filter <Suite>`) | exit 0; 20 test runs totalling 1734 tests in 156 suites, all passed; integration suites skipped |
| Core build | `cd Packages/MiniWhisperCore && swift build` | exit 0 |
| App build | `xcodegen generate && xcodebuild -project "Mini Whisper.xcodeproj" -scheme MiniWhisper -destination 'platform=macOS' -derivedDataPath .dd build` | `** BUILD SUCCEEDED **` |
| App tests | `xcodegen generate && xcodebuild -project "Mini Whisper.xcodeproj" -scheme MiniWhisper -destination 'platform=macOS' -derivedDataPath .dd test` (one suite: append `-only-testing:AppTests/<Suite>`; selection verified with `AppTests/DSTests`: 6 tests, `** TEST SUCCEEDED **`) | `✔ Test run with 619 tests in 58 suites passed`, `** TEST SUCCEEDED **` |
| Live summary | `MW_INTEGRATION=1 ANTHROPIC_API_KEY=… swift test --filter SummariserFilingLiveTests` | selection-verified only (spends money): the precedent `swift test --filter AnthropicIntegrationTests` without the variables runs 1 test, reported skipped, exit 0 |

Read the `✔/✘ Test run with N tests …` lines, not XCTest's `Executed 0 tests`. Core totals are the sum over the per-target runs.

**Runner facts.** Swift Testing, `import Testing`, `@Suite struct <Type>Tests`. SwiftPM discovers new files in an existing target's folder, and every new core file here joins an existing source or test target, so `Package.swift` is not edited. App sources under `App/` and tests under `AppTests/` are picked up by `xcodegen generate`, which both app commands run first. `swift test` in one checkout holds SwiftPM's `.build` lock, so a second run there waits; in separate worktrees each run has its own `.build`, every store test writes under its own `TempDirectory`, and the integration suites skip without `MW_INTEGRATION`, so two worktrees can run it at once. `xcodebuild test` launches the app host under the fixed bundle ID; two concurrent runs were not established as safe, so every stage verified by an app command is treated as unable to run beside another. Nothing skips on a missing gitignored artefact: the app commands regenerate the git-ignored project themselves.

**When the app build applies.** Stages 1 and 3–7 change only core types the app consumes additively (new members, defaulted parameters, new types; no new case on an enum the app switches over), so their checks are `swift test` and `swift build`. Stage 8 adds a `MeetingEvent` case, whose one exhaustive consumer is in the app, and from Stage 8 on every stage runs the app tests as well. Stage 15 runs both full suites.

**Test conventions used** (siblings named per new file in each stage): core suites under `Packages/MiniWhisperCore/Tests/<Module>Tests/<Type>Tests.swift`; app suites under `AppTests/<Type>Tests.swift` with `@testable import MiniWhisper`, which cannot import `MWTestSupport` and use real `ConfigStore`s in temp directories as `AppTests/VocabularyModelTests.swift` does. Controller tests use `MeetingHarness` (`Tests/MWMeetingPipelineTests/MeetingControllerTests.swift`), whose `config` is a real `ConfigStore` and whose `store` is a real `MeetingStore`. Nothing here is timed; no test sleeps.

## Requirements coverage map

| Design req | Delivered by stage(s) |
| --- | --- |
| R1: one request returns summary, title, project and tags | Stage 7, Stage 8 |
| R2: project stored only when it matches the request's list and the current config | Stage 7, Stage 8 |
| R3: ≤5 lowercase English tags, 1–3 words, ≤30 chars; 150 most-used sent, reuse first | Stage 3, Stage 4, Stage 7, Stage 8 |
| R4: code-owned rule appended to any prompt; filing block never in the stored summary | Stage 7 |
| R5: new-project suggestion; Add creates and assigns; Dismiss remembered | Stage 3, Stage 7, Stage 9, Stage 10, Stage 11 |
| R6: a hand-set or hand-cleared project is fixed; later requests carry no list or rule | Stage 3, Stage 8, Stage 9, Stage 10, Stage 11 |
| R7: chooser preselects a listed default; a typed name is created at Start only | Stage 9, Stage 10, Stage 11 |
| R8: finished meeting: change/clear/create project, add/remove tags (≤12); live: project only | Stage 3, Stage 9, Stage 10, Stage 11 |
| R9: Regenerate keeps hand edits and replaces the model's other tags | Stage 3, Stage 8 |
| R10: Settings project list: rules, add, hint, rename, delete, default, duplicate error | Stage 1, Stage 12 |
| R11: rename follows onto every stored and open meeting and the default; delete unassigns after a counted confirm | Stage 1, Stage 3, Stage 4, Stage 9, Stage 10, Stage 12 |
| R12: Meetings list filter by project (or No project) and tag, count line, empty state, not persisted | Stage 13 |
| R13: Search matches project names and tags and shows which matched | Stage 5, Stage 6, Stage 14 |
| R14: `project:` and `tags:` in exported front matter | Stage 5 |
| R15: CLI `--project`/`--tag`, JSON rows, MCP `list_meetings` properties; read-only | Stage 4, Stage 6 |
| R16: older files load unchanged; an unfiled meeting is written as before | Stage 1, Stage 3, Stage 4 |
| R17: a test call is never filed | Stage 8, Stage 9, Stage 10, Stage 11 |
| R18: no names, hints or tags in logs; the card's disclosure | Stage 8, Stage 9, Stage 12 |
| R19: names, hints and vocabulary only as escaped data in named blocks | Stage 7 |
| R20: `MiniWhisperCore` dependency-free, dependencies flow downwards | Stage 1, Stage 3, Stage 7, Stage 15 |
| R21: UI as the accepted mockups and `DESIGN.md` | Stage 2, Stage 11, Stage 12, Stage 13, Stage 14, Stage 15 |

## Stages

### Stage 1 — Project names and the project list in config

**Goal:** `Config` carries the project list and the default project, with the design's rules enforced by its list operations and by `validated()`.
**Design references:** §5 Architecture (`ProjectName`, `MeetingProject`, `Config` project list), §5 Data model (`config.json`), §5 Failure cases (hand-edited config, a project named "None")
**Touches:** `Packages/MiniWhisperCore/Sources/MWConfig/ProjectName.swift` (new), `Packages/MiniWhisperCore/Sources/MWConfig/MeetingProject.swift` (new; also `ProjectListError`), `Packages/MiniWhisperCore/Sources/MWConfig/Config.swift`, `Packages/MiniWhisperCore/Tests/MWConfigTests/ProjectNameTests.swift` (new), `Packages/MiniWhisperCore/Tests/MWConfigTests/ConfigProjectsTests.swift` (new; sibling `Tests/MWConfigTests/ConfigCodingTests.swift`)

**Steps (TDD):**
1. Write tests:
   - `ProjectNameTests`: `sanitised` turns control characters and newlines into spaces, collapses whitespace, trims, cuts to 60, returns nil when empty; `same` compares ignoring case.
   - `ConfigProjectsTests`: `addProject(name:hint:)` refuses empty (`.empty`), a case-insensitive duplicate (`.duplicate`) and a 101st (`.full`); `renameProject` refuses a duplicate and an unknown name (`.missing`) and renames the default with it; `setProjectHint` makes the hint single-line and cuts it to 200; `removeProject` clears the default when it was that project; `setDefaultProject(nil)` clears; `validated()` drops nameless entries and later duplicates, cuts to 100, repairs hints, clears a default that is not listed and rewrites it to the listed spelling; decoding a file without either key yields `[]` and nil; a malformed `meeting_projects` falls back to `[]` without the file being treated as corrupt; encoding always writes `meeting_projects` and writes `meeting_default_project` only when set; neither key lands in `extra`.
   Expected initial failure: build error `cannot find 'ProjectName' in scope` and `value of type 'Config' has no member 'meetingProjects'`.
2. Scaffold the empty API (types, signatures returning `nil`/no-ops), run `swift test --filter "ProjectNameTests|ConfigProjectsTests"` — confirm red as `#expect` failures.
3. Implement: `ProjectName.sanitised(_:)` and `same(_:_:)`; `MeetingProject { name, hint }` Codable as `{"name","hint"}`; `ProjectListError` (`.empty`, `.duplicate`, `.full`, `.missing`); in `Config.swift` the fields `meetingProjects`, `meetingDefaultProject`, the five mutating operations returning `ProjectListError?`, the two keys in `Key` and `Key.all`, tolerant decoding with `try?` (as `meetingSilenceStopSeconds` is decoded), encoding, and the `validated()` rules.
4. Run the two suites — confirm pass. Run `swift test` and `swift build` — confirm no regressions (`ConfigCodingTests` unchanged and green).

**Definition of done:**
- Both new suites green; full core suite green; `swift build` exit 0.
- A config file without the keys round-trips with only `meeting_projects: []` added.

**Risks specific to this stage:** None.

### Stage 2 — Design components: Add chip, pill-menu states, entry popover

**Category:** hybrid — full TDD for the menu's item state; **platform-only/UI wiring** remainder (SwiftUI drawing of the chip, pill states and popover has nothing host-assertable).
**Goal:** The app's design system gains the two recorded deltas (decisions 93 and 94) and the popover the filing controls open.
**Design references:** §5 Architecture (App target: `Chip` `.add`, `PillMenu` states, `EntryPopover`), §5 Design language, §5 Departures from the mockups; `DESIGN.md` (Chip, Pill menu rows; decisions 93, 94)
**Touches:** `App/Design/Chip.swift`, `App/Design/PillMenu.swift`, `App/Design/EntryPopover.swift` (new), `AppTests/PillMenuTests.swift` (new; sibling `AppTests/DSTests.swift`)

**Steps (TDD):**
1. Write test `AppTests/PillMenuTests.swift`: `PillMenu.menu(for:)` gives one `NSMenuItem` per item with its title, `isEnabled`, a separator above a `separated` item, and `state == .on` exactly for `checked` items. Expected initial failure: build error `type 'PillMenu' has no member 'menu'` and `extra argument 'checked'`.
2. Run `… test -only-testing:AppTests/PillMenuTests` — confirm it fails as expected (then as `#expect` failures once `menu(for:)` is scaffolded).
3. Implement:
   - `PillMenu.Item` gains `var checked = false`, declared before `action` so the 22 existing `PillMenu`/`Item` call sites compile unchanged; `popUp` builds through the extracted `static func menu(for:) -> NSMenu`, which sets `.on` for checked items.
   - `PillMenu` gains `enum Appearance { case plain, set, empty }` (default `.plain`) and an optional leading `symbol`: Set is `DS.Colors.accentSoft` fill, `DS.Colors.accent` label, no border; Empty is a dashed `DS.Colors.line` border with a `DS.Colors.textSecondary` label.
   - `Chip.Kind.add`: dashed `DS.Colors.line` border, `textSecondary` label, leading `plus`, and an optional tap action; the three `switch kind` sites in `Chip.swift` handle it.
   - `EntryPopover`: a `.popover` modifier around a DS `dsField()` text field (draft binding, character limit), up to a few rows (`title`, optional trailing `detail`, action), an optional hint line in `DS.Colors.warn`; Return runs the highlighted row (the first by default; ↑/↓ move it), Escape closes.
4. Run the suite — confirm pass. Run the app tests — confirm no regressions.
5. Integration-verified remainder: app build succeeds; in a scratch preview or the running app, compare Add chip, Set/Empty pills and the popover against the `Filing row` mockup and `DESIGN.md` decisions 93–94, in light and dark.

**Definition of done:**
- `PillMenuTests` green; app tests green; existing `PillMenu` call sites untouched.
- The three components match `DESIGN.md`'s recorded tokens.

**Risks specific to this stage:** A dashed border on a `Capsule` needs `strokeBorder(style: StrokeStyle(dash:))`; check the hairline width matches the solid one.

### Stage 3 — Tags and the meeting's filing

**Goal:** A meeting can carry a `MeetingFiling` whose pure rules implement every hand-edit, summary-merge and refile behaviour, written only when non-empty.
**Design references:** §5 Architecture (`TagText`, `MeetingFiling`), §5 Data model (`meeting.json`, `MeetingFiling` keys and rules)
**Touches:** `Packages/MiniWhisperCore/Sources/MWMeetings/TagText.swift` (new), `Packages/MiniWhisperCore/Sources/MWMeetings/MeetingFiling.swift` (new), `Packages/MiniWhisperCore/Sources/MWMeetings/MeetingModel.swift` (`Meeting.filing`, `updateFiling(_:)`), `Packages/MiniWhisperCore/Tests/MWMeetingsTests/TagTextTests.swift` (new; sibling `Tests/MWMeetingsTests/TitleSanitizerTests.swift`), `Packages/MiniWhisperCore/Tests/MWMeetingsTests/MeetingFilingTests.swift` (new), `Packages/MiniWhisperCore/Tests/MWMeetingsTests/MeetingModelTests.swift`

**Steps (TDD):**
1. Write tests:
   - `TagTextTests`: lowercases; drops one leading `#`; keeps letters, digits, spaces and `- + # . / &`; collapses whitespace; nil when empty, over 30 characters or over three words; non-Latin letters kept.
   - `MeetingFilingTests`: each rule of design §5 Data model — `setProject`, `clearProject`, `addTag` (no-op when present or at 12, returns whether added, un-removes), `removeTag`, `adopt` (keeps a hand-set or hand-cleared project; drops `tagsRemoved`, cuts the model's tags to 5, appends `tagsAdded`, cuts to 12; a Regenerate merge, R9), `acceptSuggestion`, `dismissSuggestion` (latest 20 kept), `tagsRemoved` latest 50, `refile` for a rename (keeps `projectByUser`) and a delete (clears it), `isEmpty`; `Codable` leaves out nil, false and empty values and decodes `{}`.
   - `MeetingModelTests`: `meeting-v0.5.json` decodes with `filing == nil`; `updateFiling` with an empty filing stores nil, and the meeting then encodes byte-for-byte as it did before the call, with no `filing` key (R16).
   Expected initial failure: build error `cannot find 'TagText' in scope`, `cannot find 'MeetingFiling' in scope`.
2. Scaffold, run `swift test --filter "TagTextTests|MeetingFilingTests|MeetingModelTests"` — confirm `#expect` failures.
3. Implement `TagText.sanitised(_:)`; `MeetingFiling` (value type, custom `Codable`, rules, using `ProjectName.same` from MWConfig, which MWMeetings already depends on); `Meeting.filing: MeetingFiling?` declared after `timing` and left out of `init` as `utcOffsetSeconds` is; `mutating func updateFiling(_:)` storing nil when `isEmpty`.
4. Run the suites — confirm pass. `swift test` and `swift build` — no regressions.

**Definition of done:** the three suites green; full core suite green; `Meeting.init`'s callers unchanged.

**Risks specific to this stage:** None.

### Stage 4 — Index fields, the store sweep and the tag vocabulary

**Goal:** The index carries each meeting's project and tags, the store can rename or clear a project across stored meetings, and the vocabulary of tags in use is computable from the index.
**Design references:** §5 Architecture (`FilingVocabulary`, `MeetingStore.refile`), §5 Data model (`index.json`), §5 Interfaces (Store), §5 Failure cases (sweep fails), §5 Performance (Sweep)
**Touches:** `Packages/MiniWhisperCore/Sources/MWMeetings/MeetingModel.swift` (`IndexEntry`), `Packages/MiniWhisperCore/Sources/MWMeetings/MeetingStore.swift` (`entry(for:)`, `refile(project:to:skipping:)`, `RefileError`), `Packages/MiniWhisperCore/Sources/MWMeetings/FilingVocabulary.swift` (new; `TagUse`), `Packages/MiniWhisperCore/Tests/MWMeetingsTests/MeetingStoreTests.swift`, `Packages/MiniWhisperCore/Tests/MWMeetingsTests/FilingVocabularyTests.swift` (new; sibling `Tests/MWMeetingsTests/MeetingStoreTests.swift`)

**Steps (TDD):**
1. Write tests:
   - `MeetingStoreTests`: after `update` of a filed meeting the index entry carries `project` and `tags`; an unfiled meeting's entry encodes without either key; `index-v0.5.json` decodes with both nil; `refile(project:to:skipping:)` renames matching meetings ignoring case (file and index), clears on `to: nil` (and `projectByUser` becomes false), skips held ids, leaves other projects alone, returns the count; with one meeting's `meeting.json` made unreadable it renames the rest, the index holds their new names, and it throws `RefileError(failed: 1)`.
   - `FilingVocabularyTests`: tags of non-test entries ordered by use count, then latest `startedAt`, then name; `limit` honoured; counts returned; test calls excluded.
   Expected initial failure: build error `value of type 'IndexEntry' has no member 'project'`, `cannot find 'FilingVocabulary' in scope`.
2. Scaffold, run `swift test --filter "MeetingStoreTests|FilingVocabularyTests"` — confirm `#expect` failures.
3. Implement: `IndexEntry.project: String?`, `tags: [String]?` with `= nil` defaults appended to `init` (all 19 existing construction sites compile unchanged); `entry(for:)` fills them from `meeting.filing` (empty tags → nil); `refile` loads, applies `MeetingFiling.refile`, writes each `meeting.json`, updates the in-memory entries, writes the index once after the loop, logs a warning per skipped meeting with its id and error (as `scan()` does), then throws when any failed; `FilingVocabulary.tags(in:limit:) -> [TagUse]`.
4. Run the suites — confirm pass. `swift test` and `swift build` — no regressions.

**Definition of done:** both suites green; full core suite green; no `IndexEntry(` call site edited.

**Risks specific to this stage:** None.

### Stage 5 — Search and export carry project and tags

**Goal:** Search matches project names and tags and reports which matched; exported front matter carries `project:` and `tags:`.
**Design references:** §5 Architecture (`MeetingSearch`, `MeetingMarkdown`), §5 Interfaces (Search, Export), §5 Security (Export)
**Touches:** `Packages/MiniWhisperCore/Sources/MWMeetings/MeetingSearch.swift`, `Packages/MiniWhisperCore/Sources/MWMeetings/MeetingMarkdown.swift`, `Packages/MiniWhisperCore/Tests/MWMeetingsTests/MeetingSearchTests.swift`, `Packages/MiniWhisperCore/Tests/MWMeetingsTests/MeetingMarkdownTests.swift`

**Steps (TDD):**
1. Write tests (meetings built inline from `MeetingFixtures` with a filing set; `MeetingFixtures` itself is not edited):
   - `MeetingSearchTests`: a project-only match is a hit with no snippets and `project` set; a tag match lists only the matching tags; a match in both a tag and the transcript carries both; no match leaves `project`/`tags` nil and absent from the encoded JSON; the existing title-only hit test still holds.
   - `MeetingMarkdownTests`: front matter of a filed meeting has `project:` and `tags: [a, b]` after `app:` in both exports; a name needing quotes (`"Q3: launch"`, `"#infra"`, a comma inside a flow tag) is quoted; an unfiled meeting's exports equal the existing golden files byte for byte.
   Expected initial failure: build error `extra arguments 'project', 'tags'` / `value of type 'SearchHit' has no member 'project'`; front-matter tests fail on missing lines.
2. Run `swift test --filter "MeetingSearchTests|MeetingMarkdownTests"` — confirm red.
3. Implement: `SearchHit.project: String?`, `tags: [String]?` with defaulted `init` parameters; `search` makes a meeting a hit on snippets, title, project or tag; `frontMatter` appends `project: \(yaml(name))` and `tags: [` + `yaml(_, inFlow: true)` + `]` when set.
4. Run the suites — confirm pass; golden files unchanged. `swift test` and `swift build` — no regressions.

**Definition of done:** both suites green; `Fixtures/golden/northwind-*.md` untouched; full core suite green.

**Risks specific to this stage:** None.

### Stage 6 — Agent access: list filters and search lines

**Goal:** `mini-whisper meetings list --project/--tag`, the new search lines, and `list_meetings`' `project`/`tag` properties, all read-only.
**Design references:** §5 Architecture (`MeetingsCLI`, `MCPServer`), §5 Interfaces (CLI, MCP), §5 Security (Agent input)
**Touches:** `Packages/MiniWhisperCore/Sources/MWAgentAccess/MeetingFilter.swift` (new; the shared matching), `Packages/MiniWhisperCore/Sources/MWAgentAccess/MeetingsCLI.swift`, `Packages/MiniWhisperCore/Sources/MWAgentAccess/MCPServer.swift`, `Packages/MiniWhisperCore/Sources/MWAgentAccess/MCPMessages.swift` (`ListArguments`), `Packages/MiniWhisperCore/Tests/MWAgentAccessTests/MeetingsCLITests.swift`, `Packages/MiniWhisperCore/Tests/MWAgentAccessTests/MCPServerTests.swift`

**Steps (TDD):**
1. Write tests (filed meetings built inline in each suite's in-memory reader; `SeededMeetings.swift` is not edited, so existing counts stay):
   - `MeetingsCLITests`: `list --project Alpha` matches ignoring case; `list --tag Budget` matches after lowercasing; both combine with AND in either order, before `--json`; no match prints nothing, exit 0; a missing value, a repeated or unknown option is a usage error (exit 2); `--json` rows carry `project` and `tags`; text rows are unchanged; `search alpha` prints `<id>  -  project  Alpha` before that meeting's snippet lines, `<id>  -  tag  <tag>` per tag, and the title line only for a hit with no snippets whose title contains the query. Update the usage-prefix assertion at `:151` to the new first line.
   - `MCPServerTests`: `tools/list` shows `list_meetings` with optional string `project` and `tag` (each `maxLength` 10 000; `required` still absent) and descriptions naming projects and tags; `tools/call list_meetings` with no arguments lists all, with `project`/`tag` filters as the CLI; an overlong value is the existing malformed-params error; `search_meetings` hits carry the new fields.
   Expected initial failure: CLI tests fail on exit code 2 for `--project` (usage error today) and missing lines; MCP tests fail on the schema's empty `properties`.
2. Run `swift test --filter "MeetingsCLITests|MCPServerTests"` — confirm red.
3. Implement: `MeetingFilter.apply(_ entries:, project:, tag:)`; CLI option parsing for `list`, usage text (`usage: mini-whisper meetings list [--project <name>] [--tag <tag>] [--json]`), search lines; `MCP.ListArguments { project, tag: BoundedString? }` decoded so that absent `arguments` means no filter; `Tool.listMeetings` schema and descriptions; `search_meetings` description. The log keeps the command or tool name only.
4. Run the suites — confirm pass. `swift test` and `swift build` — no regressions.

**Definition of done:** both suites green; `AgentMeetingsTests` green (test calls still absent); full core suite green.

**Risks specific to this stage:** None.

### Stage 7 — Filing prompt, reply peel and the Summariser

**Goal:** Given a `FilingRequest`, the Summariser appends the code-owned rule and escaped data blocks, peels the filing block from the reply, and returns it beside the summary; without one, the request and reply are exactly as today.
**Design references:** §5 Architecture (`FilingPrompt`, `FilingReply`, `Summariser`), §5 Interfaces (Summary request, `FilingReply.resolved`), §5 Security (Prompt injection, Reply as input), §5 Failure cases (no block, code fence, unlisted project, "None")
**Touches:** `Packages/MiniWhisperCore/Sources/MWMeetingPipeline/FilingPrompt.swift` (new; `FilingRequest`), `Packages/MiniWhisperCore/Sources/MWMeetingPipeline/FilingReply.swift` (new), `Packages/MiniWhisperCore/Sources/MWMeetingPipeline/Summariser.swift`, `Packages/MiniWhisperCore/Sources/MWMeetingPipeline/MeetingController.swift` (the one `.ready` pattern at `:1233`), `Packages/MiniWhisperCore/Tests/MWMeetingPipelineTests/FilingPromptTests.swift` (new), `Packages/MiniWhisperCore/Tests/MWMeetingPipelineTests/FilingReplyTests.swift` (new), `Packages/MiniWhisperCore/Tests/MWMeetingPipelineTests/SummariserTests.swift` (sibling for both new files)

**Steps (TDD):**
1. Write tests:
   - `FilingPromptTests`: the three rule shapes (non-empty list; empty list: no `project:` line, the reworded `new project:` line; `projects == nil`: the `tags:` line only); `<projects>` lines `- name: hint` and `- name`; `<tags>` comma-separated; a name or hint containing `</projects>` or a tag containing `</tags>` is escaped by `MeetingTextEscaping`; an empty block is left out; the data-rule clause names only the blocks sent.
   - `FilingReplyTests`: `peel` with the block before the title, after it, mid-reply, unterminated, absent, inside a code fence (the empty fence stays), with unknown lines and mixed-case keys and tag names; only the first block is read; the blank lines it leaves are removed. `resolved` for a listed name (configured spelling returned), an unlisted name, a project deleted since the request, `none`, a project named "None", a suggestion equal to a listed project (becomes the project), a declined suggestion (dropped), no suggestion when the request carried no list, bad and duplicate tags, more than five tags.
   - `SummariserTests`: with a request, the system prompt is `[prompt, subjectRule, rule, dataRule]` for the default and a customised prompt file (R4); the user message has `<projects>` and `<tags>` after `Speakers:`; a reply with the block before the `# ` title yields the right subject, a summary text without the block, and the parsed filing; `run(meeting)` without a request keeps the existing exact system and user strings (`:39`, `:61`) and returns `filing: nil`. Update the construction at `:154` and the patterns at `:161`, `:187` to the three-value case.
   Expected initial failure: build error `cannot find 'FilingPrompt' in scope`, `cannot find 'FilingReply' in scope`, `extra argument 'filing' in call`.
2. Scaffold, run `swift test --filter "FilingPromptTests|FilingReplyTests|SummariserTests"` — confirm `#expect` failures.
3. Implement: `FilingRequest`, `FilingPrompt.rule(_:)`, `.blocks(_:)`, `.dataClause(_:)`; `FilingReply.peel(_:)` and `resolved(for:current:declined:)` (tags through `TagText`, names through `ProjectName`); `Summariser.run(_:filing: FilingRequest? = nil)`, `dataRule` as a function of the request that returns today's text for nil, `peel` before `split`, `SummaryOutcome.ready(Summary, subject:, filing:)`; in `MeetingController.requestSummary` the pattern becomes `case .ready(let summary, let subject, _)` (Stage 8 uses the reply).
4. Run the suites — confirm pass. `swift test` and `swift build` — no regressions.

**Definition of done:** three suites green; full core suite green; no change to a request sent without a `FilingRequest`.

**Risks specific to this stage:** `SummaryOutcome` is public and changes shape; its blast radius is the three sites above, all in this stage.

### Stage 8 — Controller: filing on every summary

**Goal:** Every summary request for a non-test meeting carries the filing request, and its reply is adopted into the meeting and announced with a `.filing` event, which the meeting window holds.
**Design references:** §5 Interfaces (Controller: `.filing` event), §5 Control flow (Summary), §5 Failure cases (no block; rename while in flight; user sets the project while in flight; summary fails), §5 Observability
**Touches:** `Packages/MiniWhisperCore/Sources/MWMeetingPipeline/MeetingEvent.swift` (`case filing(MeetingFiling)`), `Packages/MiniWhisperCore/Sources/MWMeetingPipeline/MeetingController.swift` (`requestSummary`, `SummaryAttempt.ready`, `adopt`, `open`), `Packages/MiniWhisperCore/Tests/MWMeetingPipelineTests/MeetingControllerFilingTests.swift` (new; sibling `Tests/MWMeetingPipelineTests/MeetingControllerRegenerateTests.swift`), `App/Meeting/MeetingWindowModel.swift` (`filing` and its `apply` case), `AppTests/MeetingWindowModelTests.swift`

**Steps (TDD):**
1. Write tests:
   - `MeetingControllerFilingTests` (harness with an Anthropic key; projects seeded through `MeetingHarness(configure:)`; tags in use and hand edits from meetings seeded with a filing, since the hand actions arrive in Stage 9): the request carries the configured projects and the vocabulary (≤150, from `FilingVocabulary` over `deps.store.index()`); with `projectByUser` it carries no list and no project rule (R6); a test call's request carries neither rule nor blocks and its meeting stays unfiled (R17); a reply with a block assigns the listed project, sets tags and a suggestion, saves `meeting.json` and the index, and emits `.filing` before `.summary(.ready)`; Regenerate of a meeting seeded with a hand-set project, a hand-added tag and a hand-removed tag keeps the first two and never re-adds the third (R9); a project renamed in the config between request and reply leaves the meeting unassigned; a reply without a block leaves the filing as it was; a failed summary changes nothing; opening a stored filed meeting emits `.filing`; logs carry counts and no names (`CapturingLogSink`).
   - `MeetingWindowModelTests`: `apply(.filing(f))` sets `filing`.
   Expected initial failure: build error `type 'MeetingEvent' has no member 'filing'`; then `#expect` failures on the request text and stored filing.
2. Run `swift test --filter MeetingControllerFilingTests` and the app suite `MeetingWindowModelTests` — confirm red.
3. Implement: the event case; `requestSummary` builds `FilingRequest` (nil for a test call; `projects` nil when `projectByUser`; vocabulary from the index, empty when unreadable) and returns it with the reply in `SummaryAttempt.ready`; `adopt` resolves against the request, `configStore.load().meetingProjects` and `declinedProjects`, merges with `MeetingFiling.adopt`, calls `updateFiling`, emits `.filing` (before `.summary(.ready)`, which `summarise`/`regenerateSummary` emit after `adopt` returns), logs `filing: project set|none, tags <n>, suggestion yes|no`, or one info line with no content when no block came back; `open` emits `.filing` with the opening events. In the app, `MeetingWindowModel` gains `private(set) var filing: MeetingFiling?` and handles the case in `apply` (its one exhaustive `MeetingEvent` switch); `MeetingCoordinator`'s switch has a `default` and needs nothing yet.
4. Run the suites — confirm pass. `swift test`, `swift build`, the app build and the app tests — no regressions.

**Definition of done:** new suite and the extended app suite green; both full suites green; the app builds.

**Risks specific to this stage:** Existing open-path tests assert events with `contains`, so the extra opening event is safe; the window shows nothing new until Stage 11.

### Stage 9 — Controller: hand filing actions and the meeting-side refile

**Goal:** The controller exposes the six filing actions with the design's state rules, creating a project in the config when a hand choice names a new one.
**Design references:** §5 Interfaces (Controller), §5 Failure cases (list full, config write fails), §5 Observability
**Touches:** `Packages/MiniWhisperCore/Sources/MWMeetingPipeline/MeetingController.swift`, `Packages/MiniWhisperCore/Tests/MWMeetingPipelineTests/MeetingControllerFilingActionsTests.swift` (new; sibling `Tests/MWMeetingPipelineTests/MeetingControllerNamingActionsTests.swift`)

**Steps (TDD):**
1. Write `MeetingControllerFilingActionsTests`: `setProject` works recording, paused and stopped, marks the choice the user's, emits `.filing` and saves; `setProject(nil)` is a hand clear; a name not in the config is added there first (empty hint) and the configured spelling of an existing name is used; with 100 projects it emits `.error("Up to 100 projects. Remove one in Settings › Meetings.")` and leaves the meeting unchanged; a config write failure (config directory made read-only for the test, restored after) emits `.error` with the reason and changes nothing; `addTag`/`removeTag`/`acceptProjectSuggestion`/`dismissProjectSuggestion` act only when stopped; `addTag` refuses text `TagText` rejects and a 13th tag; accept creates the suggested project and assigns it, keeping the suggestion on failure; dismiss records the name; `refile(from:to:)` renames or clears in any state and emits `.filing`; a project set by hand while a summary request is held (`summarizer.hold()`) survives the reply, whose tags still merge (design §5 Failure cases); every action is a no-op without a meeting and on a test call; logs carry counts only.
   Expected initial failure: build error `value of type 'MeetingController' has no member 'setProject'`.
2. Scaffold, run `swift test --filter MeetingControllerFilingActionsTests` — confirm `#expect` failures.
3. Implement the six methods on `MeetingController` (`setProject`, `addTag`, `removeTag`, `acceptProjectSuggestion`, `dismissProjectSuggestion`, `refile`), each mutating `meeting.filing` through `MeetingFiling`, emitting `.filing`, and saving via `saveMeeting()`; project creation through `configStore.update { $0.addProject(name:hint:) }` with `.duplicate` treated as already present; log `refile: <n> meetings` style counts only.
4. Run the suite — confirm pass. `swift test`, `swift build`, the app build — no regressions (the app does not call these yet).

**Definition of done:** suite green; full core suite green; app builds.

**Risks specific to this stage:** `ConfigStore` is an actor whose `update` validates and writes the whole file; a project created from the live page awaits it during recording. It runs only on a user action and the controller already awaits it there (`:198`), so no new suspension pattern is introduced.

### Stage 10 — Meeting window model and coordinator

**Goal:** The meeting window's model holds everything the filing controls show and the coordinator routes their actions, the chooser's project, the Settings sweep over held sessions, and list/search refresh on `.filing`.
**Design references:** §5 Architecture (App target: `MeetingWindowModel`, `MeetingCoordinator`), §5 Interfaces (UI: meeting pages — model-side rules), §5 Control flow (Hand edit; Start with a chooser project; Rename step 1), §4 Reconciliation (check marks)
**Touches:** `App/Meeting/MeetingWindowModel.swift`, `App/Meeting/MeetingCoordinator.swift`, `App/AppDelegate.swift` (coordinator `projects`/`tagsInUse` wiring), `AppTests/MeetingWindowModelTests.swift`, `AppTests/MeetingCoordinatorTests.swift` (stub +6 methods, new tests), `AppTests/TestCallSessionTests.swift` (stub +6 no-op methods)

**Steps (TDD):**
1. Write tests:
   - `MeetingWindowModelTests`: the project pill's state (Set with the name; Empty "No project"), its menu (configured projects sorted ignoring case, divider, No project, New project…), the assigned project checked, "No project" checked only after a hand clear, an unconfigured current project listed checked above the divider; tag chips and `canAddTag` false at 12; the suggestion line present until accepted or dismissed; `tagSuggestions(for:)` returns up to 6 tags in use containing the draft with counts, then `Add "<draft>"`; the hint "One to three words, up to 30 characters" for text `TagText` refuses; filing controls absent on a test call; the chooser preselects `Chooser.defaultProject` when still listed, shows the default note while it is the choice, and treats No project as no choice.
   - `MeetingCoordinatorTests`: after a successful Start with a chooser project the stub records `setProject(name)`; not on Cancel, a failed Start or Test Call; `MeetingActions.setProject/addTag/removeTag/acceptProject/dismissProject` reach the controller; `refile(from:to:)` reaches every held session (current, opened, finishing) and returns their ids; a `.filing` event calls `changed`.
   Expected initial failure: build error `value of type 'MeetingWindowModel' has no member 'projectPill'`, `type 'MeetingCoordinator' has no member 'refile'`, and the stubs' missing protocol methods once the protocol grows.
2. Run `… test -only-testing:AppTests/MeetingWindowModelTests -only-testing:AppTests/MeetingCoordinatorTests` — confirm red.
3. Implement:
   - `MeetingControlling` gains the six controller methods; both stubs implement them (`MeetingCoordinatorTests` records calls; `TestCallSessionTests` no-ops).
   - `MeetingActions` gains `setProject`, `addTag`, `removeTag`, `acceptProject`, `dismissProject`, each defaulted like `suggestNames`.
   - `MeetingCoordinator.Dependencies` gains `projects: @MainActor () -> [MeetingProject] = { [] }` and `tagsInUse: @MainActor () -> [TagUse] = { [] }`, passed to each model by `makeModel()`; `start()` calls `setProject` after `begin` succeeds when `chooserProject` is set; `refile(from:to:) async -> Set<UUID>` mirrors `scrubVoices(people:)`; the event switch gains `case .filing: deps.changed()`.
   - `MeetingWindowModel` gains the two closures as defaulted `init` parameters (its 9 construction sites compile unchanged), `chooserProject`, and the derived outputs above; `Chooser` gains `defaultProject`, set in `init(config:…)` from `meetingDefaultProject`.
   - `AppDelegate.makeMeetings` wires `projects` to the cached `config.meetingProjects` and `tagsInUse` to `FilingVocabulary.tags(in: (try? store.index()) ?? [], limit: .max)`.
4. Run the two suites — confirm pass. Run the app tests — no regressions.

**Definition of done:** both suites green; app tests green; `TestCallSessionTests` green.

**Risks specific to this stage:** `MeetingControlling` grows by six methods; both conformers in `AppTests` are edited in this stage, or the app test target stops compiling.

### Stage 11 — Meeting pages: project pill and filing row

**Category:** platform-only/UI wiring — SwiftUI views over the model outputs Stage 10 tested; nothing left to assert on the host beyond the build.
**Goal:** The finished page, live header and chooser show and edit project and tags as the accepted `Filing row` mockup does.
**Design references:** §5 Interfaces (UI: meeting pages), §5 Departures from the mockups; `DESIGN.md` (Chip, Pill menu, Status line, decisions 93, 94)
**Touches:** `App/Meeting/ProjectPill.swift` (new), `App/Meeting/FilingRow.swift` (new), `App/Meeting/FinishedPage.swift`, `App/Meeting/LivePage.swift`, `App/Meeting/ChooserPage.swift`

**Steps:**
1. Implement `ProjectPill` (`PillMenu` with the folder symbol, Set/Empty appearance, the model's menu items with `checked`, "New project…" opening an `EntryPopover` with a 60-character field and `Create "<typed>"`), and `FilingRow` (pill, tag chips with remove marks, the `.add` chip opening the tag `EntryPopover`, hidden at 12, and the Info `StatusLine` suggestion with "Add project" and "Dismiss").
2. Wire `FilingRow` into `FinishedPage.head` between the chips and the tabs, not for a test call; the pill after the capture chip in `LivePage.header` while recording or paused; the Project line above the Start row in `ChooserPage.cards`, writing `chooserProject`.
3. Verify: app build and app tests green. Manual pass in light and dark against `mockups/mockup-v13-meeting-filing-options.html#filing-row`: assign, clear, create from the pill; add a tag from the list and a new one; the hint line on bad text; remove a tag; Add project and Dismiss on a suggestion; the pill on the live page; the chooser default note; nothing filing-related on a test call.

**Definition of done:** app builds; app tests green; manual pass recorded in the stage commit message.

**Risks specific to this stage:** The system popover adds its own arrow and material (a recorded departure); keep the field and rows DS-styled inside it.

### Stage 12 — Settings › Meetings: the Projects card, rename and delete

**Goal:** The user manages the project list in Settings, and a rename or delete reaches held sessions, stored meetings and the config in that order.
**Design references:** §5 Architecture (`ProjectRefiler`, `ProjectsModel`, `ProjectsCard`), §5 Interfaces (UI: Settings › Meetings), §5 Control flow (Rename in Settings; Delete), §5 Failure cases (sweep fails), R18 footnote; `DESIGN.md` (Settings card, Dialog, List row, Rounded field, Flag chip)
**Touches:** `App/Meeting/ProjectRefiler.swift` (new), `App/Settings/ProjectsModel.swift` (new), `App/Settings/ProjectsCard.swift` (new), `App/Settings/SettingsModel.swift` (`Dependencies.projects`, `let projects`, `refresh(from:)`), `App/Settings/MeetingsSection.swift` (the card after `summaryPrompt`; the agents card's command text gains the list options), `App/AppDelegate.swift` (wiring), `AppTests/ProjectRefilerTests.swift` (new), `AppTests/ProjectsModelTests.swift` (new; sibling `AppTests/PeopleModelTests.swift`, `AppTests/VocabularyModelTests.swift`)

**Category:** hybrid — full TDD for `ProjectRefiler` and `ProjectsModel`; platform-only/UI wiring remainder for `ProjectsCard`, verified by build and a manual pass.

**Steps (TDD):**
1. Write tests:
   - `ProjectRefilerTests`: rename runs held sessions, then the store sweep skipping their ids, then the config rename, then `changed`, in that order; a store throw stops before the config and reports the failed count; delete runs the same steps with `to: nil` and `removeProject`.
   - `ProjectsModelTests` (real `ConfigStore` in a temp directory): rows sorted ignoring case with hint or "No hint" and the Default flag; add with and without hint; the duplicate error "A project with this name exists" on add and rename, nothing saved; edit hint only writes the config without a sweep; make and clear default; delete prompt text with the meeting count ("<N> meetings become unassigned. Their tags stay." / "No meetings are filed under it."); the add row replaced by "Up to 100 projects." at 100; controls disabled while a sweep runs; a failed sweep shows "Couldn't update <n> meetings. Try again."; `refresh(from:)` replaces the rows.
   Expected initial failure: build error `cannot find 'ProjectRefiler' in scope`, `cannot find 'ProjectsModel' in scope`.
2. Run `… -only-testing:AppTests/ProjectRefilerTests -only-testing:AppTests/ProjectsModelTests` — confirm red.
3. Implement `ProjectRefiler` (closures: `refileOpen`, `refileStored`, `updateConfig`, `changed`), `ProjectsModel` (constructed like `VocabularyModel` with the `ConfigStore`, plus a refiler and a `meetingCount` closure over the index), `SettingsModel` holding it and refreshing it in `refresh(from:)`, `ProjectsCard` (bordered list in the `aliasList` pattern, hover/focus pills, inline edit with Return/Escape, add row, footnote, `DSDialog` delete), the card in `MeetingsSection` after the Summary card, and `AppDelegate` wiring (`meetings?.refile`, `store.refile`, `configStore.update`, `meetingChanged`).
4. Run the suites — confirm pass. App tests — no regressions.
5. Integration-verified remainder: manual pass against the lower section of the filing mockup in light and dark; rename a project with one meeting open on the page and one closed, and confirm both show the new name; delete with the dialog's count.

**Definition of done:** both suites green; app tests green; manual pass done.

**Risks specific to this stage:** `MeetingsSection.swift` is long; add the card as its own view in `ProjectsCard.swift` and keep the section edit to one line plus the agents text.

### Stage 13 — Meetings list: project and tag filter

**Category:** hybrid — full TDD for `MeetingsListModel`; platform-only/UI wiring remainder for `MeetingsPage`.
**Goal:** The Meetings list filters by one project (or No project) and one tag, with the count line, empty state and reset of the accepted `Menu pills` mockup, and rows lead their meta with the project.
**Design references:** §5 Interfaces (UI: Meetings list), §5 Control flow (Filter), §5 Failure cases (filter value disappears); `DESIGN.md` (Pill menu Set state, List row)
**Touches:** `App/Meetings/MeetingsListModel.swift`, `App/Meetings/MeetingsPage.swift`, `App/AppDelegate.swift` (`makeMeetingsList` `projects`), `AppTests/MeetingsListModelTests.swift`

**Steps (TDD):**
1. Write `MeetingsListModelTests` cases: project choices (All, union of configured and indexed names sorted ignoring case, divider, No project); tag choices (All, the 40 most used alphabetically, plus the set tag when outside them); project, No project (excluding test calls), tag, and combined AND filtering of `days`; footer "N of M meetings" without audio size while filtered; the four empty-state sentences and "Reset filter"; reload resets a vanished project or tag to All; `Row.project` carries the project for the meta line; no filter kept on a new model.
   Expected initial failure: build error `value of type 'MeetingsListModel' has no member 'filter'`.
2. Run `… -only-testing:AppTests/MeetingsListModelTests` — confirm red.
3. Implement `Filter` (`project: .all | .none | .named(String)`, `tag: String?`), choices, filtered `days`, footer, empty state, reset, `Row.project`, and `Dependencies.projects: @MainActor () -> [String] = { [] }` (defaulted, so `MainWindowModelTests` and the existing suite construct it unchanged); `MeetingsPage` gets the two `PillMenu`s (Set state when set), the Reset link, the empty state and the accent project in the row meta; `AppDelegate` passes the cached config's names.
4. Run the suite — confirm pass. App tests — no regressions.
5. Integration-verified remainder: manual pass against `mockups/mockup-v13-list-filter-options.html#menu-pills`, light and dark.

**Definition of done:** suite green; app tests green; manual pass done.

**Risks specific to this stage:** None.

### Stage 14 — Search page: matched project and tags

**Category:** hybrid — full TDD for `SearchModel`; platform-only/UI wiring remainder for `SearchPage`.
**Goal:** A meeting hit shows the matched project and tags as chips with the query marked.
**Design references:** §5 Interfaces (UI: Search), §5 Departures (22px chips); `DESIGN.md` (Chip)
**Touches:** `App/Search/SearchModel.swift`, `App/Search/SearchPage.swift`, `AppTests/SearchModelTests.swift`

**Steps (TDD):**
1. Write `SearchModelTests` cases: a hit on a project carries `project` and no snippets; a hit on tags carries only the matching tags; a hit with neither carries nil and empty.
   Expected initial failure: build error `value of type 'SearchModel.MeetingHit' has no member 'project'`.
2. Run `… -only-testing:AppTests/SearchModelTests` — confirm red.
3. Implement `MeetingHit.project`/`tags` from `SearchHit`; in `SearchPage.meetingRow`, Plain chips under the title (folder symbol for the project) with `QueryHighlight` marking.
4. Run the suite — confirm pass. App tests — no regressions.
5. Integration-verified remainder: search a project name and a tag in the running app; check the chips in light and dark.

**Definition of done:** suite green; app tests green; manual check done.

**Risks specific to this stage:** None.

### Stage 15 — Live summary check and acceptance pass

**Category:** non-TDD (integration-verified) — the remaining checks need a live Anthropic call and the running app.
**Goal:** One real summary files a meeting under the default and a customised prompt, and the whole feature passes the acceptance criteria.
**Design references:** §5 Testing strategy (Acceptance), §7 Risks (reply format fragility), §9 Rollout
**Touches:** `Packages/MiniWhisperCore/Tests/MWMeetingPipelineTests/SummariserFilingLiveTests.swift` (new; sibling `Tests/MWTranscriptionTests/AnthropicIntegrationTests.swift`)

**Steps:**
1. Write `SummariserFilingLiveTests`, gated `.enabled(if:)` on `MW_INTEGRATION == "1"` and a non-empty `ANTHROPIC_API_KEY`: run `Summariser` with an `AnthropicClient` over `MeetingFixtures.northwind()` and a request with two projects and a short vocabulary, once with the bundled default prompt and once with a customised prompt that asks for a different format; assert the summary text holds no `<filing>`, a subject came back, and tags pass `TagText`.
2. Confirm selection without spending: `swift test --filter SummariserFilingLiveTests` reports the tests skipped, exit 0.
3. Run it live: `MW_INTEGRATION=1 ANTHROPIC_API_KEY=… swift test --filter SummariserFilingLiveTests` (about $0.02); record the result.
4. Run both full suites and the app build. Check R20: `Package.swift` unchanged, and `grep -rn "^import" Packages/MiniWhisperCore/Sources` shows no new import outside the module's existing dependencies.
5. Manual acceptance in the running app, light and dark: a fresh meeting summarised with a default project, a hand change surviving Regenerate, a suggestion added, a tag added and removed, the list filter, Search, an export's front matter, `mini-whisper meetings list --project … --json`, and the MCP `list_meetings` filter.

**Definition of done:** the live run passes; both full suites green; acceptance pass recorded in the stage commit message.

**Risks specific to this stage:** The live run costs money and needs the user's key in the environment; it is opt-in and never runs in CI.

## Cross-cutting concerns

- **Security** — Prompt injection (R19) is closed in Stage 7, the same stage that first builds the blocks; the controller starts sending them only in Stage 8, so no request ever carries unescaped names. The reply is untrusted: projects are accepted only by equality with a configured name, tags pass `TagText`, suggestions create nothing without a click (Stages 7–9). Agent input (Stage 6) is compared with stored strings only and keeps `MCP.maximumStringLength`; agent access stays read-only (`AgentMeetings` unchanged). Export quoting goes through `yaml(_:inFlow:)` (Stage 5). No secrets are read or stored by any stage.
- **Performance** — One index pass per summary request for the vocabulary (Stage 8) and per popover or Tag menu (Stages 10, 13); the sweep writes the index once (Stage 4) and runs on the store's actor; the filter is in memory (Stage 13). The request grows by about 1,500 tokens typically.
- **Observability** — `Log.meeting` info lines with counts only: `filing: …` (Stage 8), `refile: <n> meetings` (Stage 9), a warning per skipped meeting in a sweep (Stage 4). Stage 8's test asserts no project name or tag reaches the log sink.
- **Compatibility / migration** — Every new key is optional (Stages 1, 3, 4, 5); `Meeting.init`, `IndexEntry.init`, `SearchHit.init`, `PillMenu.Item`, `MeetingActions`, `MeetingCoordinator.Dependencies`, `MeetingsListModel.Dependencies` and `MeetingWindowModel.init` gain only defaulted members, so no existing call site changes. Golden exports and fixtures from earlier versions are asserted unchanged. User-visible state between merges: after Stages 1–5 nothing changes on screen; after Stage 6 agents see the new fields on filed meetings (none exist yet); after Stage 8 summaries start writing filings to `meeting.json` and the index, still invisible; Stage 11 shows them, Stage 12 lets the user list projects, Stages 13–14 make them findable. Each intermediate state is inert and working, so the requirements spread across stages (R5–R8, R11) are not bundled into one stage. The CHANGELOG's `[Unreleased]` entries (Added: projects and tags; Changed: CLI `list` options, MCP `list_meetings` properties) and settling design-language decisions 93 and 94 are `/feature-implement`'s closing work, outside the stage commits.

## Verification

After Stage 15: both full suites and the app build are green; the live summary run filed the Northwind fixture under both prompts; and the acceptance pass in the running app confirmed, against design §3: R1–R4 and R19 (one request, block peeled, data escaped — Stages 7, 8, 15); R5–R9 and R17 (suggestion, hand edits surviving Regenerate, chooser default, test calls untouched — manual pass); R10–R11 (Settings add/rename/delete with an open and a closed meeting); R12–R13 (list filter and Search); R14–R15 (an export's front matter; `meetings list --project/--tag --json`; MCP `list_meetings`); R16 (an older meeting opens and saves unchanged when not filed); R18 (no names in `log stream --predicate 'subsystem == "com.ips.mini-whisper"'` during a summary); R20 (Package.swift unchanged); R21 (light and dark against both accepted mockups).

## Risks and open issues

- **Long controller suites.** `MeetingController.swift` grows in Stages 7–9; each stage's tests live in their own new file so the existing suites stay unchanged. Mitigation: no stage edits an existing controller test file.
- **Exact strings in `SummariserTests`.** The no-request path must produce today's system and user strings exactly. Mitigation: `dataRule(nil)` returns the existing literal; the two exact-string tests stay as they are and guard it.
- **App test concurrency unknown.** App stages are scheduled serially; parallelism is limited to Stage 1 beside Stage 2.
- **Config write failure in tests.** Stage 9 simulates it with a read-only directory; if `ConfigStore` writes elsewhere first, use a path under a file instead of a directory to force the error. Mitigation: pick whichever makes `ConfigStore.update` throw, checked in the red step.
- **Manual checks.** Stages 2 and 11–14 rely on a manual visual pass for R21. Mitigation: each names the mockup anchor and both appearances, and the pass is recorded in the commit message.

## Planning decisions taken

1. Stage order follows the module graph bottom-up (`MWConfig` → `MWMeetings` → `MWAgentAccess`/`MWMeetingPipeline` → app), so every stage builds on merged code and the app never consumes a missing symbol.
2. The design system deltas (Stage 2) land first, beside Stage 1, so the meeting, Settings and list UI stages consume finished components.
3. The controller work is split in two (Stage 8 summary path, Stage 9 hand actions); both touch `MeetingController.swift` and are serial.
4. The minimal app handling of the new `MeetingEvent.filing` case (the `filing` property and its `apply` case) lands in Stage 8 with the case itself, because `MeetingWindowModel.apply` is an exhaustive switch and the app would not compile otherwise.
5. New controller tests go in new files `MeetingControllerFilingTests.swift` and `MeetingControllerFilingActionsTests.swift`, following the per-topic split of the existing controller suites.
6. The CLI and MCP share their matching through a new `MWAgentAccess/MeetingFilter.swift` rather than duplicating it (design: "matched as the CLI does").
7. Filed test meetings are built inline in each new or extended test; `MeetingFixtures` and `SeededMeetings` are not edited, so no existing count or golden output changes.
8. `PillMenu`'s item state becomes host-testable by extracting `static func menu(for:) -> NSMenu` from `popUp`; the rest of the component work is a verified-by-build UI remainder.
9. The chooser's default project travels in `MeetingWindowModel.Chooser`, already built from `Config`, rather than through a new closure.
10. `ProjectsModel` is built like `VocabularyModel` (the `ConfigStore` plus `SettingsModel.refresh(from:)`), and `ProjectRefiler` mirrors People's `scrubOpenMeetings`/`scrubStoredMeetings` pair, the existing sweep precedent.
11. The Settings agents card's command text is updated in Stage 12, which already edits `MeetingsSection.swift`, keeping Stage 6 core-only.
12. Every new defaulted member (listed under Compatibility) is defaulted to keep the 19 `IndexEntry(`, 22 `PillMenu`, 9 `MeetingWindowModel(` and all `Dependencies` construction sites unchanged.
13. Core-only stages verify with `swift test` and `swift build`; the app build joins from Stage 8, the first core change the app must handle (Stages 1, 3–7 change app-visible types additively only).
14. Schedule: only Stage 1 and Stage 2 run in parallel. Stages 4 and 5 were considered as a pair and kept serial because both change widely constructed public initialisers (`IndexEntry`, `SearchHit`), which the shared-signature exclusion rules out; Stage 7 changes the public `SummaryOutcome` and is serial for the same reason; every app stage is serial because concurrent `xcodebuild test` runs were not established as safe.
15. The live summary check is a new opt-in suite modelled on `AnthropicIntegrationTests`, selection-verified without spending; the live run is the user's call in Stage 15.

## Deviations from the design

None — plan matches design v13 exactly.

## Deviations from plan

- **Stage 6** — the private `InMemoryReader` moved out of `MCPServerTests.swift` into a shared `Tests/MWAgentAccessTests/InMemoryReader.swift` (with a `FiledMeetings.reader()` fixture) so the CLI suite reuses it rather than copying it.
- **Stage 8** — two files outside the stage's *Touches*: `Sources/MWTestSupport/FakeSummarizer.swift` gains `waitForCalls(_:)`, the seam the in-flight tests need to know a request was sent; `MeetingControllerRegenerateTests.swift` updates one exact log-line assertion for the design's new content-free info line `filing: the reply has no filing block`. The plan's "no stage edits an existing controller test file" did not foresee that exact-log assertion.
- **Stage 10** — `MeetingWindowModel` caches the tags in use from the first + Tag keystroke until the next `.filing` event, so typing does not reread the index (the plan's "one index pass per popover"). The + Tag rows leave out tags the meeting already carries, which would add nothing. The coordinator's three loops over held sessions share one `sessions` property, and the match and filing actions one generic `action(of:)` helper.
- **Stage 11** — `App/Design/StatusLine.swift`, outside the stage's *Touches*, gains `init(_ text: Text, …)` so the suggestion line can set the suggested name semibold, as the mockup does.
- **Stage 12** — two files outside the stage's *Touches*: `App/Design/DSDialog.swift` gains `confirmTint` for the design's Delete in `color.recording` (an outlined pill with a red label; no destructive variant existed), and `App/Main/MainView.swift` presents the delete dialog, where every Settings dialog is presented. `ProjectRefiler` calls the change hook also after a failed store sweep, since the meetings refiled before the failure changed; it still stops before the config. A single meeting reads "1 meeting becomes unassigned. Its tags stay." and "Couldn't update 1 meeting."
- **Stage 13** — a No project filter alone with no matches (every meeting filed) shows "No meetings match" and Reset filter with no sentence: the design names four sentences and none for that case. `AppDelegate.apply` also reloads the list when the config's project list changes, because a Settings rename or delete writes the config after the change hook's own reload, which would otherwise keep a filter on the old name. On reload a kept project takes its current spelling. Menus check the current choice. The empty result keeps the two filter menus on the count line, which the mockup's shared empty-state drawing leaves out.
- **Stage 14** — `App/Design/Chip.swift`, outside the stage's *Touches*, gains an `AttributedString` initialiser (the `String` one calls it) so a search chip can carry `QueryHighlight`'s marking.

## Execution schedule

Batches run in order; a batch starts only when the previous one has fully landed. Stages inside a *parallel* batch are independent and may be built concurrently; a *serial* batch holds one stage. `/feature-implement` follows this table and demotes any batch it cannot verify to serial.

| Batch | Stages | Mode | Why this mode |
| --- | --- | --- | --- |
| 1 | Stage 1, Stage 2 | parallel | Disjoint files (`Packages/MiniWhisperCore/Sources/MWConfig/*` and `MWConfigTests/*` vs `App/Design/*` and `AppTests/PillMenuTests.swift`); no symbol or string-keyed dependency (Stage 2 uses no config type); no shared registration point (SwiftPM folder discovery vs xcodegen folder sources, no manifest edit); same base state; neither is scaffolding, a shared-signature change (`PillMenu.Item` gains a defaulted field, no call site edited) or a dependency change; no security ordering; no shared test resource (`swift test` in one worktree, `xcodebuild test` in the other, each with its own `.build`/`.dd` and temp directories) |
| 2 | Stage 3 | serial | consumes `ProjectName` from Stage 1 |
| 3 | Stage 4 | serial | consumes `MeetingFiling`; changes the widely constructed `IndexEntry.init` (shared-signature exclusion) |
| 4 | Stage 5 | serial | changes the public `SearchHit.init` (shared-signature exclusion) |
| 5 | Stage 6 | serial | consumes `IndexEntry.project/tags` (Stage 4) and `SearchHit.project/tags` (Stage 5) |
| 6 | Stage 7 | serial | changes the public `SummaryOutcome` (shared-signature exclusion) |
| 7 | Stage 8 | serial | consumes Stage 7's request and reply; adds a `MeetingEvent` case; app tests |
| 8 | Stage 9 | serial | same file as Stage 8 (`MeetingController.swift`) |
| 9 | Stage 10 | serial | consumes the Stage 9 actions; grows `MeetingControlling`; app tests |
| 10 | Stage 11 | serial | consumes Stage 10's model outputs and Stage 2's components; app tests |
| 11 | Stage 12 | serial | consumes `MeetingCoordinator.refile` (Stage 10) and `MeetingStore.refile` (Stage 4); edits `AppDelegate.swift` like Stage 10; app tests |
| 12 | Stage 13 | serial | edits `AppDelegate.swift` like Stage 12; app tests |
| 13 | Stage 14 | serial | app tests cannot run beside another app stage |
| 14 | Stage 15 | serial | acceptance over every earlier stage |

**Critical path:** Stage 1 → Stage 3 → Stage 4 → Stage 5 → Stage 6 → Stage 7 → Stage 8 → Stage 9 → Stage 10 → Stage 11 → Stage 12 → Stage 13 → Stage 14 → Stage 15 (14 of 15 stages).
