# Meeting Tags — Design v13

**Status:** Draft
**Date:** 2026-12-03
**Storm:** [feature-storm-v13-Meeting-Tags.md](./feature-storm-v13-Meeting-Tags.md)

## 1. Summary

Every meeting gets at most one **project** and a few **tags**. The summariser writes both in the request that already writes the summary and the title: the project is one from a list the user keeps in Settings › Meetings, or none; the tags are short English labels that reuse the ones already in use. When no listed project fits, the model may suggest a new one that a click adds. The user can also pick the project before or during a meeting, and correct project and tags on the finished page; hand edits outlive Regenerate. Project and tags then become a way to find meetings: a filter on the Meetings list, a match in Search, fields in exported Markdown and in the read-only CLI and MCP access. It is for the app's single user.

## 2. Goals and non-goals

- **Goals:**
  - A summarised meeting carries a project (or none) and tags with no user action and no extra request.
  - The stored project is always a name from the user's list at the time it was set, or absent.
  - Tags stay consistent: an existing tag is reused where it fits.
  - A wrong or missing project or tag is fixed in a few clicks, and the fix survives Regenerate.
  - Meetings can be listed by project and by tag in the app, found in Search, and listed by an agent.
  - A customised summary prompt needs no change.
- **Non-goals:**
  - More than one project per meeting; a managed tag list (rename, merge, delete across meetings); bulk tagging of the back catalogue; project time on the Timeline; tags on dictations; tagging test calls; agents writing projects or tags; project memory; projects as pages or sidebar entries; rule-based assignment. All deferred by the storm (§3).
  - A switch to turn tagging off. The cost is about $0.003 a summary and the rows hide nothing.
  - A "No project" filter for the CLI and MCP list. Agents filter by a named project or tag only.

## 3. Requirements

1. **R1** A summary request for a meeting that is not a test call returns the summary, the title, a project and tags in one request. No second request is made.
2. **R2** A project in the reply is stored only when it equals, ignoring case, a name in the list that request carried and that is still configured when the reply is adopted. Anything else is no project.
3. **R3** The summariser writes at most 5 tags. A tag is lowercase, one to three words, at most 30 characters, in English whatever the transcript's language. The request carries the 150 most used tags; the rule tells the model to reuse them first.
4. **R4** The filing rule is code-owned and appended to any prompt file. The reply's filing block never appears in the stored summary text, wherever in the reply it sits.
5. **R5** When no listed project fits, including an empty list, the reply may name a new project. It is offered on the finished page. Add creates the project and assigns the meeting; Dismiss is remembered on that meeting, and that name is never offered there again. Nothing is created without the click.
6. **R6** A project chosen by hand (chooser, live page, finished page, accepted suggestion) or cleared by hand on a started meeting is fixed: later summary requests carry no project list and no project rule, and never change it.
7. **R7** The chooser preselects the default project when one is set and still listed; otherwise it is empty and the summary chooses. A new name typed in the chooser is created at Start, never on Cancel.
8. **R8** On a finished meeting that is not a test call, with or without a summary, the user can change, clear or create the project and add or remove tags, up to 12 tags in total. On a recording or paused meeting only the project can be set.
9. **R9** Regenerate keeps a hand-set or hand-cleared project, keeps hand-added tags, never re-adds a hand-removed tag, and replaces the model's other tags.
10. **R10** Settings › Meetings lists projects: name (1–60 characters, unique ignoring case) and an optional one-line hint (up to 200 characters), up to 100 projects, shown sorted ignoring case. The user can add, edit the hint, rename, delete, and mark one as the default or clear the default. A rename to an existing name is refused with "A project with this name exists".
11. **R11** A rename follows onto every stored and open meeting that carries the old name and onto the default. A delete, confirmed in a dialog that states how many meetings are affected, unassigns those meetings and clears the default if it was that project.
12. **R12** The Meetings list filters by one project (or "No project") and one tag, combined with AND. The count line shows "N of M meetings" while filtered. A filter with no matches shows an empty state with Reset. The filter is not kept across launches. "No project" excludes test calls.
13. **R13** Search finds a query, ignoring case, in project names and tags as well as titles, transcripts, notes and summaries, and shows which project or tags matched.
14. **R14** Exported transcript and summary Markdown carry `project:` and `tags:` in the YAML front matter when set.
15. **R15** `mini-whisper meetings list` accepts `--project <name>` and `--tag <tag>`; its `--json` rows and the MCP `list_meetings` rows carry `project` and `tags` when set; `list_meetings` accepts optional `project` and `tag`. Agent access stays read-only.
16. **R16** Meeting files, the index and the config written before this version load unchanged. A meeting with no project, tags, suggestion or hand edits is written exactly as before.
17. **R17** A test call is never filed: no filing request, no filing UI, no project or tags stored.
18. **R18** Project names, hints and tags never appear in a log; logs carry counts. The Projects card says that names, hints and tags in use are sent to Anthropic.
19. **R19** Project names, hints and the tag vocabulary enter the request only as escaped data inside tagged blocks that the data rule names.
20. **R20** `MiniWhisperCore` stays dependency-free and module dependencies keep flowing downwards.
21. **R21** The UI is as the accepted mockups show and follows `DESIGN.md`.

## 4. Background and context

