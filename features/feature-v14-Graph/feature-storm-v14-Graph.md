# Graph — Brainstorm v14

**Status:** Draft
**Date:** 2026-12-10

## 1. Summary

Mini Whisper gains a Graph page after Timeline that shows what its user talks about and with whom: a word cloud of the most-used words, and a graph of the leading people and topics joined by the meetings they share. Clicking a node re-centres the graph on it and lists the meetings behind its links. A range switch narrows the page to recent work, a "Rising and fading" list shows what is gaining or losing ground, and the same graph is offered read-only to the user's AI assistant. It is for the app's single user and is built on the Mac from kept meetings, with no request to any service. It is feasible now because v8 links speakers to remembered people and v13 files every new meeting under a project and tags; a one-off "Tag older meetings" action brings the earlier meetings into the graph. The word cloud designed for Timeline in v11 moves here before it is built.

## 2. Goals

- A Graph row sits after Timeline in the sidebar and opens a page holding a word cloud and a graph of leading people and topics.
- The cloud shows the top N words of kept meetings, N chosen with a stepper on the page and remembered, and a clicked word opens Search for it.
- The graph can show people, topics or both (default both); clicking a node shows that node, its direct links and the meetings behind them, and a listed meeting opens with Back returning to Graph.
- One range switch (All time, Last 12 months, Last 90 days) changes the cloud, the graph and the Rising and fading list together.
- After the user runs Tag older meetings, meetings summarised before 0.9.0b8 carry a project and tags and appear under topics.
- The user's AI assistant can read people, topics and their links through the CLI and the MCP server, and can change nothing.
- The main window starts on Graph once there is a graph to show, and on Meetings until then.

## 3. Scope (in / out)

- **In scope:**
  - **Page and navigation.** A Graph row after Timeline with ⌘4; a page under a display-serif title like the others.
  - **Word cloud.** On Graph only. Timeline's planned Words panel (v11 panel 9, plan Stages 23, 24 and 26) is withdrawn from v11 and built here. v11's rules stand: nouns with a fallback, people's names dropped, kept meetings only, counts removed when a meeting is deleted. A stepper sets N. A word opens Search.
  - **Graph.** Nodes are named people and topics. People are remembered or named speakers, the set v11's People panel uses. Topics are v13's projects and tags. A link is the meetings two nodes share. Only the leading nodes are drawn. A People / Topics / Both switch, default Both.
  - **Drill-down.** A clicked node becomes the centre with its direct links, beside a list of the meetings behind them. A meeting opens its page; Back returns to Graph.
  - **Range switch.** All time, Last 12 months, Last 90 days, followed by the cloud, the graph and the movers.
  - **Rising and fading.** A short list of the people and topics whose share of meetings grew or shrank most in the range against the period before it.
  - **Tag older meetings.** A one-off action the user starts: one model request per meeting summarised before 0.9.0b8, with the estimated cost shown before it runs.
  - **Agent access.** A read-only graph command and MCP tool returning people, topics and links.
  - **Opening page.** The main window starts on Graph when the graph has data, otherwise on Meetings.
  - **Motion.** Nodes and links animate when the graph settles and re-centres, recorded as a design-language exception that honours Reduce Motion.
- **Out of scope / deferred:**
  - A word cloud on the Timeline page.
  - Summary headings or frequent cloud words as topic nodes.
  - A node for the user, and nodes for unnamed speakers.
  - Dictated text in the word cloud.
  - Links labelled by the model ("Dana owns Budget").
  - A line on meeting pages showing what was last discussed with the people present.
  - A distinct darker graph panel with glow and gradients.
  - Jumping from a node to a filtered Meetings list, and a people filter on that list.
  - Editing from the graph: renaming or merging people, projects or tags.
  - A setting for the opening page.

## 4. High-level technical direction

