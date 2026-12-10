import Foundation
import MWConfig
import MWMeetingPipeline
import MWMeetings
import MWSupport
import MWTestCall

/// What the coordinator and the meeting page need of a meeting. One conformer: `MeetingController`.
@MainActor
protocol MeetingControlling: AnyObject {
    var events: AsyncStream<MeetingEvent> { get }
    var state: MeetingState { get }
    var meeting: Meeting? { get }
    var meetingTime: Double { get }
    var userSpeech: SpeechGate.View { get }
    var lastAudibleSystemAudio: Double? { get }
    func start(mode: MeetingMode, title: String, engine: MeetingEngine?, test: TestCallTag?) async throws
    func stop(summarise: Bool) async
    func keepRecording()
    func stopAfterSilence() async
    func finishTest(_ run: TestCallRun, scenario: TestScenario) async
    func pause() async
    func resume() async
    func rename(speaker: Int, to name: String) async
    func addNote(_ text: String, firstKeystrokeAt time: Double) async
    func open(_ id: UUID) async throws
    func summarise() async
    func edit(segment: UUID, text: String) async
    func reassign(segment: UUID, to speaker: Int) async
    func retitle(_ title: String) async
    func regenerateSummary() async
    func acceptSuggestion(key: String) async
    func dismissSuggestion(key: String) async
    func rejectMatch(key: String) async
    func thatsMe(key: String) async
    func suggestNames() async
    func scrubVoices(people: Set<UUID>?) async
    func setProject(_ name: String?) async
    func addTag(_ text: String) async
    func removeTag(_ tag: String) async
    func acceptProjectSuggestion() async
    func dismissProjectSuggestion() async
    func refile(from old: String, to new: String?) async
}

extension MeetingController: MeetingControlling {}

/// What the meeting page's buttons do.
struct MeetingActions {
    var start: @MainActor () -> Void
    /// The setup page's Start Test Call.
    var startTestCall: @MainActor (TestCallSetup) -> Void
    var cancel: @MainActor () -> Void
    var pauseOrResume: @MainActor () -> Void
    var stop: @MainActor () -> Void
    /// A test call's Skip line.
    var skipLine: @MainActor () -> Void
    var rename: @MainActor (_ speaker: Int, _ name: String) -> Void
    var addNote: @MainActor (MeetingWindowModel.DraftNote) -> Void
    var summarise: @MainActor () -> Void
    var edit: @MainActor (_ segment: UUID, _ text: String) -> Void
    var reassign: @MainActor (_ segment: UUID, _ speaker: Int) -> Void
    /// The header's title field, as typed.
    var retitle: @MainActor (_ draft: String) -> Void
    var export: @MainActor (MeetingExporter.Kind) -> Void
    /// The chooser's engine link and the live naming notice: Settings at its Meetings section.
    var openSettings: @MainActor () -> Void
    /// The finished page's back pill: the page it was opened from.
    var back: @MainActor () -> Void
    var copySummary: @MainActor () -> Void
    var regenerate: @MainActor () -> Void
    var acceptSuggestion: @MainActor (_ key: String) -> Void = { _ in }
    var dismissSuggestion: @MainActor (_ key: String) -> Void = { _ in }
    var rejectMatch: @MainActor (_ key: String) -> Void = { _ in }
    var thatsMe: @MainActor (_ key: String) -> Void = { _ in }
    /// The stopped Transcript tab's Suggest names.
    var suggestNames: @MainActor () -> Void = {}
    /// The project pill's choice; nil clears it.
    var setProject: @MainActor (_ name: String?) -> Void = { _ in }
    var addTag: @MainActor (_ text: String) -> Void = { _ in }
    var removeTag: @MainActor (_ tag: String) -> Void = { _ in }
    /// The suggestion line's Add project.
    var acceptProject: @MainActor () -> Void = {}
    var dismissProject: @MainActor () -> Void = {}
}