- **Storm:** [feature-storm-v13-Meeting-Tags.md](./feature-storm-v13-Meeting-Tags.md). Its §7 questions were closed in this design's interview; the answers are the requirements above.
- **Summariser:** `Packages/MiniWhisperCore/Sources/MWMeetingPipeline/Summariser.swift`. One request; the system prompt is the prompt file plus the code-owned `subjectRule` (:22) and `dataRule` (:28), joined at :56. `split(_:)` (:73) peels the reply's leading `# ` line as the subject. `userMessage` (:99) builds `Speakers:`, `<notes>` and `<transcript>` with `MeetingTextEscaping.escaped(_:closing:)`. `SummaryOutcome.ready(Summary, subject:)` (:8). The model is `claude-sonnet-5-5` at $2.00 / $10.00 per million tokens (`MWUsage/Pricing.swift:27`).
- **Controller:** `MWMeetingPipeline/MeetingController.swift`. `summarise()` (:1169) and `regenerateSummary()` (:1188) both go through `requestSummary(of:)` (:1223), which builds the `Summariser`, and `adopt(_:subject:wait:)` (:1246), which stores the summary, renames the meeting, emits `.title` and saves. The controller already holds a `ConfigStore` and writes to it (:198). `scrubVoices(people:)` (:706) is the precedent for a sweep that reaches a held meeting.
- **Events:** `MeetingEvent` (`MWMeetingPipeline/MeetingEvent.swift:78`). Its one exhaustive consumer is `MeetingWindowModel.apply` (`App/Meeting/MeetingWindowModel.swift:767`). `MeetingCoordinator` (`App/Meeting/MeetingCoordinator.swift:520`) switches on `.state`, `.summary`, `.naming(.finished)` and `.silence` with a `default`, and calls `deps.changed()` on the first three; that hook is what reloads the Meetings list and invalidates Search (`App/AppDelegate.swift:539`).
- **Model:** `Meeting` (`MWMeetings/MeetingModel.swift:284`) uses synthesized `Codable`, so a nil optional is left out of the file; later fields (`test`, `titleByUser`, `timing`) were added that way. `IndexEntry` (:393) is one row of `index.json`, built in `MeetingStore.entry(for:)` (`MWMeetings/MeetingStore.swift:247`); `updateIndexEntry` (:198) rewrites the index on every `update(_:)` (:57).
- **Config:** `MWConfig/Config.swift`: `validated()` (:166), `Key` (:211), `Key.all` (:264), tolerant decoding of newer keys, unknown keys kept. `ConfigStore.update(_:)` (`MWConfig/ConfigStore.swift:64`) validates and writes. `Profile` already names the per-app cleanup profile, and `TestCallTag` the test-call marker, so the new types avoid `Profile` and a bare `Tag`.
- **Agent access:** `App/AgentCommand.swift:38` hands `MeetingsCLI` and `MCPServer` an `AgentMeetings(MeetingStore)` only. Neither has the config, and `ConfigStore.load()` writes defaults when the file is missing or corrupt. This is why a meeting stores its project **by name**: exports, the index, search and agents then need no config.
- **Search:** `MWMeetings/MeetingSearch.swift`: `SearchHit { meetingID, snippets }` (:22), a title-only match has no snippets (:46). `App/Search/SearchPage.swift:34` draws the meeting row; `QueryHighlight` marks matches.
- **Export:** `MeetingMarkdown.frontMatter` (`MWMeetings/MeetingMarkdown.swift:127`), `yaml(_:inFlow:)` (:216).
- **UI:** finished page head `App/Meeting/FinishedPage.swift:63`; live header `App/Meeting/LivePage.swift:61`; chooser `App/Meeting/ChooserPage.swift:20`; `MeetingActions` `App/Meeting/MeetingCoordinator.swift:43`; `MeetingControlling` (:10) with stub conformers in `AppTests/MeetingCoordinatorTests.swift:34` and `AppTests/TestCallSessionTests.swift:73`; Meetings list `App/Meetings/MeetingsPage.swift`, `MeetingsListModel.swift` (`days` :101, `footer` :115, `meta(of:)` :248); Settings `App/Settings/MeetingsSection.swift` (`summaryPrompt` :184, `aliasList` :260).
- **Reconciliation with the mockup round:** the accepted mockups added no capability. One reading was fixed while drafting: the live page and the finished page show "No project" both before any choice and after a hand clear. The menu's check mark tells them apart (R6): no item is checked until the user chooses.

## 5. Design

### Architecture / components

New and changed units, each testable alone. Core first.