- **Local and free.** The cloud, the graph and the movers are computed on the Mac from kept meetings. Only Tag older meetings sends requests, and only when the user starts it.
- **No new dependency.** Sparkle stays the only third-party runtime dependency and `MiniWhisperCore` stays dependency-free. The graph is laid out and drawn with Apple frameworks or by hand.
- **Platform.** macOS 14, arm64, Swift 6 with complete strict concurrency. Non-UI rules live in the core package under Swift Testing; any duration is tested on a virtual clock.
- **Numbers-only record.** No name or word enters the statistics record. People, topics and words are derived from kept meetings, so deleting a meeting or forgetting a person removes them. The per-meeting word counts v11 designed remain the one cache of words.
- **Counting rules.** v11's rules apply: test calls and recordings under a minute are left out.
- **Filing rules.** Tag older meetings writes through v13's filing rules, so a hand-set project or a removed tag is respected. Its spend is recorded as usage with its purpose, and every cost shown is an estimate.
- **Agent access stays read-only**, and the graph it returns holds what the page shows, nothing more.
- **Design language.** Every colour, size and type style comes from `DS`; no shadows inside a window. The Word cloud component recorded as pending v11 becomes v14's. Graph motion and any new component are recorded in DESIGN.md.
- **App state.** N, the range and the People / Topics / Both choice belong in `config.json`.
- **Release.** 0.9.0 is held until v11 (People and Quality) and v14 are both complete; v14 ships in the 0.9.0 betas. v11's design and plan need amending for the withdrawn Words panel.
- **Public repository.** No name, word or figure from a real Mac appears in docs, mockups or fixtures.

## 5. Alternatives considered

- **Word cloud on both pages, or on Timeline only** — rejected because one cloud built once is enough and Graph is where words, people and topics belong together.
- **Topics from summary headings or frequent words** — rejected because headings rarely repeat between meetings and words are uncurated; projects and tags are consistent and correctable, and Tag older meetings covers the back catalogue.
- **Links with meaning, written by the model** — rejected because it adds requests and cost beyond one per meeting and puts model-written claims about people on screen.
- **Graph always the opening page, or a setting for it** — rejected in favour of opening on Graph only once it has data, so a new user never starts on an empty page and Settings gains no row.

## 6. Risks

- **Thin graph.** Until Tag older meetings is run, topics cover only meetings since early December, and a user who never runs it sees a people-only graph. Impact: the page looks half-built.
- **Attribution quality.** People nodes are only as good as speaker separation and naming, still in beta. Impact: a wrong name shows as a confident node, and now reaches the agent too.
- **Wrong filing.** A project or tag the model chose wrongly becomes a wrong link. Impact: the graph misleads until the meeting is corrected by hand.
- **Unreadable graph.** Many people and tags with many shared meetings make a tangle. Impact: the page fails its purpose unless the cut to leading nodes and the focus view are right.
- **Opening on a heavier page.** The window now starts on a page that reads every kept meeting. Impact: a slow first paint is felt on every open, not only by users who visit the page.
- **Backfill cost and partial runs.** Tag older meetings bills one request per meeting and may be interrupted. Impact: surprise spend, or a catalogue tagged in part.
- **Private words and names on screen.** The page that now opens first shows names and words from private meetings. Impact: exposure when the screen is shared.
- **Release held longer.** 0.9.0 now waits for v14 as well as v11. Impact: release users stay on 0.8.2 longer.
- **Motion out of place.** A second motion exception beside static pages may look foreign. Impact: the design language loosens.

## 7. Open questions for design

- The graph's form: layout, node and link styling for people, projects and tags, how link strength shows, and how many leading nodes are drawn. (User: elegant and futuristic within the design language; decide at the mockup.)
- What animates, for how long, whether it replays on every open, and the Reduce Motion form.
- The page's arrangement: cloud, graph, movers, the range switch, the People / Topics / Both switch and the N stepper, and whether the page keeps the 736 px column or the graph uses the full width.
- The focus view: where the meeting list sits, how the user returns to the whole graph, and whether a second click walks to a neighbour.
- The threshold at which the graph "has data", for the opening page and the empty state, and what the page shows below it.
- When the opening-page rule applies: every time the window opens, or only the first time after launch.
- How the cloud and graph stay fast enough for the opening page: what is cached beyond the word counts, given names never enter the statistics record.
- The stepper's steps for N and the minimum number of terms before the cloud shows.
- Whether the cloud still marks summary-topic words in the accent, now that topics in the graph are projects and tags.
- How a person is identified across meetings (remembered person, alias, folded name), reusing v11's `PeopleStats` rules where they fit.
- Whether link strength counts meetings or time, and whether a project and its tags link to each other.
- The movers' rule: the comparison period for each range, what All time compares against, the minimum count to list, and how many are listed.
- Tag older meetings: where the action lives, which meetings qualify (summarised with no filing; meetings with no summary), the request it sends, how cost is estimated, progress, cancel and resume.
- The agent command and MCP tool: arguments (range, a focus node), the JSON shape, and whether words and movers are included.
- How v11's design and plan are amended for the withdrawn Words panel, and which of Stages 23, 24 and 26 v14 takes as they are.
- The sidebar symbol for Graph and the back pill's label from a meeting opened there.