/// Meeting mode's entry points (design §5.5): the hotkey and menu open a chooser, Start runs a
/// meeting from it, and a second press stops it. One `MeetingController` per session; one
/// session is on the meeting page at a time, and the others live only as long as they must.
@MainActor
final class MeetingCoordinator {
    struct Dependencies {
        /// `frontApp` is the app that was frontmost before the chooser opened.
        var makeController: @MainActor (_ frontApp: String?) -> any MeetingControlling
        var frontApp: @MainActor () -> String?
        var chooser: @MainActor () -> MeetingWindowModel.Chooser
        /// Shows the meeting page with this session and brings the window forward.
        var present: @MainActor (MeetingWindowModel, MeetingActions) -> Void
        /// Returns to the page the meeting page was opened from; leaving it calls `pageLeft()`.
        var dismiss: @MainActor () -> Void
        var now: () -> Date
        /// The models' clock, for Copy summary's `Copied`.
        var clock: any MWSupport.Clock = SystemClock()
        /// Discards a dictation still running (a toggle waits for its second press, which R19
        /// now routes to the notice), so it neither shares the microphone nor pastes mid-meeting.
        var endDictation: @MainActor () async -> Void
        var openSettings: @MainActor (SettingsModel.Section) -> Void
        /// Asks where to write the stored meeting's Markdown, then writes it (R17).
        var export: @MainActor (MeetingExporter.Kind, UUID) -> Void
        /// Puts Copy summary's three forms on the pasteboard.
        var copy: @MainActor (MeetingWindowModel.CopyPayload) -> Void
        /// A meeting changed state, title or summary: the menu, usage rows and list follow.
        var changed: @MainActor () -> Void
        var silencePrompt: any SilencePrompting
        var testCalls: TestCallDependencies
        var voiceRouteEnabled: @MainActor (MeetingEngine) -> Bool = { _ in false }
        /// Whether the Keychain holds a key for the account.
        var hasKey: @MainActor (KeyAccount) -> Bool = { _ in false }
        /// The configured projects, for each meeting's project menu.
        var projects: @MainActor () -> [MeetingProject] = { [] }
        /// The tags stored meetings carry, most used first, for + Tag.
        var tagsInUse: @MainActor () -> [TagUse] = { [] }
    }

    @MainActor
    private final class Session {
        let controller: any MeetingControlling
        let model: MeetingWindowModel
        let frontApp: String?
        var isStarting = false
        /// The coordinator's `stop()` has not returned: the summary may not have begun yet.
        var isStopping = false
        /// Set once a test call's meeting has started.
        var test: TestCallSession?

        init(controller: any MeetingControlling, model: MeetingWindowModel, frontApp: String?) {
            self.controller = controller
            self.model = model
            self.frontApp = frontApp
        }

        var state: MeetingState { controller.state }

        /// Its summary is being written or names are being suggested: what a stopped session
        /// is kept off screen for.
        var isBusy: Bool {
            if model.isSuggestingNames { return true }
            return switch model.summary {
            case .writing?, .rewriting?: true
            default: false
            }
        }
    }

    private let deps: Dependencies
    /// The chooser, or the meeting it started, until released.
    private var current: Session?
    /// A stored meeting opened from the list or search.
    private var opened: Session?
    /// Stopped sessions kept off screen while they are busy.
    private var finishing: [Session] = []
    /// Which of `current` and `opened` is on the meeting page.
    private var shown: Session?
    /// The session whose silence prompt is showing.
    private weak var promptOwner: Session?

    init(deps: Dependencies) {
        self.deps = deps
    }

    var isActive: Bool { current?.state.isActive ?? false }

    /// The recording pill's meeting: `current` while it is active.
    var liveModel: MeetingWindowModel? {
        guard let current, current.state.isActive else { return nil }
        return current.model
    }

    /// Recording or paused: the states Stop acts on (§5.7 Quit while recording).
    var needsQuitConfirmation: Bool {
        guard let state = current?.state else { return false }
        return Self.isStoppable(state)
    }