| Unit | Module | Responsibility | Depends on |
|---|---|---|---|
| `ProjectName` (new) | MWConfig | `sanitised(_:) -> String?` (control characters and newlines to spaces, runs of whitespace collapsed, trimmed, cut to 60, nil when empty) and `same(_:_:)` (equal ignoring case). | — |
| `MeetingProject` (new) | MWConfig | `{ name: String, hint: String }`, Codable as `{"name","hint"}`; hint single-line, cut to 200. | `ProjectName` |
| `Config` project list (changed) | MWConfig | `meetingProjects`, `meetingDefaultProject`, and mutating `addProject`, `renameProject`, `setProjectHint`, `removeProject`, `setDefaultProject`, each returning a `ProjectListError?` (`.empty`, `.duplicate`, `.full`, `.missing`). `validated()` enforces the same rules on a hand-edited file. | `MeetingProject` |
| `TagText` (new) | MWMeetings | `sanitised(_:) -> String?`: lowercased, one leading `#` dropped, only letters, digits, spaces and `- + # . / &` kept, whitespace collapsed; nil when empty, over 30 characters or over three words. | — |
| `MeetingFiling` (new) | MWMeetings | The filing state of one meeting and its rules: `setProject(_:)`, `clearProject()`, `addTag(_:)`, `removeTag(_:)`, `adopt(project:tags:suggestion:)`, `acceptSuggestion()`, `dismissSuggestion()`, `refile(from:to:)`, `isEmpty`. Pure value type. | `TagText`, `ProjectName` |
| `FilingVocabulary` (new) | MWMeetings | `tags(in: [IndexEntry], limit:) -> [TagUse]` (`tag`, `count`): tags of non-test entries by use count, then latest use, then name. | — |
| `MeetingStore.refile` (new method) | MWMeetings | Renames or clears a project across stored meetings, writing the index once. | `MeetingFiling` |
| `MeetingSearch` (changed) | MWMeetings | Also matches project and tags; `SearchHit` gains `project`, `tags`. | — |
| `MeetingMarkdown` (changed) | MWMeetings | Front matter gains `project:` and `tags:`. | — |
| `FilingPrompt` (new) | MWMeetingPipeline | From a `FilingRequest` builds the rule text, the user-message blocks and the data rule's clause. | `MeetingTextEscaping` |
| `FilingReply` (new) | MWMeetingPipeline | `peel(_ reply:) -> (text: String, filing: FilingReply?)` removes the `<filing>` block and parses it; `resolved(for request:, current projects:, declined:)` validates it into `(project, tags, suggestion)`. | `TagText`, `ProjectName` |
| `Summariser` (changed) | MWMeetingPipeline | Takes an optional `FilingRequest`, appends the rule and blocks, peels the reply. | `FilingPrompt`, `FilingReply` |
| `MeetingController` (changed) | MWMeetingPipeline | Builds the request, adopts the reply, exposes the filing actions, emits `.filing`. | all above |
| `MeetingsCLI`, `MCPServer` (changed) | MWAgentAccess | `--project`, `--tag`; `project`, `tag` properties; search lines. | `IndexEntry` |

App target:

| Unit | File | Responsibility |
|---|---|---|
| `Chip` `.add` kind | `App/Design/Chip.swift` | Dashed-border chip with a leading plus. |
| `PillMenu` states | `App/Design/PillMenu.swift` | `.plain` (today), `.set` (tinted), `.empty` (dashed), optional leading symbol; `Item` gains `checked`, drawn as the menu item's on state. |
| `EntryPopover` (new) | `App/Design/EntryPopover.swift` | A field over a short list of rows, anchored to a control: used for New project… and + Tag. Takes the draft binding, the rows and `commit`. |
| `ProjectPill` (new) | `App/Meeting/ProjectPill.swift` | The project control: a `PillMenu` of the projects, No project, New project…; shared by chooser, live header and finished page. Inputs: current name, whether it is the user's choice, project names; outputs: `choose(String?)`, `create(String)`. |
| `FilingRow` (new) | `App/Meeting/FilingRow.swift` | `ProjectPill`, tag chips, the Add chip and the suggestion line of the finished page. |
| `MeetingWindowModel` (changed) | `App/Meeting/MeetingWindowModel.swift` | Holds `filing` and `chooserProject`; applies `.filing`; reads the project list and the tags in use through two new closures. |
| `MeetingCoordinator` (changed) | `App/Meeting/MeetingCoordinator.swift` | New `MeetingActions` closures (`setProject`, `addTag`, `removeTag`, `acceptProject`, `dismissProject`, each defaulted like `suggestNames`); sets the chooser's project after Start; `refile(from:to:)` over held sessions; calls `deps.changed()` on `.filing`. `Dependencies` gains `projects: @MainActor () -> [MeetingProject]` (the app delegate's config cache) and `tagsInUse: @MainActor () -> [TagUse]` (`FilingVocabulary` over `MeetingStore.index()`), handed to each window model. |
| `ProjectRefiler` (new) | `App/Meeting/ProjectRefiler.swift` | Rename and delete end to end: held sessions, the store, then the config. |
| `ProjectsModel`, `ProjectsCard` (new) | `App/Settings/ProjectsModel.swift`, `ProjectsCard.swift` | The Settings card and its state. |
| `MeetingsListModel`, `MeetingsPage` (changed) | `App/Meetings/` | Filter state, choices, count line, empty state, project in the row's meta. `Dependencies` gains `projects: @MainActor () -> [String]`, the configured names. |
| `SearchModel`, `SearchPage` (changed) | `App/Search/` | Matched project and tags on a meeting hit. |

Module dependencies are unchanged: MWMeetings already depends on MWConfig, MWMeetingPipeline on both, MWAgentAccess on MWMeetings. `Package.swift` needs no new target; new test files join the existing test targets.

### Data model

**`meeting.json`** gains one optional key, `filing`. `Meeting.filing: MeetingFiling?` is left out of `Meeting.init`, as `utcOffsetSeconds` is (:311), so its callers stay as they are. The controller writes it through `Meeting.updateFiling(_:)`, which stores nil when the result `isEmpty`, so an unfiled meeting is written as before (R16). `Meeting.schema` stays 1.

`MeetingFiling` has a custom `Codable` that leaves out nil, false and empty values:

| Key | Type | Meaning |
|---|---|---|
| `project` | String? | The assigned project's name. |
| `projectByUser` | Bool | The user set or cleared the project; the summariser leaves it alone. |
| `suggestedProject` | String? | The model's suggestion, shown until Add or Dismiss. |
| `declinedProjects` | [String] | Suggestions dismissed on this meeting; the latest 20. |
| `tags` | [String] | The tags shown, in order: the model's in reply order, then the user's. At most 12. |
| `tagsAdded` | [String] | The subset of `tags` the user added. |
| `tagsRemoved` | [String] | Tags the user removed; the latest 50. Never re-added by a summary. |

