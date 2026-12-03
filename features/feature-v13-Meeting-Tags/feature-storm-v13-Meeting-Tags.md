# Meeting Tags — Brainstorm v13

**Status:** Draft
**Date:** 2026-12-03

## 1. Summary

Meetings today can be found only by date or by text search; nothing says what a meeting was about or which piece of work it belongs to. This feature gives every meeting at most one **project** and a few free-form **tags**, written by the summariser in the same request that already writes the summary and the title. The project is picked from a list the user manages in Settings › Meetings, where each project is a name and an optional one-line hint; when none fits, the meeting stays unassigned and the model may suggest a new project that one click adds. Project and tags show on the finished meeting, can be corrected by hand, and become a way to find meetings: a filter on the Meetings list, a match in Search, fields in exported Markdown and in the read-only agent access. It is for the app's single user, and it is feasible now because the summariser already appends code-owned rules to the user's prompt and reads a structured line back out of the reply.

## 2. Goals

- A meeting summarised from this version on carries a project (or none) and tags without the user doing anything, at the cost of no extra request.
- The project is always one from the user's list or absent; the model never writes a project that is not on the list.
- The tag vocabulary stays consistent: an existing tag is reused where it fits, so near-duplicates do not accumulate.
- A wrong or missing project or tag is fixed on the summary screen in a few clicks, and the fix outlives Regenerate.
- The user can list the meetings of one project or one tag from the Meetings page, find them from Search, and an agent can do the same through the CLI or MCP server.
- A user with a customised summary prompt gets tags without touching the prompt.

## 3. Scope (in / out)

- **In scope:**
  - The summariser assigns at most one project from the existing list, plus free-form tags, in the summary request. The tagging instruction is built in and appended to whatever the prompt file says.
  - Reuse-first vocabulary: the request carries the tags already in use; the model prefers them and adds a new tag only when none fits.
  - Projects: a name and an optional one-line hint, both sent to the summariser.
  - Suggested new project: when no project fits, the model may propose a name; the summary screen offers it with a one-click add that creates the project and assigns the meeting. Nothing is created without the click.
  - Summary screen: shows the project and tags; change or clear the project, add and remove tags, type a new project. Works on any finished meeting, including one with no summary. Hand edits survive Regenerate.
  - Settings › Meetings: the project list — add, edit hint, rename (the new name follows onto every meeting that has it), delete (those meetings become unassigned).
  - Meetings list: filter by project and by tag.
  - Search page: matches tags and project names.
  - Exports: transcript and summary Markdown carry project and tags in their YAML front matter.
  - Agent access: the CLI and MCP meeting list include project and tags and can be narrowed by either. Read-only.
- **Out of scope / deferred:**
  - More than one project per meeting.
  - A managed tag list in Settings (rename, merge or delete a tag across meetings). A tag no meeting carries drops out of the vocabulary on its own.
  - "Tag existing meetings": a bulk action for meetings recorded before this version. They are tagged by hand or by Regenerate.
  - Meeting time per project on the Timeline page.
  - Tags on dictations in History.
  - Tagging test calls.
  - Agents assigning or changing projects and tags.
  - Project memory (the previous meeting's Next Steps fed to the summariser).
  - Projects as the organising unit: sidebar entries, a page per project, a digest across meetings, a prompt or vocabulary per project.
  - Assignment rules that set the project from the app and attendees without the model.
  - Live project folders mirrored to disk; a question box answered across meetings.

## 4. High-level technical direction

- One summary request per meeting stays one request: no second call, no new API key, no new line in billing. Project and tags come back in the reply the summariser already parses.
- The built-in rule must hold with any user-edited prompt file, as the title rule does today.
- A meeting with no summary (no Anthropic key, quit before the summary, nothing transcribed) gets no automatic project or tags; hand edits still work.
- Project names, hints and the tag vocabulary are sent to Anthropic with the transcript. They are content, not secrets, but the design must keep them inside the request's data boundary so they cannot act as instructions.
- The project list lives in the app's existing configuration under `~/.config/mini-whisper/`; a meeting's project and tags live with the meeting. Meeting files written before this version stay valid, and a meeting with neither is written as before.
- `MiniWhisperCore` stays dependency-free and its module dependencies keep flowing downwards; no new third-party dependency.
- Agent access stays read-only.
- The UI follows the design language in `DESIGN.md`; the finished page's chip row and the Settings › Meetings add/remove list are the existing patterns nearest to what is needed.
- "Tag" already names the test-call marker in code (`TestCallTag`, the `TEST` chip); the new concept needs names that do not collide.

## 5. Alternatives considered

- **A fixed tag list managed like projects** — rejected because nothing is tagged until the list is written and every new topic needs a manual addition.
- **Free invention per meeting, with no knowledge of earlier tags** — rejected because near-duplicates ("budget", "budgets", "budgeting") make the tag filter unreliable.
- **Tagging instruction inside the editable prompt file** — rejected because a prompt customised before this version would produce no tags until the user edited it or restored the default; tunable wording was not worth that.
- **Model-owned, read-only project and tags** — rejected because the only correction would be Regenerate, which rewrites the whole summary and bills a full request.

## 6. Risks

- **Silent wrong assignment.** The model picks a plausible but wrong project and the user does not notice; the project filter then returns the wrong set. Impact: trust in the filter erodes. The hint and hand correction mitigate it; the design should make the assigned project easy to see at a glance.
- **Vocabulary drift despite reuse-first.** A bad early tag is shown to the model on every later request and keeps being reused. With no managed tag list, cleaning it up means removing it meeting by meeting. Impact: tedious cleanup for long-time users.
- **Untagged back catalogue.** Without a bulk action, filters cover only new meetings at first. Impact: the feature looks half-empty on day one for a user with many stored meetings.
- **Reply format fragility.** A customised prompt, or a model that ignores the built-in rule, yields a reply with no usable project or tags, or leaks the structured line into the summary text. Impact: missing tags or a blemished summary.
- **Growing request.** A long tag vocabulary and many project hints lengthen every summary request. Impact: small cost growth per summary and, at an extreme, pressure on the transcript limit.
- **Hint content.** Users may write people's names or client details into hints; these now leave the machine with every summary request. Impact: none beyond what the transcript already sends, but it should be said where the hint is edited.

## 7. Open questions for design

- How the reply carries project, tags and a suggested project, and how they are peeled off so none of it reaches the summary text (the title line is the precedent).
- What "survives Regenerate" means per field: whether a hand-set project is fixed, and whether Regenerate may add tags beside hand-added ones or re-add a tag the user removed.
- How the user's `project:xyz` notation appears: as a distinct project chip in the UI, and as a separate field or a namespaced tag in exports and agent output. (User wrote it as a `project:xyz` tag, but didn't commit to that as the stored or displayed form.)
- The cap on tags per meeting, their shape (case, length, single word or phrase) and their language when the transcript is not in English.
- Where the project list and the per-meeting fields are stored, and how a rename reaches every meeting safely, including one open in a window.
- How the Meetings list filter looks and behaves: one control or two, whether "No project" is a filter value, and whether list rows show the project.
- How the suggested project is presented and dismissed, and whether a dismissal is remembered.
- How tag and project matches appear in Search results, which today show transcript, note and summary excerpts.
- The filter arguments for `mini-whisper meetings list` and the MCP list tool, and the JSON shape of the new fields.
- Whether the tag vocabulary sent to the model is bounded (most used, most recent) once it grows.
- The names for the new concept in code, given `TestCallTag`.