    /// The meeting hotkey: a chooser when no meeting is active, Stop while one records or is
    /// paused, nothing while the chooser is open or a start or stop is under way (R1).
    func toggle() async {
        switch current?.state {
        case nil, .stopped?: openChooser()
        case .recording?, .paused?: await stop()
        case .idle?, .starting?, .stopping?: break
        }
    }

    /// *Start Meeting…* and ⌘N: the live page while a meeting is active, else the chooser.
    func openChooser() {
        if let current {
            if current.state.isActive { return show() }
            if current.state == .idle { return present(current) }
            release(current)
        }
        if let opened { release(opened) }
        // Read before the window takes focus; the default title names this app.
        let frontApp = deps.frontApp()
        let session = Session(controller: deps.makeController(frontApp), model: makeModel(), frontApp: frontApp)
        current = session
        forwardEvents(of: session)
        present(session)
        fillTestCallSetup(session.model.setup)
    }

    /// Design §5.5 step 1: this Mac's voices and each scenario's latest WER, read off the main
    /// actor once per chooser.
    private func fillTestCallSetup(_ setup: TestCallSetupModel) {
        let loadVoices = deps.testCalls.loadVoices
        let index = deps.testCalls.index
        let revisions = Dictionary(uniqueKeysWithValues: ScenarioLibrary.all.map { ($0.id, $0.revision) })
        Task { [weak setup] in
            let listing = await loadVoices()
            let wer = await Task.detached {
                TestRunHistory.latestWER(in: (try? index()) ?? [], revisions: revisions)
            }.value
            setup?.showVoices(VoiceCatalog.parse(listing))
            setup?.showLatestWER(wer)
        }
    }

    /// A session's model, whose test-call score reads earlier runs off the main actor (design §5.8).
    private func makeModel() -> MeetingWindowModel {
        let index = deps.testCalls.index
        let read = deps.testCalls.readRecord
        return MeetingWindowModel(
            chooser: deps.chooser(), now: deps.now, clock: deps.clock, voiceRouteEnabled: deps.voiceRouteEnabled,
            loadRuns: { tag in
                await Task.detached {
                    guard let entries = try? index() else { return [] }
                    return TestRunHistory.runs(of: tag, in: entries, load: read)
                }.value
            },
            projects: deps.projects,
            tagsInUse: deps.tagsInUse
        )
    }

    /// The list's or the results' *Open*: a session already holding the meeting, or a new one
    /// once the stored meeting has loaded. A load that throws changes nothing.
    func open(_ id: UUID) async throws {
        if let session = session(holding: id) {
            if finishing.contains(where: { $0 === session }) {
                if let opened, opened !== session { release(opened) }
                finishing.removeAll { $0 === session }
                opened = session
            }
            return present(session)
        }
        let session = Session(controller: deps.makeController(nil), model: makeModel(), frontApp: nil)
        forwardEvents(of: session)
        try await session.controller.open(id)
        if let meeting = session.controller.meeting { session.model.show(meeting) }
        if let opened { release(opened) }
        if let current, current.state == .idle, !current.isStarting { drop(current) }
        opened = session
        present(session)
    }

    /// A session holds the meeting: it is recording, on the page, or its summary is being written.
    func isOpen(_ id: UUID) -> Bool {
        session(holding: id) != nil
    }

    /// Every meeting a session holds, which Tag older meetings must not write.
    var heldMeetingIDs: Set<UUID> {
        Set(sessions.compactMap { $0.controller.meeting?.id })
    }

    /// The list's rename of a meeting a session holds goes through its controller, whose next
    /// save would otherwise put the old title back. False when no session holds it.
    func retitle(_ id: UUID, to title: String) async -> Bool {
        guard let session = session(holding: id) else { return false }
        if let title = session.model.commitTitle(title) { await session.controller.retitle(title) }
        return true
    }