Rules, all in `MeetingFiling`:

- `setProject(name)`: `project = name`, `projectByUser = true`, `suggestedProject = nil`.
- `clearProject()`: `project = nil`, `projectByUser = true`, `suggestedProject = nil`.
- `addTag(tag)`: no-op when present or at 12; appends to `tags` and `tagsAdded`, removes it from `tagsRemoved`. Returns whether it was added.
- `removeTag(tag)`: removes from `tags` and `tagsAdded`, appends to `tagsRemoved`.
- `adopt(project:tags:suggestion:)`: unless `projectByUser`, `project` and `suggestedProject` take the given values. `tags` becomes the given tags without those in `tagsRemoved`, cut to 5, followed by `tagsAdded` not already present, cut to 12.
- `acceptSuggestion()`: `setProject(suggestedProject)`. `dismissSuggestion()`: moves it to `declinedProjects`.
- `refile(from:to:)`: when `project` is `from` ignoring case: a rename sets the new name and keeps `projectByUser`; a delete (`to == nil`) sets `project = nil` and `projectByUser = false`, so a later summary may file the meeting again. Returns whether anything changed.

**`index.json`**: `IndexEntry` gains `project: String?` and `tags: [String]?` (nil when empty), with `= nil` defaults in its `init` so its 19 call sites compile unchanged. `MeetingStore.entry(for:)` (:247) fills them from `meeting.filing`. Synthesized `Codable` leaves nil out, and decoding an older index yields nil.

**`config.json`** gains two keys, added to `Key` and `Key.all`, decoded tolerantly (a malformed value falls back to the default) and encoded always for the list, `encodeIfPresent` for the default:

| Key | Type | Default |
|---|---|---|
| `meeting_projects` | `[{"name": String, "hint": String}]` | `[]` |
| `meeting_default_project` | String, absent when none | absent |

