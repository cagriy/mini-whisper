import AppKit
import MWAudio
import MWConfig
import MWCorrections
import MWHistory
import MWHotkeys
import MWMeetingPipeline
import MWMeetings
import MWOverlaySim
import MWPaste
import MWPipeline
import MWStats
import MWStreaming
import MWSupport
import MWTestCall
import MWUsage
import MWVoices
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let configDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/mini-whisper", isDirectory: true)

    private let sounds = SoundPlayer()
    private let retentionDays = OSAllocatedUnfairLock(initialState: 7)
    private let frontAppTracker = FrontAppTracker()
    /// The bundled voice model, loaded at most once per launch.
    private let voiceEmbedder = CoreMLVoiceEmbedder(
        modelURL: Bundle.main.url(forResource: "wespeaker_v2", withExtension: "mlmodelc")
    )

    private var statusItem: StatusItemController?
    private var router: UIEventRouter?
    private var controller: DictationController?
    private var listener: GlobalKeyListener?
    private var audio: AudioCaptureEngine?
    private var configTask: Task<Void, Never>?
    private var onboarding: OnboardingWindowController?
    private var main: MainWindowController?
    private var correctionWindow: CorrectionWindowController?
    private var correctionDependencies: CorrectionModel.Dependencies?
    private lazy var about = AboutWindowController()
    private var appliedBindings: [BindingName: HotkeyCombo] = [:]
    private var meetings: MeetingCoordinator?
    /// The config as last loaded or changed, for the meeting chooser.
    private var config = Config()
    private var overlay: OverlayPanelController?
    private var appliedOverlayStyle: OverlayStyle?
    private var appliedTheme: AppTheme?
    private var channelTracker = UpdateChannelPolicy.Tracker()
    /// Asks for the sidebar's figures again.
    private var sidebarRefresh: AsyncStream<Void>.Continuation?
    /// Set by the menu's Quit once it has stopped and saved everything.
    private var quitPrepared = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The AppTests bundle is hosted by this app; starting normally there would
        // touch the user's config, Keychain and input devices.
        guard !LaunchArguments.isRunningTests else { return }

        guard SingleInstanceGuard.claim() else { exit(0) }
        configureLogging()
        AppUpdater.start()

        let permitted = PermissionMonitor.allGranted
        statusItem = StatusItemController(
            sounds: sounds,
            onCorrectLast: { [weak self] in self?.correctLast() },
            onStartMeeting: { [weak self] in self?.meetings?.openChooser() },
            onStopMeeting: { [weak self] in Task { await self?.meetings?.stop() } },
            onShowMeeting: { [weak self] in self?.meetings?.show() },
            onMeetings: { [weak self] in self?.main?.show(.meetings) },
            onDictations: { [weak self] in self?.main?.show(.dictations) },
            onTimeline: { [weak self] in self?.main?.show(.timeline) },
            onGraph: { [weak self] in self?.main?.show(.graph) },
            onSettings: { [weak self] in self?.openSettings() },
            onAbout: { [weak self] in self?.about.show() },
            onQuit: { [weak self] in self?.quit() }
        )

        // R8: the theme is in place before the first window, onboarding's included.
        let configStore = ConfigStore(directory: Self.configDirectory)
        Task {
            applyTheme(await configStore.load().theme)
            if permitted {
                await startNormal(configStore: configStore)
            } else {
                Log.ui.info(
                    "Permissions missing (microphone \(PermissionMonitor.microphoneGranted),"
                        + " accessibility \(PermissionMonitor.accessibilityGranted)); onboarding"
                )
                showOnboarding(configStore: configStore)
            }
        }
    }

    /// F33: the wizard owns the launch until every permission is granted, then
    /// Continue starts normal operation in this process.
    private func showOnboarding(configStore: ConfigStore) {
        let onboarding = OnboardingWindowController { [weak self] in
            self?.onboarding = nil
            Task { await self?.startNormal(configStore: configStore) }
        }
        self.onboarding = onboarding
        onboarding.show()
    }

    // MARK: - Composition root

    private func startNormal(configStore: ConfigStore) async {
        let config = await configStore.load()
        apply(config)

        let secrets = KeychainStore()
        let analyzer = SpeechAnalyzerBridge()
        let prompts = PromptFiles(
            directory: Self.configDirectory,
            bundledCleanup: Self.bundledPrompt("default_prompt"),
            bundledTranscribe: Self.bundledPrompt("default_transcribe_prompt"),
            bundledSummary: Self.bundledPrompt("default_summary_prompt")
        )
        do {
            if try prompts.migrateSummaryPrompt() { Log.ui.info("summary prompt migrated") }
        } catch {
            Log.ui.warning("summary prompt migration failed: \(AnyError(error).description)")
        }
        let history = HistoryStore(
            url: Self.configDirectory.appendingPathComponent("history.jsonl"),
            retention: { [retentionDays] in retentionDays.withLock { $0 } }
        )
        let audio = AudioCaptureEngine(backend: AVAudioEngineBackend())
        self.audio = audio
        let usage = UsageStore(config: configStore)
        let store = MeetingStore(directory: Self.configDirectory.appendingPathComponent("meetings", isDirectory: true))
        // Seeded or opened before anything can record (R2): the hotkey listener starts below.
        let stats = StatsStore(directory: Self.configDirectory.appendingPathComponent("stats", isDirectory: true))
        if await stats.needsSeed {
            await stats.seed(await Self.makeSeed(history: history, configStore: configStore, store: store))
        } else {
            await stats.open()
        }
        let recordedUsage = RecordedUsage(base: usage, stats: stats)
        let words = WordCache(url: Self.configDirectory.appendingPathComponent("word-counts.json"))
        let reconciler = MeetingReconciler(stats: stats, source: store, words: words)
        let openAI = KeyedOpenAIClient(secrets: secrets)
        let anthropic = KeyedAnthropicClient(secrets: secrets)
        let processes = RunningProcessCheck()
        let paster = Paster(
            pasteboard: NSPasteboardAccess(),
            poster: CGEventKeyPoster(),
            accessibility: AXTrustCheck(),
            process: processes,
            clock: SystemClock()
        )
        let deps = Dependencies(
            audio: audio,
            engines: EngineFactory(),
            frontmost: NSWorkspaceFrontmostApp(),
            transcriber: openAI,
            cleaner: openAI,
            paster: paster,
            secrets: secrets,
            usage: recordedUsage,
            history: history,
            sounds: sounds,
            prompts: prompts,
            stats: stats
        )

        let controller = DictationController(deps: deps, config: configStore)
        self.controller = controller
        // The app's one people store and match log: People in Settings and every meeting share them (R23).
        let voices = VoiceStore(directory: Self.configDirectory)
        let matchLog = MatchLog(url: Self.configDirectory.appendingPathComponent("voice-matches.jsonl"))
        let scrubber = VoiceScrubber(store: store)
        let exporter = MeetingExporter(generator: AgentCommand.generator)
        let export: @MainActor (MeetingExporter.Kind, UUID) -> Void = { kind, id in
            ExportPanels.export(kind, of: id, from: store, exporter: exporter)
        }
        let placement = DisplayPlacement(focused: AXFocusedWindow(), pointer: NSEventPointer(), screens: NSScreenList())
        meetings = makeMeetings(
            audio: audio, secrets: secrets, anthropic: anthropic, configStore: configStore, usage: usage,
            recordedUsage: recordedUsage, reconciler: reconciler, prompts: prompts, store: store, placement: placement,
            export: export, voices: VoiceDependencies(store: voices, embedder: voiceEmbedder, log: matchLog)
        )
        // Tag older meetings (design v14 §5 Control flow, Launch): it bills as the summary does and
        // never writes a meeting a session holds.
        let filingBackfill = FilingBackfill(
            store: store, config: configStore, client: anthropic, usage: recordedUsage,
            held: { @MainActor [weak self] in self?.meetings?.heldMeetingIDs ?? [] }
        )

        if let statusItem {
            // §5.5: the panels exist off-screen before the first press.
            let overlay = OverlayPanelController(
                style: config.overlayStyle,
                reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            )
            self.overlay = overlay
            let caption = CaptionPanelController()
            let router = UIEventRouter(
                statusItem: statusItem,
                overlay: overlay,
                caption: caption,
                placement: placement,
                frontmost: NSWorkspaceFrontmostApp(),
                usage: { [weak self] in self?.main?.model.usage = $0 }
            )
            router.start(controller.uiEvents)
            self.router = router
        }
        let totals = await usage.totals()
        statusItem?.setUsage(totals)

        let listener = GlobalKeyListener(
            bindings: Self.bindings(from: config),
            onAction: { [weak self, weak controller] action in
                switch HotkeyRouting.route(action, meetingActive: self?.meetings?.isActive ?? false) {
                case .dictation(.pressed(let name)): controller?.hotkeyPressed(name)
                case .dictation(.released(let name)): controller?.hotkeyReleased(name)
                case .meeting: Task { await self?.meetings?.toggle() }
                case .notice(let message): self?.router?.show(error: message)
                case .settings(let action):
                    // Capture belongs to the Settings hotkey fields (F7).
                    guard let model = self?.main?.model.settings else { return }
                    Task { await model.handle(action) }
                case .dictation, .ignore:
                    break
                }
            },
            onError: { [weak self] message in self?.showHotkeyError(message) }
        )
        self.listener = listener
        listener.start()

        let settingsDependencies = SettingsModel.Dependencies(
            store: configStore,
            secrets: secrets,
            hotkeys: listener,
            sounds: sounds,
            updates: SparkleUpdateChecking(),
            platform: PlatformInfo(),
            assetStatus: { await SpeechModelAssets.status(api: analyzer) },
            installAssets: { try await SpeechModelAssets.install(api: analyzer) },
            prompts: prompts,
            apps: NSWorkspaceApps(),
            pruneHistory: { [retentionDays] days in
                // The retention the store reads is applied here rather than waiting for
                // the config-change stream, so retention 0 deletes the file at once (F29).
                retentionDays.withLock { $0 = days }
                try? await history.prune()
            },
            clearHistory: { [weak self] in
                try? await history.clear()
                await self?.dictationsChanged()
            },
            resetStatistics: {
                await stats.reset(await Self.makeSeed(history: history, configStore: configStore, store: store))
                await words.clear()
                await reconciler.reconcile()
            },
            openCorrection: { [weak self] source in self?.openCorrection(source) },
            meetingIndex: { (try? store.index()) ?? [] },
            showMeetingsFolder: { Self.showInFinder(store) },
            installTool: { CommandLineToolInstaller.install() },
            isToolInstalled: { CommandLineToolInstaller.isInstalled() },
            copy: { _ = NSPasteboardAccess().write($0) },
            prepareVoiceModel: { [voiceEmbedder] in (try? await voiceEmbedder.prepare()) != nil },
            people: PeopleModel.Dependencies(
                load: { await voices.people() },
                changes: voices.changes,
                rename: { try await voices.rename($0, to: $1) },
                merge: { try await voices.merge($0, into: $1) },
                forget: { person in
                    if let person { _ = try await voices.forget(person) } else { try await voices.forgetEveryone() }
                },
                scrubOpenMeetings: { [weak self] in await self?.meetings?.scrubVoices(people: $0) ?? [] },
                scrubStoredMeetings: { await scrubber.scrub(people: $0, skipping: $1) },
                removeMatches: { people in
                    if let people { try await matchLog.remove(people: people) } else { try await matchLog.removeAll() }
                },
                openMeetingsSettings: { [weak self] in self?.main?.model.settings.selection = .meetings }
            ),
            projects: ProjectsModel.Dependencies(
                refiler: ProjectRefiler(
                    refileOpen: { [weak self] in await self?.meetings?.refile(from: $0, to: $1) ?? [] },
                    refileStored: { try await store.refile(project: $0, to: $1, skipping: $2) },
                    updateConfig: { try await configStore.update($0) },
                    changed: { [weak self] in self?.meetingChanged(usage: usage) }
                ),
                meetingCount: { name in
                    ((try? store.index()) ?? []).filter { $0.project.map { ProjectName.same($0, name) } ?? false }.count
                }
            ),
            backfill: BackfillModel.Dependencies(
                survey: { await filingBackfill.survey() },
                run: { await filingBackfill.run(progress: $0) },
                changed: { [weak self] in self?.meetingChanged(usage: usage) }
            )
        )

        let dictations = HistoryListModel(deps: HistoryListModel.Dependencies(
            history: history,
            paster: paster,
            pasteboard: NSPasteboardAccess(),
            isRunning: { processes.isRunning(pid: $0) },
            retentionDays: { [retentionDays] in retentionDays.withLock { $0 } },
            clock: SystemClock(),
            now: { Date() },
            previousApp: { [frontAppTracker] in frontAppTracker.previousApp },
            hide: { [weak self] in self?.main?.hide() },
            activate: { target in NSRunningApplication(processIdentifier: target.pid)?.activate() },
            correct: { [weak self] source in self?.openCorrection(source) },
            changed: { [weak self] in self?.dictationsChanged() }
        ))

        correctionDependencies = CorrectionModel.Dependencies(
            store: configStore,
            pasteboard: NSPasteboardAccess(),
            historyEntries: { [retentionDays] in
                // R31: retention 0 is "no preview", which an empty history is not.
                guard retentionDays.withLock({ $0 }) > 0 else { return nil }
                return await history.search("").map {
                    ImpactPreview.Entry(text: $0.text, bundleID: $0.bundleID)
                }
            }
        )

        main = makeMain(
            meetings: MeetingsListModel(deps: makeMeetingsList(store: store, words: words, export: export)),
            dictations: dictations,
            search: SearchModel(deps: SearchModel.Dependencies(
                library: store, history: history, clock: SystemClock(), now: { Date() }, calendar: .current
            )),
            settings: SettingsModel(config: await configStore.load(), deps: settingsDependencies),
            timeline: TimelineSource(stats: stats, meetings: store, config: configStore),
            graph: GraphSource(meetings: store, people: { await voices.people() }, config: configStore, words: words),
            reconciler: reconciler,
            configStore: configStore,
            config: config
        )
        main?.model.usage = totals
        startSidebarRefresh(stats: stats)
        Task(priority: .utility) { await reconciler.reconcile() }
        // Never removed: the window lives as long as the app. A key changed while the window was
        // in the background is read again for Suggest names when it comes forward.
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, NSApp.keyWindow?.delegate === self.main else { return }
                self.meetings?.refreshKeyPresence()
            }
        }

        configTask = Task { [weak self] in
            for await updated in configStore.changes {
                self?.apply(updated)
            }
        }
        Log.ui.info("Started; bindings \(config.hotkey) / \(config.submitHotkey)")

        if (try? secrets.secret(for: .openai))?.isEmpty ?? true {
            firstRunSettings()
        }
        await promptForSpeechModelIfNeeded(configStore: configStore)
    }

    /// Design §5.5: one `MeetingController` per meeting session, shown as the main window's meeting
    /// page. They share the dictation capture engine, which is free while a meeting holds it because
    /// dictation is locked out (R19), and the voice recognition of design v8, which acts only while
    /// the meeting's route switch is on. Meetings add usage through `recordedUsage`; `usage` gives
    /// the totals.
    private func makeMeetings(
        audio: AudioCaptureEngine,
        secrets: KeychainStore,
        anthropic: KeyedAnthropicClient,
        configStore: ConfigStore,
        usage: UsageStore,
        recordedUsage: RecordedUsage,
        reconciler: MeetingReconciler,
        prompts: PromptFiles,
        store: MeetingStore,
        placement: DisplayPlacement,
        export: @escaping @MainActor (MeetingExporter.Kind, UUID) -> Void,
        voices: VoiceDependencies
    ) -> MeetingCoordinator {
        let hasKey: @Sendable (KeyAccount) -> Bool = { (try? secrets.secret(for: $0))?.isEmpty == false }
        return MeetingCoordinator(deps: MeetingCoordinator.Dependencies(
            makeController: { frontApp in
                MeetingController(
                    deps: MeetingDependencies(
                        audio: audio,
                        tapFactory: CoreAudioTapFactory(),
                        engines: EngineFactory(),
                        secrets: secrets,
                        store: store,
                        summarizer: anthropic,
                        usage: recordedUsage,
                        prompts: prompts,
                        frontAppName: { frontApp },
                        userName: { NSFullUserName() },
                        stats: reconciler,
                        voices: voices,
                        namer: anthropic
                    ),
                    config: configStore
                )
            },
            frontApp: {
                guard let app = NSWorkspace.shared.frontmostApplication,
                      app.processIdentifier != ProcessInfo.processInfo.processIdentifier
                else { return nil }
                return app.localizedName
            },
            chooser: { [weak self] in
                MeetingWindowModel.Chooser(
                    config: self?.config ?? Config(),
                    platform: PlatformInfo(),
                    accountName: NSFullUserName(),
                    hasKey: hasKey
                )
            },
            present: { [weak self] model, actions in self?.main?.showMeeting(model, actions: actions) },
            dismiss: { [weak self] in self?.main?.model.navigation.back() },
            now: { Date() },
            endDictation: { [weak self] in await self?.controller?.abort() },
            openSettings: { [weak self] section in
                self?.main?.model.settings.selection = section
                self?.openSettings()
            },
            export: export,
            copy: { RichPasteboardWriting.write(markdown: $0.markdown, html: $0.html, rtf: $0.rtf) },
            changed: { [weak self] in self?.meetingChanged(usage: usage) },
            silencePrompt: SilencePromptController(screen: {
                placement.screenFrame(forPID: NSWorkspaceFrontmostApp().frontmost()?.pid)
            }),
            testCalls: TestCallDependencies(
                makeConductor: { scenario, casting, overlap, player, sensor in
                    var random = SystemRandomNumberGenerator()
                    return TestCallConductor(
                        scenario: scenario, casting: casting, overlap: overlap, player: player, sensor: sensor,
                        clock: SystemClock(), rng: &random
                    )
                },
                makePlayer: { SayProcessPlayer(meetingTime: $0) },
                loadVoices: { await SystemVoices().load() },
                index: { try store.index() },
                readRecord: { try store.readTestCall($0) }
            ),
            voiceRouteEnabled: { [weak self] engine in self?.config.voice.isEnabled(engine.voiceRoute) ?? false },
            hasKey: hasKey,
            projects: { [weak self] in self?.config.meetingProjects ?? [] },
            tagsInUse: { FilingVocabulary.tags(in: (try? store.index()) ?? [], limit: .max) }
        ))
    }

    /// The sidebar's figures (design §5 Control flow, Sidebar refresh): at launch, after each change to
    /// the record, when the window comes forward and when the typing speed changes. One computation at a
    /// time, off the main actor; requests made meanwhile coalesce into one.
    private func startSidebarRefresh(stats: StatsStore) {
        let (requests, request) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        sidebarRefresh = request
        request.yield()
        // The record's change stream has this one reader.
        Task { for await _ in stats.changes { request.yield() } }
        Task { [weak self] in
            for await _ in requests {
                guard let typingWPM = self?.config.typingWPM else { return }
                let summary = await Task.detached(priority: .utility) {
                    SidebarStats(snapshot: await stats.snapshot(), typingWPM: typingWPM, now: Date(), calendar: .current)
                }.value
                self?.main?.model.sidebarStats = summary
            }
        }
    }

    /// The statistics record as the stored files rebuild it, from every stored meeting: the seed
    /// itself sorts test calls and unfinished meetings out.
    private static func makeSeed(history: HistoryStore, configStore: ConfigStore, store: MeetingStore) async -> StatsSeed {
        let meetings = ((try? store.index()) ?? []).compactMap { try? store.meeting($0.id) }
        return StatsSeed(
            history: await history.entries(), usage: await configStore.load().usage, meetings: meetings,
            now: Date(), calendar: .current
        )
    }

    /// The main window and its pages (design §5.8), created hidden. Timeline reads the reconciler's
    /// progress: nothing else may.
    private func makeMain(
        meetings: MeetingsListModel,
        dictations: HistoryListModel,
        search: SearchModel,
        settings: SettingsModel,
        timeline: TimelineSource,
        graph: GraphSource,
        reconciler: MeetingReconciler,
        configStore: ConfigStore,
        config: Config
    ) -> MainWindowController {
        let openMeeting: @MainActor (UUID) async throws -> Void = { [weak self] in try await self?.meetings?.open($0) }
        let model = MainWindowModel(
            meetings: meetings,
            dictations: dictations,
            search: search,
            settings: settings,
            timeline: TimelineModel(deps: TimelineModel.Dependencies(
                report: { await timeline.report() },
                reconcile: { await reconciler.reconcile() },
                progress: reconciler.progress,
                openMeeting: openMeeting,
                openSettings: { [weak self] in
                    self?.main?.model.settings.selection = .statistics
                    self?.openSettings()
                }
            )),
            graph: GraphModel(deps: GraphModel.Dependencies(
                content: { await graph.content($0) },
                reconcile: { await reconciler.reconcile() },
                openMeeting: openMeeting,
                search: { [weak self] in self?.main?.model.query = $0 },
                openMeetingsSettings: { [weak self] in
                    self?.main?.model.settings.selection = .meetings
                    self?.openSettings()
                },
                save: { change in
                    Task {
                        do {
                            try await configStore.update(change)
                        } catch {
                            Log.ui.warning("graph switch not saved: \(AnyError(error).description)")
                        }
                    }
                }
            )),
            deps: MainWindowModel.Dependencies(
                openMeeting: openMeeting,
                showLiveMeeting: { [weak self] in self?.meetings?.show() },
                meetingPageLeft: { [weak self] in self?.meetings?.pageLeft() },
                meetingEntered: { [weak self] in self?.meetings?.refreshKeyPresence() },
                foldStats: { folded in
                    Task {
                        do {
                            try await configStore.update { @Sendable in $0.timelineSidebarFolded = folded }
                        } catch {
                            Log.ui.warning("sidebar fold not saved: \(AnyError(error).description)")
                        }
                    }
                },
                refreshStats: { [weak self] in self?.sidebarRefresh?.yield() }
            )
        )
        model.apply(config)
        return MainWindowController(model: model, store: configStore, savedFrame: config.mainWindowFrame)
    }

    /// R16: the Meetings page, over the same store as the meeting sessions.
    private func makeMeetingsList(
        store: MeetingStore, words: WordCache, export: @escaping @MainActor (MeetingExporter.Kind, UUID) -> Void
    ) -> MeetingsListModel.Dependencies {
        MeetingsListModel.Dependencies(
            library: store,
            now: { Date() },
            calendar: .current,
            hotkey: { [weak self] in
                self?.appliedBindings[.meeting]?.displayString ?? "the meeting hotkey"
            },
            isOpen: { [weak self] in self?.meetings?.isOpen($0) ?? false },
            retitleOpen: { [weak self] id, title in await self?.meetings?.retitle(id, to: title) ?? false },
            open: { [weak self] in try await self?.meetings?.open($0) },
            export: export,
            startMeeting: { [weak self] in self?.meetings?.openChooser() },
            showInFinder: { Self.showInFinder(store) },
            deleted: { await words.remove($0) },
            projects: { [weak self] in self?.config.meetingProjects.map(\.name) ?? [] }
        )
    }

    private static func showInFinder(_ store: MeetingStore) {
        // Before the first meeting the folder does not exist yet.
        let folder = FileManager.default.fileExists(atPath: store.directory.path)
            ? store.directory : store.directory.deletingLastPathComponent()
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    /// The menu, the recording pill and People's lock follow the meeting; Stop and the summary add
    /// usage (R18).
    /// The Meetings page and the results follow titles, summaries and new rows.
    private func meetingChanged(usage: UsageStore) {
        statusItem?.setMeetingActive(meetings?.isActive ?? false)
        if let main {
            main.model.liveMeeting = meetings?.liveModel
            main.model.settings.people.isRecording = meetings?.isActive ?? false
            Task { await main.model.meetings.reload() }
            main.model.search.invalidate()
        }
        Task { [weak self] in
            let totals = await usage.totals()
            self?.statusItem?.setUsage(totals)
            self?.main?.model.usage = totals
        }
    }

    /// Stored dictations were deleted: the results read before are stale.
    private func dictationsChanged() {
        main?.model.search.invalidate()
    }

    /// §5.5 Launch: with no OpenAI key stored, the source opens Settings a second
    /// after normal start.
    private func firstRunSettings() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            Log.ui.info("No OpenAI key stored; opening Settings")
            openSettings()
        }
    }

    /// Settings needs the live listener and stores, so it only opens once normal
    /// operation has started — the guard `app.py:_open_settings` also has.
    private func openSettings() {
        main?.show(.settings)
    }

    /// R27: the last delivered dictation is the menu bar's own, so the window opens
    /// even with history retention at 0.
    private func correctLast() {
        guard let dictation = statusItem?.lastDictation else { return }
        openCorrection(CorrectionSource(dictation))
    }

    /// R27/R28: one window, whichever entry point opened it.
    private func openCorrection(_ source: CorrectionSource) {
        guard let dependencies = correctionDependencies else { return }
        if correctionWindow == nil {
            correctionWindow = CorrectionWindowController(deps: dependencies)
        }
        correctionWindow?.show(source: source)
    }

    /// F32's one-time dialog, asked after normal start so the app is already usable.
    private func promptForSpeechModelIfNeeded(configStore: ConfigStore) async {
        let analyzer = SpeechAnalyzerBridge()
        let status = await SpeechModelAssets.status(api: analyzer)
        guard SpeechModelPrompt.shouldPrompt(
            osMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
            status: status,
            alreadyPrompted: await configStore.load().speechModelPrompted
        ) else { return }

        let prompt = SpeechModelPrompt(
            install: { try await SpeechModelAssets.install(api: analyzer) },
            markPrompted: { try? await configStore.update { $0.speechModelPrompted = true } }
        )
        await prompt.choose(SpeechModelPrompt.ask())
    }

    /// Every config value the app itself holds a copy of (F19). The stores read the
    /// rest through `ConfigStore` directly.
    private func apply(_ config: Config) {
        let typingChanged = config.typingWPM != self.config.typingWPM
        let projectsChanged = config.meetingProjects != self.config.meetingProjects
        self.config = config
        // A rename or delete reaches the config after the list's own reload, whose filter may still
        // name the old project.
        if projectsChanged, let main { Task { await main.model.meetings.reload() } }
        // R36: the one config-change consumer there is, so Settings sees a rule the
        // correction window just saved (N4).
        main?.model.settings.refresh(from: config)
        main?.model.apply(config)
        // Saved typing is reckoned at the typing speed.
        if typingChanged { sidebarRefresh?.yield() }
        applyTheme(config.theme)
        sounds.setVolume(Float(config.soundVolume))
        // R3: stored now, honoured at the card's next show.
        overlay?.setStyle(config.overlayStyle)
        if appliedOverlayStyle != config.overlayStyle {
            appliedOverlayStyle = config.overlayStyle
            Log.ui.info("Overlay style: \(config.overlayStyle.rawValue)")
        }
        AppUpdater.channel = config.updateChannel
        if channelTracker.apply(config.updateChannel) {
            Log.ui.info("Update channel: \(config.updateChannel.rawValue)")
            AppUpdater.channelChanged()
        }
        retentionDays.withLock { $0 = config.historyRetentionDays }
        let bindings = Self.bindings(from: config)
        for (name, combo) in bindings where appliedBindings[name] != combo {
            // Only on a real change: `update` resets the matcher, and the config file is
            // rewritten after every dictation when usage is recorded.
            listener?.update(binding: name, combo: combo)
        }
        appliedBindings = bindings
    }

    /// Only on a change: the config is rewritten after every dictation, and each new appearance
    /// redraws every window.
    private func applyTheme(_ theme: AppTheme) {
        guard appliedTheme != theme else { return }
        appliedTheme = theme
        ThemeApplier.apply(theme)
    }

    /// F8's two bindings and the meeting toggle, falling back to the shipped defaults
    /// when a stored combo no longer parses. A meeting combo equal to a dictation one
    /// falls back too (design §5.7), and is dropped if the default clashes as well.
    static func bindings(from config: Config) -> [BindingName: HotkeyCombo] {
        let configured: [(BindingName, String, String)] = [
            (.paste, config.hotkey, "shift+cmd_r"),
            (.pasteSubmit, config.submitHotkey, "cmd_r"),
            (.meeting, config.meetingHotkey, "ctrl+alt+cmd+m"),
        ]
        return configured.reduce(into: [:]) { bindings, entry in
            let (name, stored, fallback) = entry
            // Dictation keeps its pre-meeting behaviour; only the meeting toggle yields.
            let taken = name == .meeting ? Set(bindings.values) : []
            if let combo = try? HotkeyCombo.parse(stored), !taken.contains(combo) {
                bindings[name] = combo
            } else if let combo = try? HotkeyCombo.parse(fallback), !taken.contains(combo) {
                Log.hotkey.warning("Unparsable or duplicate \(name.rawValue) hotkey; using \(fallback)")
                bindings[name] = combo
            }
        }
    }

    private static func bundledPrompt(_ name: String) -> URL {
        Bundle.main.url(forResource: name, withExtension: "txt")
            ?? Bundle.main.bundleURL.appendingPathComponent("\(name).txt")
    }

    private func showHotkeyError(_ message: String) {
        Log.hotkey.error("\(message)")
        router?.show(error: message)
    }

    // MARK: - Lifecycle

    private func configureLogging() {
        let arguments = LaunchArguments()
        Log.configure(
            debug: arguments.debug,
            sinks: arguments.debug ? [FileLogSink(url: LaunchArguments.debugLogURL)] : []
        )
        Log.ui.info("Mini Whisper launched (debug: \(arguments.debug))")
    }

    /// ⌘Q and logout (§5.7 Quit while recording); the menu's Quit asks in `quit()`. The main
    /// window's frame is stored on the way out.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let stopping = meetings?.needsQuitConfirmation ?? false
        switch QuitPolicy.reply(
            prepared: quitPrepared, recording: stopping, hasMainWindow: main != nil,
            confirm: Self.confirmQuitDuringMeeting
        ) {
        case .now: return .terminateNow
        case .cancel: return .terminateCancel
        case .afterCleanup: break
        }
        Task { [meetings, main] in
            if stopping { await meetings?.stop(summarise: false) }
            await main?.hide().value
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// A Tag older meetings run stops with the app (design v14 §5 Control flow, Tag older meetings 5).
    func applicationWillTerminate(_ notification: Notification) {
        main?.model.settings.backfill.cancel()
    }

    /// Stop runs without the summary, which can be asked for later.
    private static func confirmQuitDuringMeeting() -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "A meeting is recording. Stop and quit?"
        alert.informativeText = "The meeting is saved without a summary; you can summarise it later."
        alert.addButton(withTitle: "Stop and Quit")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func quit() {
        Task { @MainActor in
            if let meetings, meetings.needsQuitConfirmation {
                guard Self.confirmQuitDuringMeeting() else { return }
                await meetings.stop(summarise: false)
            }
            configTask?.cancel()
            await main?.hide().value
            correctionWindow?.hide()
            await controller?.abort()
            router?.stop()
            listener?.stop()
            await audio?.stop()
            quitPrepared = true
            NSApp.terminate(nil)
        }
    }
}