    /// Forget (design v8 §5 People actions): every session holding a meeting scrubs it through its
    /// controller, whose next save would otherwise put the voices back. Returns those meetings'
    /// ids, which the scrub of the stored meetings skips.
    func scrubVoices(people: Set<UUID>?) async -> Set<UUID> {
        var held = Set<UUID>()
        for session in sessions {
            guard let id = session.controller.meeting?.id else { continue }
            held.insert(id)
            await session.controller.scrubVoices(people: people)
        }
        return held
    }

    /// A project renamed or deleted in Settings (design §5 Control flow, Rename step 1): every
    /// session holding a meeting refiles it through its controller, whose next save would
    /// otherwise put the old name back. Returns those meetings' ids, which the store's sweep skips.
    func refile(from old: String, to new: String?) async -> Set<UUID> {
        var held = Set<UUID>()
        for session in sessions {
            guard let id = session.controller.meeting?.id else { continue }
            held.insert(id)
            await session.controller.refile(from: old, to: new)
        }
        return held
    }

    private func session(holding id: UUID) -> Session? {
        sessions.first { $0.controller.meeting?.id == id }
    }

    /// Current, opened and finishing: every session that may hold a meeting.
    private var sessions: [Session] {
        [current, opened].compactMap { $0 } + finishing
    }

    /// *Show Meeting…* and the recording pill.
    func show() {
        guard let current, current.state.isActive else { return }
        present(current)
    }

    /// Suggest names needs the Anthropic key, which may have changed while the page was away
    /// (design v9 R25).
    func refreshKeyPresence() {
        if let shown { readKey(for: shown) }
    }

    private func readKey(for session: Session) {
        session.model.anthropicKeyPresent = deps.hasKey(.anthropic)
    }

    /// The window stopped showing the meeting page.
    func pageLeft() {
        guard let session = shown else { return }
        shown = nil
        leave(session)
    }

    /// The page's Start button.
    func start() async {
        guard let session = current, session.model.canStart else { return }
        let title = MeetingTitle.default(app: session.frontApp, date: deps.now())
        let started = await begin(session) {
            try await $0.start(mode: session.model.mode, title: title, engine: nil, test: nil)
        }
        // R7: a new name is created only now that the meeting has started.
        if started, let project = session.model.chooserProject { await session.controller.setProject(project) }
    }

    /// The setup page's Start Test Call (design §5.5 steps 2–3): a remote meeting on the chosen
    /// engine, tagged with the scenario, whose script plays once it records.
    func startTestCall(_ setup: TestCallSetup) async {
        guard let session = current, session.state == .idle, !session.isStarting else { return }
        var random = SystemRandomNumberGenerator()
        let scenario = ScenarioLibrary.pick(setup.choice, using: &random)
        guard case .ready(let casting) = VoiceCatalog(voices: setup.voices).cast(scenario) else {
            return session.model.showError(TestCallSetup.voicesUnavailable)
        }
        let tag = TestCallTag(scenarioID: scenario.id, revision: scenario.revision, scenarioTitle: scenario.title)
        let started = await begin(session) {
            try await $0.start(mode: .remote, title: "Test call · \(scenario.title)", engine: setup.engine, test: tag)
        }
        guard started else { return }
        let test = TestCallSession(
            controller: session.controller, scenario: scenario, casting: casting, engine: setup.engine,
            overlap: setup.overlap, deps: deps.testCalls
        )
        session.test = test
        session.model.attach(test.pane)
        test.start()
    }

    /// Starts `session`'s meeting once, after any dictation has ended. False when it did not
    /// start; the page shows why.
    @discardableResult
    private func begin(
        _ session: Session, _ start: @MainActor (any MeetingControlling) async throws -> Void
    ) async -> Bool {
        guard session.state == .idle, !session.isStarting else { return false }
        session.isStarting = true
        defer { session.isStarting = false }
        await deps.endDictation()
        do {
            try await start(session.controller)
        } catch {
            session.model.showError(AnyError(error).description)
            return false
        }
        if let meeting = session.controller.meeting { session.model.show(meeting) }
        return true
    }