`validated()`: names through `ProjectName.sanitised`, entries with no name dropped, later duplicates (ignoring case) dropped, list cut to 100, hints made single-line and cut to 200, the default cleared unless it names a listed project (and rewritten to that project's spelling).

Lifetimes: a project lives until deleted in Settings. A tag has no record of its own; it exists while a meeting carries it. Deleting a meeting removes its filing with it.

### Interfaces

**Summary request.** `Summariser.run(_ meeting: LoadedMeeting, filing: FilingRequest? = nil)`. `FilingRequest { projects: [MeetingProject]?, vocabulary: [String] }`; `projects == nil` means the project is fixed by hand. With a request:

- System prompt: `[prompt, subjectRule, FilingPrompt.rule(request), dataRule(request)]` joined by blank lines. `dataRule` becomes a function that also names the blocks actually sent.
- The rule, in full when `projects` is a non-empty list:

  ```
  After the title line write this block, as plain lines and not in a code block, then the write-up:
  <filing>
  project: <one name from the list between <projects> and </projects>, copied exactly, or none>
  tags: <up to five tags, separated by commas>
  new project: <only when no listed project fits and the meeting belongs to a continuing piece of work: a short name for it; otherwise none>
  </filing>
  Tags name the meeting's topics, not its people or its date. Write them in lowercase English, one to three words each, whatever the transcript's language. Reuse a tag from the list between <tags> and </tags> wherever one fits; write a new one only when none does. Write the block even where the instructions above ask for another format.
  ```

  With an empty list the `project:` line is left out and the `new project:` line reads "only when the meeting belongs to a continuing piece of work". With `projects == nil` the block has the `tags:` line only.
- User message: after the `Speakers:` line, `<projects>` with one `- name: hint` line per project (name alone without a hint), then `<tags>` with the vocabulary comma-separated. Both pass through `MeetingTextEscaping.escaped(_:closing:)` with their own tag name. An empty block is left out.
- Reply: `FilingReply.peel` runs on the whole reply before `split(_:)`. It removes the first `<filing>`…`</filing>` block (tag names matched ignoring case) and the blank lines it leaves. A block with no closing tag ends before the first line that is not one of the three keys. Keys are matched ignoring case; unknown lines inside the block are dropped. No block yields `filing: nil` and the reply unchanged.
- `SummaryOutcome.ready(Summary, subject: String?, filing: FilingReply?)`. Call sites: `Summariser.run`, `MeetingController.requestSummary` (:1233) and its private `SummaryAttempt.ready`, which carries the reply on to `adopt`, and `SummariserTests`.

**`FilingReply.resolved`** returns `(project: String?, tags: [String], suggestion: String?)`:

- `project`: the reply's value matched with `ProjectName.same` against the request's list, then against the currently configured list; the configured spelling is returned. A listed name wins over the word `none`. No match, an empty value or `none` is nil.
- `tags`: split on commas, each through `TagText.sanitised`, invalid ones dropped, duplicates dropped, cut to 5.
- `suggestion`: only when `project` is nil and the request carried a project list. Through `ProjectName.sanitised`; `none` or empty is nil. If it equals a configured project it becomes the `project` instead. If it is in the meeting's `declinedProjects` it is dropped.

**Controller** (`MeetingController`, and `MeetingControlling` plus its two test stubs):

```swift
func setProject(_ name: String?) async      // recording, paused or stopped; nil clears
func addTag(_ text: String) async           // stopped only
func removeTag(_ tag: String) async         // stopped only
func acceptProjectSuggestion() async        // stopped only
func dismissProjectSuggestion() async       // stopped only
func refile(from old: String, to new: String?) async   // any state; a Settings sweep
```

All are no-ops without a meeting or on a test call. Each mutates `meeting.filing`, emits `.filing(MeetingFiling)` and saves through `saveMeeting()` (:1301). `setProject` with a name not in the config adds it first with `configStore.update { $0.addProject(name:hint: "") }`; a `.full` result or a write error emits `.error` and leaves the meeting as it was. `acceptProjectSuggestion` does the same. `start(mode:title:engine:test:)` is unchanged: the coordinator calls `setProject` right after a successful Start.

`MeetingEvent` gains `case filing(MeetingFiling)`, emitted when a stored meeting opens (with the other opening events, `MeetingController.swift:1133`), after each action above, and in `adopt` before `.summary(.ready)`. `MeetingWindowModel.apply` handles it, and the coordinator's switch (:520) gains a `.filing` case that calls `deps.changed()`, so a hand edit reaches the Meetings list and Search at once.

**Store.** `MeetingStore.refile(project old: String, to new: String?, skipping held: Set<UUID>) throws -> Int`: for each index entry whose project is `old` ignoring case and whose id is not held, load `meeting.json`, apply `MeetingFiling.refile`, write it, and update the entry in memory; then write the index once. A meeting that fails to load or write is skipped and counted; after the index write the method throws `RefileError(failed:)` when the count is not zero. Returns the number changed.

**Search.** `SearchHit` gains `project: String?` (the meeting's project when it contains the query) and `tags: [String]?` (its tags that contain the query), both nil when nothing matched and so absent from JSON. A meeting is a hit when it has snippets, or its title, project or a tag matches.

**Export.** `frontMatter` writes, after `app:` and before the per-export fields, `project: <yaml(name)>` when set and `tags: [a, b]` as a flow list through `yaml(_:inFlow: true)` when not empty.

**CLI.** `mini-whisper meetings list [--project <name>] [--tag <tag>] [--json]`. The options may come in either order before `--json`; a missing value or an unknown option is a usage error (exit 2). `--project` matches ignoring case, `--tag` after lowercasing; no match prints nothing and exits 0. Text lines are unchanged. `--json` rows are `IndexEntry` and so carry `project` and `tags` when set. `search` text output gains one line per match, before that meeting's snippet lines: `<id>  -  project  <name>` and `<id>  -  tag  <tag>`; the title line is printed, as today, only for a hit with no snippets whose title contains the query. The usage text is updated.

**MCP.** `list_meetings` gains optional string properties `project` and `tag` (each `maxLength: MCP.maximumStringLength`), matched as the CLI does; its description names project and tags. `search_meetings`' description names projects and tags; its hits carry the new fields.

**UI: meeting pages.** As [Filing row](./mockups/mockup-v13-meeting-filing-options.html#filing-row) shows ([artifact](https://claude.ai/artifact/MHJVuVfm6wd2HrGhV9iBmN#filing-row)).

- *Finished page.* One `FilingRow` between the chip row and the tabs (`FinishedPage.swift:63`), in a `FlowLayout`: the `ProjectPill`, a gap, the tags as Plain chips with a remove mark, then a dashed "+ Tag" Add chip, hidden at 12 tags. Not drawn for a test call.
- *Project pill.* A `PillMenu` with a leading folder symbol. Assigned: Set state, the project's name. Unassigned: Empty state, "No project". Menu: the configured projects sorted ignoring case, a divider, "No project", "New project…". The assigned project is checked; "No project" is checked only after a hand clear. "New project…" opens an `EntryPopover` with a 60-character field and one row, Create "<typed>"; Return creates and assigns. Typing an existing name assigns that project.
- *Suggestion.* An Info `StatusLine` under the row: "The summary suggests a new project: **<name>**" with a pill button "Add project" and a quiet "Dismiss".
- *+ Tag.* Opens an `EntryPopover`: a field, then up to 6 tags in use that contain the typed text, each with its meeting count, then Add "<typed>". Return adds the highlighted row. Text that `TagText` refuses adds nothing and shows "One to three words, up to 30 characters" under the field in `color.warn`.
- *Live header.* The same `ProjectPill` after the capture chip (`LivePage.swift:61`), while recording or paused. No tags.
- *Chooser.* A line above the Start row (`ChooserPage.swift:20`): the label "Project", the `ProjectPill`, and, while the preselected default is still the choice, "Your default. Clear it and the summary chooses." in `type.meta`. "No project" here means no choice, so the summary chooses. A new name typed here is held in `MeetingWindowModel.chooserProject` and created at Start. Test Call… ignores it.

**UI: Meetings list.** As [Menu pills](./mockups/mockup-v13-list-filter-options.html#menu-pills) shows ([artifact](https://claude.ai/artifact/X1LoLW6gPM143YNEZabk76#menu-pills)).

- Two `PillMenu`s at the trailing edge of the count line: "Project: All" and "Tag: All". Project items: All, the union of configured projects and project names found in the index, sorted ignoring case, a divider, No project. Tag items: All, then the 40 most used tags in alphabetical order, plus the tag currently set when it is not among them.
- A set menu takes the Set state and reads "Project: <name>" or "Tag: <tag>"; a "Reset" link follows them. The count line reads "N of M meetings" and drops the audio size while filtered.
- Rows: the project leads the meta line in `color.accent`, medium weight, then " · " and today's meta. No tags on rows.
- No matches: "No meetings match", a sentence naming the filter ("Nothing is filed under <project> with the tag <tag>.", "Nothing is filed under <project>.", "No meetings without a project have the tag <tag>.", or "No meetings have the tag <tag>."), and a "Reset filter" pill.
- On every reload a filter value that no longer exists (a renamed or deleted project, a tag no meeting carries) falls back to All.

**UI: Search.** A meeting row (`SearchPage.swift:34`) shows, under the title and above the snippets, Plain chips: the matched project with a folder symbol, then the matched tags, each with the query marked by `QueryHighlight`.

**UI: Settings › Meetings.** A "Projects" `Card` after the summary prompt card, as the mockup's lower section shows.

- Description: "The summary files each meeting under one of these, or suggests a new one. A hint tells it what belongs there."
- A bordered list in the `aliasList` pattern (:260), one row per project: name in `type.body` medium, the hint under it in `type.meta` ("No hint" in `color.text.tertiary` without one), a Flag chip "Default" on the default. Hover or focus shows quiet pills: "Make default" (or "Clear default"), "Edit", "Delete".
- Edit turns the row into a name field and a hint field with Cancel and a filled Save; Return saves, Escape cancels. A name in use shows "A project with this name exists" under the fields in `color.recording`, the name field outlined in the same colour, and nothing is saved.
- Last row: fields "Add a project" and "Hint for the summary (optional)" and an "Add" pill; the same duplicate error applies. At 100 projects the row is replaced by "Up to 100 projects." in `type.meta`.
- Footnote: "Project names, hints and the tags in use are sent to Anthropic with each summary request. New meetings start on the default project; without one, the summary chooses."
- Delete opens a `DSDialog`: title "Delete “<name>”?", body "<N> meetings become unassigned. Their tags stay." (or "No meetings are filed under it."), buttons Cancel and Delete in `color.recording`.
- While a rename or delete runs, the row's controls are disabled. A failure shows a Warning `StatusLine` in the card: "Couldn't update <n> meetings. Try again."

**Departures from the mockups:**

- New project… and + Tag open in a system popover, which draws its own arrow and material around the DS-styled field and rows; the mockup drew a flat menu card. The app's `PillMenu` is an AppKit menu (`App/Design/PillMenu.swift:31`) and cannot host a text field.
- The "Default" marker is a Flag chip (`color.sidebar` fill), the recorded badge variant; the mockup tinted it with `color.accent.soft`, which no chip variant has. The Active chip is the green capture dot and does not fit.
- Chips in search rows and the list are the standard 22px Chip; the mockup drew them at 20px.

### Design language

`../../DESIGN.md` is the design language; its specimen is `../../design/specimen.html` ([artifact](https://claude.ai/artifact/WwtdFm3B6EEUxCKMZ3b4PB)). Everything above uses recorded tokens and components (Chip, Pill menu, Pill button, Status line, Settings card, Dialog, List row, Rounded field). Two deltas were recorded for this feature:

- Decision 93, `pending v13`: Chip gains an Add variant: a dashed `color.line` border, a `color.text.secondary` label and a leading plus, which opens an inline field.
- Decision 94, `pending v13`: Pill menu gains a Set state (`color.accent.soft` fill, `color.accent` label, no border) for a menu holding a choice, an Empty state (dashed `color.line` border, `color.text.secondary` label) and an optional leading SF Symbol.

The one recorded drift (`App/TestCall/ScorePane.swift:233`) does not touch these surfaces. The hosted specimen was not republished in this run: its artifact belongs to another profile's account. The local file is current.

### Cross-project contract

Not applicable — single project.

### Control flow

**Summary (first or Regenerate).**
1. `requestSummary(of:)` builds the request. Test call: no `FilingRequest`. Otherwise `projects` is nil when `meeting.filing?.projectByUser == true`, else `configStore.load().meetingProjects`; `vocabulary` is `FilingVocabulary.tags(in: deps.store.index(), limit: 150)` (an unreadable index yields none).
2. `Summariser.run` sends one request and returns `.ready(summary, subject:, filing:)`.
3. `adopt` stores the summary and title as today. With a `FilingReply`, it resolves it against the request, the current config and the meeting's `declinedProjects`, calls `MeetingFiling.adopt`, and emits `.filing`. Without one (no block, or a test call) the filing is left as it is. Then it saves and emits `.summary(.ready)`.

**Hand edit on a meeting.** Page → `MeetingActions` closure → coordinator → controller action → `.filing` event → model → view. The save updates `meeting.json` and the index entry; the coordinator's new `.filing` case calls `deps.changed()`, which reloads the Meetings list and invalidates Search (`App/AppDelegate.swift:539`).

**Start with a chooser project.** `MeetingCoordinator.start()` (:300) starts the meeting; when Start succeeded and `chooserProject` is set, it calls `controller.setProject(name)`, which creates the project if it is new and marks the choice as the user's.

**Rename in Settings.** `ProjectsModel` checks the name (empty, duplicate) and calls `ProjectRefiler.rename(old, new)`:
1. `MeetingCoordinator.refile(from:to:)` runs `controller.refile` on every held session (current, opened, finishing) and returns their ids.
2. `MeetingStore.refile(project:to:skipping:)` sweeps the rest.
3. `configStore.update` renames the project and the default.
4. `ProjectRefiler` calls the same change hook, which reloads the list and invalidates Search.
A throw in step 2 stops before step 3; the project keeps its old name and the user can retry. **Delete** runs the same steps with `to: nil` and `removeProject` in step 3. Editing only the hint, or the default, is step 3 alone.

**Filter.** `MeetingsListModel.filter` (`project: .all | .none | .named(String)`, `tag: String?`) narrows `entries` in memory before `days` groups them.

### Failure and edge cases

- **No filing block in the reply** (a prompt that overrides the rule, a refusal to follow it): the summary is stored as today and the filing is unchanged. One info log line with no content.
- **Block inside a code fence:** the block is still peeled; the empty fence stays in the summary text. The rule asks for plain lines.
- **Reply names a project not in the list:** no project (R2). **Reply's new project equals a listed one:** that project is assigned.
- **Project renamed or deleted while a summary request is in flight:** the reply's old name fails the current-config check and the meeting stays unassigned; Regenerate files it.
- **User sets the project while a request is in flight:** `adopt` sees `projectByUser` and keeps it; tags still merge.
- **Summary fails, is declined or is empty:** filing unchanged.
- **Meeting with no summary:** hand edits work; nothing is automatic.
- **Project list full (100):** creating from a meeting or accepting a suggestion emits `.error("Up to 100 projects. Remove one in Settings › Meetings.")`; the meeting is unchanged and the suggestion stays.
- **Config write fails** while creating a project: `.error` with the reason; the meeting is unchanged.
- **Sweep fails for some meetings:** the index is written for those done, the config is not changed, Settings shows the warning. A partly renamed project's meetings stay findable: the list filter's choices include names found in the index.
- **A project named "None":** it can be assigned by hand and by the model (a listed name wins over the word); the model says "no project" for such a list with an empty value.
- **Hand-edited config** with duplicates or long values: `validated()` repairs it on load.
- **A meeting whose project is no longer configured** (config restored from a backup, hand edit): the name still shows on the meeting and in the filter; the pill's menu lists it checked, above the divider, so it can be changed.
- **Older index without the new keys:** every entry reads as unfiled, which is true.
- **Filter value disappears** (rename, delete, last meeting with a tag deleted): that part of the filter resets to All on reload.
- **Tag popover text over the limits:** nothing added, hint line shown. **Thirteenth tag:** the Add chip is hidden; `addTag` is a no-op.

### Security

- **Prompt injection.** Project names and hints are the user's text; tags may originate from a transcript through an earlier summary. All enter the request only inside `<projects>` and `<tags>`, escaped so they cannot close their block, and the data rule tells the model to treat both as content (R19). A tag is at most 30 characters of a restricted alphabet, which leaves no room for an instruction.
- **Reply as input.** The reply is untrusted. A project is accepted only by equality with a configured name; tags pass `TagText`; a suggestion passes `ProjectName` and creates nothing until the user clicks. Only the first block is read and its values are length-bound.
- **Agent input.** `--project`, `--tag` and the MCP properties are compared with stored strings and never reach a path, a shell or a format string. MCP strings keep the existing `maxLength`.
- **Export.** Names and tags go through `yaml(_:inFlow:)`, which quotes indicators and control characters.
- **Privacy.** Names, hints and tags leave the machine in the summary request only, to the provider that already receives the transcript; the Projects card says so (R18). Logs carry counts: `filing: project set|none, tags <n>, suggestion yes|no`, `refile: <n> meetings`. Search text and CLI operands stay out of the log as today.
- **Secrets.** None added. No key, token or credential is read, stored or logged by this feature.

### Performance

- **Request size.** Typical: ten projects with hints and 150 tags add about 1,500 input tokens, about $0.003 a summary. Worst case (100 projects with 200-character hints, 150 thirty-character tags) adds about 8,000 tokens, about $0.016. The reply grows by about 40 tokens. The 600,000-character transcript limit and `max_tokens` are unchanged.
- **Vocabulary.** One pass over the index per summary request and per opening of the + Tag popover or Tag menu; the index is a single file already read for the list.
- **Filter.** In memory over the loaded index entries.
- **Search.** Two more string comparisons per loaded meeting.
- **Sweep.** One `meeting.json` read and write per affected meeting and one index write, on the store's actor, off the main actor. The index is written once, not per meeting.
- **Index growth.** At most a 60-character name and twelve 30-character tags per entry.

### Observability

`Log.meeting` info lines with counts only, as listed under Security; a warning when a sweep skips a meeting (the id and the error, as `scan()` does at :241); the existing `summary failed` warning is unchanged. Nothing is alertable: this is a desktop app with no telemetry.

### Compatibility / migration

No migration step. All new keys are optional: `filing` in `meeting.json`, `project` and `tags` in `index.json`, `meeting_projects` and `meeting_default_project` in `config.json`. Files from earlier versions load as unfiled. An earlier app version ignores the new keys when reading; Sparkle never downgrades, so it does not rewrite them. `SearchHit` and `IndexEntry` JSON only gain optional keys, so existing agents keep parsing. The CLI's text output for `list` is unchanged. The default prompt file is unchanged: the rule lives in code.

### Testing strategy

Swift Testing; core suites under `Packages/MiniWhisperCore/Tests/<Module>Tests/`, app suites under `AppTests/`. No real sleeps; nothing here is timed.

- `ProjectNameTests`, `ConfigProjectsTests` (MWConfigTests): sanitising, `same`, each list operation and its errors, `validated()` on duplicates, overlong values, a default that is not listed, round trip with the keys absent and present, unknown keys kept.
- `TagTextTests`, `MeetingFilingTests`, `FilingVocabularyTests` (MWMeetingsTests): every sanitiser rule; each `MeetingFiling` rule including Regenerate merges (R9), caps, `refile` for rename and delete; `Codable` leaving out empties and decoding a file without the key; vocabulary order, limit and test-call exclusion.
- `MeetingStoreTests`: `entry(for:)` carries project and tags; a meeting with an empty filing encodes byte-for-byte as before (R16); `refile` renames, clears, skips held ids, writes the index once, throws after a partial failure with the index still consistent.
- `MeetingSearchTests`, `MeetingMarkdownTests`: project and tag hits with and without snippets; front matter with quoting cases, and absent fields.
- `FilingPromptTests`, `FilingReplyTests`, `SummariserTests` (MWMeetingPipelineTests): the three rule shapes; block escaping; peel with the block before the title, after it, mid-reply, unterminated, absent, with unknown lines and mixed-case keys; `resolved` for a listed name, an unlisted name, a deleted project, `none`, a project named "None", a suggestion equal to a listed project, a declined suggestion, bad tags; the system prompt order with a customised prompt (R4); no filing for a nil request.
- `MeetingControllerTests`: request shape for a hand-fixed project and for a test call (R6, R17); adopt for first summary and Regenerate; each action per state; creating a project on `setProject` and on accept; the full-list error; `refile`; `.filing` events in order.
- `MeetingsCLITests`, `MCPServerTests`, `AgentMeetingsTests`: option parsing and usage errors, filters, JSON fields, search lines, tool schema.
- App: `MeetingWindowModelTests` (apply `.filing`, chooser default, suggestions list), `MeetingCoordinatorTests` (project set after Start, not on Cancel or Test Call, `refile` over held sessions, `changed` on `.filing`; both stub controllers gain the new methods), `ProjectRefilerTests` (order of the three steps, stop on a store error), `ProjectsModelTests` (add, edit, duplicate error, default, delete count, failure line), `MeetingsListModelTests` (filter combinations, No project excluding test calls, count line, empty messages, reset on vanished values, choices), `SearchModelTests` (matched fields on a hit).
- Acceptance: R1–R20 map to the suites above; R21 is checked against the two accepted mockups in a manual pass in light and dark, with an integration run (`MW_INTEGRATION=1`) of one real summary against the default and a customised prompt.

## 6. Alternatives considered

- **Store the project by id on the meeting** — rejected: the CLI, MCP server and exports get only the meeting store, so every reader would need the config to show a name, and a missing config would hide every project.
- **A second request for filing** — rejected: it doubles the transcript's input cost and adds a billing line for a few dozen output tokens.
- **Structured output or a tool call instead of a text block** — rejected: it changes `AnthropicClient.summarise` and the reply shape for every summary, where the title line already proves a peeled text line works with any prompt.
- **A `project:` argument on `start(mode:title:engine:test:)`** — rejected: it changes a protocol method and every caller for what one `setProject` call after Start does.
- **Matched project and tags as `SearchSnippet`s** — rejected: a snippet has a time and counts against the two-snippet limit; a tag is neither.
- **The project as a namespaced tag** — rejected by the user in the interview: a project is its own field everywhere.
- **Chooser preselecting the only project when there is exactly one** — rejected with the user: with first-summary suggestions it would file every later meeting under the first project.
- **A tag vocabulary kept in the config** — rejected: it would need its own upkeep; the index already holds every tag in use.
- **Mockup B, Title eyebrow** ([option](./mockups/mockup-v13-meeting-filing-options.html#title-eyebrow)) — not chosen: tags less visible, removal needs a hover.
- **Mockup C, Labelled rows** ([option](./mockups/mockup-v13-meeting-filing-options.html#labelled-rows)) — not chosen: most height above the summary, reads as a form.
- **Mockup B, Project rail** ([option](./mockups/mockup-v13-list-filter-options.html#project-rail)) — not chosen: wraps past about six projects and adds a permanent band.
- **Mockup C, Row chips** ([option](./mockups/mockup-v13-list-filter-options.html#row-chips)) — not chosen: every row a line taller.

## 7. Risks and issues

- **Reply format fragility** (medium likelihood, low impact). A customised prompt or the model may skip or misplace the block. Mitigation: the peel accepts the block anywhere and unterminated; a missing block changes nothing; the integration run covers a customised prompt.
- **Silent wrong assignment** (medium, medium). Mitigation: the project is the most prominent element of the filing row and leads each list row; hints steer the model; a hand fix is two clicks and sticks.
- **Vocabulary drift** (medium, low). A poor early tag keeps being reused and can only be removed meeting by meeting. Accepted for this version; a managed tag list is deferred.
- **Untagged back catalogue** (certain, low). Earlier meetings are unfiled until edited or regenerated. Accepted; "No project" makes them listable.
- **Tag menu cap** (low, low). The Tag menu lists 40 tags; rarer ones are reached through Search, which matches tags.
- **Partial sweep** (low, low). Covered under Failure and edge cases; retry completes it.
- **System popover chrome** (certain, low). The two entry popovers do not look exactly like the mockup's menu card. Listed as a departure.
- **Second-order injection through tags** (low, low). Mitigated by the tag alphabet, the length limit and the data rule.
- **Hint content** (medium, low). Hints may hold client names; they go where the transcript already goes, and the card says so.
- **Stale hosted specimen** (certain, low). The specimen artifact is owned by another profile; republish it from there when convenient. `DESIGN.md` and the local specimen are current.

## 8. Open questions

None — all decisions closed.

## 9. Rollout plan

No feature flag and no migration: the feature is additive and inert until a summary runs or the user adds a project. It ships in the next beta (`X.Y.ZbN`) and then the release, through the existing tag-driven workflow. The CHANGELOG gets entries under `[Unreleased]` (Added: projects and tags; Changed: CLI `list` options, MCP `list_meetings` properties). The Settings agents card's command text and the CLI usage string are updated with the code. Rollback is shipping the next build without the feature: the stored keys are optional and ignored by code that does not know them. `/feature-implement` settles design-language decisions 93 and 94 when the build is done. The website (`../mini-whisper.web`) is updated at release.