    /// `summarise: false` is the quit path; the summary can be asked for later. A test call
    /// stops through its session, which scores it (design §5.5 Stop, Quit). Never presents (R4).
    func stop(summarise: Bool = true) async {
        guard let session = current else { return }
        await stop(session) { session in
            if let test = session.test {
                await test.finish(summarise: summarise)
            } else {
                await session.controller.stop(summarise: summarise)
            }
        }
    }

    /// Design v7 R4: the silence prompt ran out. A test call has none; its conductor stops it.
    private func stopAfterSilence() async {
        guard let session = current, session.test == nil else { return }
        await stop(session) { await $0.controller.stopAfterSilence() }
    }

    /// A stop the coordinator did not track would drop a session stopped off the page before
    /// its summary began (design v7 §6), so every stop runs through here.
    private func stop(_ session: Session, using call: @MainActor (Session) async -> Void) async {
        guard Self.isStoppable(session.state) else { return }
        session.isStopping = true
        await call(session)
        session.isStopping = false
        // Stopped off the page with nothing under way, as at quit.
        settle(session)
    }

    private static func isStoppable(_ state: MeetingState) -> Bool {
        if case .paused = state { return true }
        return state == .recording
    }

    // MARK: - Session lifetime

    /// Shows `session`; the session shown before leaves the page.
    private func present(_ session: Session) {
        if let previous = shown, previous !== session {
            shown = nil
            leave(previous)
        }
        shown = session
        readKey(for: session)
        deps.present(session.model, actions(for: session))
    }

    /// The page-left rule: a chooser goes unless its start is under way, a live meeting stays
    /// current, a stopped one is released.
    private func leave(_ session: Session) {
        switch session.state {
        case .idle where !session.isStarting: drop(session)
        case .stopped: release(session)
        default: break
        }
    }

    /// A stopped session leaves its slot, and is kept off screen while it is busy or its Stop has
    /// not returned (`.summary(.writing)` follows `.state(.stopped)`). A naming request still
    /// running would otherwise race a reopened copy of the meeting on `meeting.json`.
    private func release(_ session: Session) {
        drop(session)
        if session.isBusy || session.isStopping { finishing.append(session) }
    }

    private func drop(_ session: Session) {
        if current === session { current = nil }
        if opened === session { opened = nil }
        if shown === session { shown = nil }
        finishing.removeAll { $0 === session }
    }

    private func stopped(_ session: Session) {
        if current === session, shown !== session { release(session) }
    }

    /// A finishing session goes once nothing keeps it.
    private func settle(_ session: Session) {
        if finishing.contains(where: { $0 === session }), !session.isBusy { drop(session) }
    }

    private func actions(for session: Session) -> MeetingActions {
        MeetingActions(
            start: { [weak self] in Task { await self?.start() } },
            startTestCall: { [weak self] setup in Task { await self?.startTestCall(setup) } },
            cancel: deps.dismiss,
            pauseOrResume: { [weak session] in
                guard let controller = session?.controller else { return }
                Task {
                    if case .paused = controller.state {
                        await controller.resume()
                    } else {
                        await controller.pause()
                    }
                }
            },
            stop: { [weak self] in Task { await self?.stop() } },
            skipLine: { [weak session] in session?.test?.skip() },
            rename: { [weak session] speaker, name in
                guard let controller = session?.controller else { return }
                Task { await controller.rename(speaker: speaker, to: name) }
            },
            addNote: { [weak session] note in
                guard let controller = session?.controller else { return }
                Task { await controller.addNote(note.text, firstKeystrokeAt: note.time) }
            },
            summarise: { [weak session] in
                guard let controller = session?.controller else { return }
                Task { await controller.summarise() }
            },
            edit: { [weak session] segment, text in
                guard let controller = session?.controller else { return }
                Task { await controller.edit(segment: segment, text: text) }
            },
            reassign: { [weak session] segment, speaker in
                guard let controller = session?.controller else { return }
                Task { await controller.reassign(segment: segment, to: speaker) }
            },
            retitle: { [weak self, weak session] draft in
                guard let session, let title = session.model.commitTitle(draft) else { return }
                Task {
                    await session.controller.retitle(title)
                    self?.deps.changed()
                }
            },
            export: { [weak self, weak session] kind in
                guard let id = session?.controller.meeting?.id else { return }
                self?.deps.export(kind, id)
            },
            openSettings: { [openSettings = deps.openSettings] in openSettings(.meetings) },
            back: deps.dismiss,
            copySummary: { [weak session, copy = deps.copy] in
                guard let model = session?.model, let payload = model.copyPayload else { return }
                copy(payload)
                model.didCopySummary()
            },
            regenerate: { [weak session] in
                guard let controller = session?.controller else { return }
                Task { await controller.regenerateSummary() }
            },
            acceptSuggestion: Self.action(of: session) { await $0.acceptSuggestion(key: $1) },
            dismissSuggestion: Self.action(of: session) { await $0.dismissSuggestion(key: $1) },
            rejectMatch: Self.action(of: session) { await $0.rejectMatch(key: $1) },
            thatsMe: Self.action(of: session) { await $0.thatsMe(key: $1) },
            suggestNames: { [weak session] in
                guard let session else { return }
                session.model.suggestNamesRequested()
                let controller = session.controller
                Task { await controller.suggestNames() }
            },
            setProject: Self.action(of: session) { await $0.setProject($1) },
            addTag: Self.action(of: session) { await $0.addTag($1) },
            removeTag: Self.action(of: session) { await $0.removeTag($1) },
            acceptProject: { [weak session] in
                guard let controller = session?.controller else { return }
                Task { await controller.acceptProjectSuggestion() }
            },
            dismissProject: { [weak session] in
                guard let controller = session?.controller else { return }
                Task { await controller.dismissProjectSuggestion() }
            }
        )
    }

    /// A page action with one argument (a match's provider key, a project, a tag), for the
    /// session's controller while it lives.
    private static func action<Value>(
        of session: Session, _ call: @escaping @MainActor (any MeetingControlling, Value) async -> Void
    ) -> @MainActor (Value) -> Void {
        { [weak session] value in
            guard let controller = session?.controller else { return }
            Task { await call(controller, value) }
        }
    }

    /// The controller's events finish when it is released, which ends this task.
    private func forwardEvents(of session: Session) {
        let events = session.controller.events
        Task { [weak self, weak session] in
            for await event in events {
                guard let session else { return }
                session.model.apply(event)
                switch event {
                case .state(let state):
                    if state == .paused(.sleep) { session.test?.macSlept() }
                    // A backstop for its own prompt only: a stored meeting opening emits `.stopped`.
                    if state != .recording, self?.promptOwner === session { self?.hidePrompt() }
                    if state == .stopped {
                        // The header's end time, duration and engine cost.
                        if let meeting = session.controller.meeting { session.model.show(meeting) }
                        self?.readKey(for: session)
                        self?.stopped(session)
                    }
                    self?.deps.changed()
                case .summary, .naming(.finished):
                    self?.settle(session)
                    // The list and the usage totals take the summary's or the naming cost.
                    self?.deps.changed()
                case .filing:
                    // A hand edit reaches the list's filter and Search at once.
                    self?.deps.changed()
                case .silence(let prompt):
                    self?.silence(prompt, of: session)
                default:
                    break
                }
            }
        }
    }

    // MARK: - Silence prompt

    private func silence(_ prompt: SilencePrompt, of session: Session) {
        switch prompt {
        case .open(let minutes, let secondsLeft):
            promptOwner = session
            deps.silencePrompt.show(
                meetingTitle: session.model.title, minutes: minutes, secondsLeft: secondsLeft,
                keep: { [weak session] in session?.controller.keepRecording() },
                stop: { [weak self] in Task { await self?.stop() } }
            )
        case .closed:
            hidePrompt()
        case .expired:
            hidePrompt()
            Task { [weak self] in await self?.stopAfterSilence() }
        }
    }

    private func hidePrompt() {
        promptOwner = nil
        deps.silencePrompt.hide()
    }
}
