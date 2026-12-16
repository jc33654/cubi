import AppKit
import CubiKit

/// Glue between the socket server, the session store and the island: decodes envelopes, applies
/// them to the store, holds blocking requests until the user decides, and mirrors sessions onto robots.
@MainActor
final class SessionCoordinator {
    var store = SessionStore()
    /// Sessions gone from the store whose last stretch of work no tick has carried yet.
    var retiredForPlugins: [PluginIO.SessionInput] = []
    let island: IslandController
    let notifier = Notifier()
    let ignored = IgnoredDirectories()
    let timing = SleepTiming()
    let focus = FocusRecorder()
    let registry = PluginRegistry()
    private var ignoredLogged: Set<String> = []
    private var server: HookServer?
    private var sleepTimer: Timer?
    var watchTimer: Timer?   // not private only because SessionCoordinator is split across files: use it from its extensions, nowhere else
    var lastUsage: StatuslineInfo?   // not private only because SessionCoordinator is split across files: use it from its extensions, nowhere else
    /// Oldest first. At most one per session: Claude Code waits on each.
    var pending: [PendingRequest] = []
    var watchers: [UUID: TranscriptWatcher] = [:]   // not private only because SessionCoordinator is split across files: use it from its extensions, nowhere else
    /// Sessions whose question the user sent back to the terminal, with when. The permission-flow
    /// copy of the same question that follows must not open a new card.
    var deferredQuestions: [String: Date] = [:]   // not private only because SessionCoordinator is split across files: use it from its extensions, nowhere else
    private static let deferGrace: TimeInterval = 60

    init(island: IslandController) {
        self.island = island
        island.state.onDecision = { [weak self] id, decision in self?.decide(id, decision) }
        island.state.onLooksChanged = { [weak self] in self?.sync() }
        island.state.onSessionAction = { [weak self] action, id in
            guard let self else { return }
            CubiLog.write("\(action) session=\(id.prefix(8))")
            switch action {
            case .rest: store.rest(id)
            case .wake: store.wake(id, now: Date().timeIntervalSinceReferenceDate, leavingRest: true)
            case .dismiss:
                withdraw(sessionID: id, outcome: .handledElsewhere)
                if let info = store.sessions[id] { retireForPlugins(info) }
                store.dismiss(id)
            }
            sync()
        }
        island.state.onNewSession = { [weak self] intent in self?.newSession(intent) }
        island.state.onReorder = { [weak self] ids in
            guard let self else { return }
            store.reorder(ids)
            CubiLog.write("reorder \(ids.map { $0.prefix(8) }.joined(separator: " "))")
            sync()
        }
        island.state.onFocus = { [weak self] id in
            guard let self, let info = self.store.sessions[id] else { return }
            CubiLog.write("focus click \(id.prefix(8)) \(Self.clickTrace(NSApp.currentEvent))")
            // A look at the terminal opens the robot's eyes but does not pull it out of the 晚安 zone.
            store.wake(id, now: Date().timeIntervalSinceReferenceDate, leavingRest: false)
            sync()
            TerminalFocus.focus(info) { [weak self] miss in self?.focusMissed(id, miss) }
        }
        // A shorter clock takes effect now, not at the next minute.
        timing.onChange = { [weak self] in self?.applyTiming(); self?.tick() }
        // Switched on: counted from now, shown at once; off: gone from the island.
        focus.onChange = { [weak self] in self?.tick() }
        notifier.onActivate = { [weak self] id in
            guard let info = self?.store.sessions[id] else { return }
            TerminalFocus.focus(info) { [weak self] miss in self?.focusMissed(id, miss) }
        }
    }

    /// Nothing jumped: say so on the island for a moment and on the session's ticker.
    private func focusMissed(_ id: String, _ miss: TerminalFocus.Miss) {
        island.state.showFocusMiss(miss.wing)
        store.setTicker(miss.ticker, for: id)
        sync()
    }

    /// Which event a robot click arrived with. The two clicks of a double click can share an event
    /// number (clicks=1, then clicks=2); two lines alike in both number and clicks are one click
    /// handled twice. eventNumber and clickCount exist on mouse events only and raise on any
    /// other (a key press on the 跳到終端 button, VoiceOver), so those get their type alone.
    static func clickTrace(_ event: NSEvent?) -> String {
        guard let event else { return "event=none" }
        let mouse: Set<NSEvent.EventType> = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp]
        guard mouse.contains(event.type) else { return "type=\(event.type.rawValue)" }
        return "event=\(event.eventNumber) type=\(event.type.rawValue) clicks=\(event.clickCount)"
    }

    static let usageKey = "lastUsage"   // not private only because SessionCoordinator is split across files: use it from its extensions, nowhere else

    /// What was last written to UserDefaults, so sync() only writes on change.
    var persistedDismissed: Set<String>?
    var persistedRested: Set<String>?
    var persistedOrder: [String]?
    var persistedLooks: BotLooks?

    /// Set by the app once the dialog exists.
    var newSessionWindow: NewSessionWindow?
    let recentProjects = RecentProjects()

    func newSession(_ intent: IslandState.NewSessionIntent) {
        switch intent {
        case .dialog(let id):
            let info = id.flatMap { store.sessions[$0] }
            let from = info.flatMap { i in i.projectDirectory.map { NewSessionWindow.From(id: i.id, name: i.name, directory: $0, roleID: i.client.roleID) } }
            newSessionWindow?.show(directory: info?.projectDirectory, terminal: info.flatMap(TerminalFocus.kind), from: from)
        }
    }

    func start() {
        RelayInstaller.ensureInstalled()
        clearUnusedRoleFiles()
        SessionLauncher.onRoleExpired = { [weak self] in self?.settleRoles($0) }
        // Before the first sync(): it persists these sets, and would write them back empty.
        store.dismissed = Self.loadSet(Self.dismissedKey)
        store.manuallyRested = Self.loadSet(Self.restedKey)
        store.seedOrder(UserDefaults.standard.stringArray(forKey: Self.orderKey) ?? [])
        applyTiming()
        island.state.seedLooks(Self.loadLooks())
        CubiLog.write("restored dismissed=\(store.dismissed.count) rested=\(store.manuallyRested.count) order=\(store.preferredOrder.count) looks=\(island.state.looks.bySession.count)")
        // The status line only fires when a session changes; restore the last reading so the
        // readout is not blank until then.
        if let data = UserDefaults.standard.data(forKey: Self.usageKey) {
            do {
                let saved = try JSONDecoder().decode(StatuslineInfo.self, from: data)
                lastUsage = saved
                store.seedUsage(saved)
                sync()
                CubiLog.write("restored usage 5h=\(saved.fiveHour.map { "\(Int($0.usedPercent))%" } ?? "nil") 7d=\(saved.sevenDay.map { "\(Int($0.usedPercent))%" } ?? "nil")")
            } catch {
                CubiLog.write("saved usage unreadable: \(error)")
            }
        } else {
            CubiLog.write("no saved usage")
        }
        let server = HookServer(
            handler: { [weak self] envelope, connection in self?.handle(envelope, connection) },
            onClientClosed: { [weak self] connection in self?.clientClosed(connection) })
        do {
            try server.start()
            self.server = server
            CubiLog.write("listening on \(server.socketPath)")
        } catch {
            CubiLog.write("hook server failed to start: \(error)")
        }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        sleepTimer = timer
    }

    func stop() {
        server?.stop()
        sleepTimer?.invalidate()
        watchTimer?.invalidate()
    }

    // MARK: - Events

    private func handle(_ envelope: HookEnvelope, _ connection: HookConnection) {
        guard let plugin = registry.plugin(for: envelope.agent) else {
            if ignoredLogged.insert("agent:" + envelope.agent).inserted { CubiLog.write("no plugin for agent \(envelope.agent)") }
            connection.close()
            return
        }
        guard registry.isEnabled(plugin.id) else {
            connection.close()
            return
        }
        guard var decoded = plugin.decode(envelope) else {
            CubiLog.write("ignored \(envelope.agent)/\(envelope.event ?? "?")")
            connection.close()
            return
        }
        decoded.session.agent = plugin.id
        let sessionID = decoded.session.id

        if store.sessions[sessionID] == nil, ignored.ignores(decoded.session.cwd) {
            if ignoredLogged.insert(sessionID).inserted { CubiLog.write("ignored session \(sessionID.prefix(8)) in \(decoded.session.cwd ?? "?")") }
            connection.close()
            return
        }

        // A later event for the same tool call (or the turn moving on) means the terminal or Esc
        // settled the request.
        if let waiting = pending.first(where: { $0.sessionID == sessionID }), decoded.settlesPendingRequest(toolUseID: waiting.toolUseID) {
            CubiLog.write("request settled elsewhere (\(decoded.event.name)): session=\(sessionID.prefix(8))")
            withdraw(sessionID: sessionID, outcome: .handledElsewhere)
        }

        // A prompt the plugin cannot answer from the island (no reply template) goes back to the
        // agent's own UI at once: no card, no sound, the robot just shows the tool as running.
        // Known gap: this runs before the store sees the event, so for such plugins the prompt does
        // not count as "needs the user" and will not pull a dismissed session back.
        if let needed = decoded.event.requiredCapability, !plugin.capabilities.contains(needed) {
            CubiLog.write("\(plugin.id) cannot answer \(decoded.event.name) here; left to the agent")
            connection.close()
            decoded.event = decoded.event.handedBackToAgent
        }

        switch decoded.event {
        case .permissionRequest(let tool, let input, let suggestions):
            if tool == "AskUserQuestion" {
                if let at = deferredQuestions[sessionID], Date().timeIntervalSince(at) < Self.deferGrace {
                    // The user asked for the terminal: let it have this one.
                    deferredQuestions.removeValue(forKey: sessionID)
                    connection.close()
                    return
                }
                guard let questions = AskQuestion.parse(input) else {
                    CubiLog.write("AskUserQuestion (permission) input not understood, leaving it to the terminal")
                    connection.close()
                    return
                }
                withdraw(sessionID: sessionID, outcome: .handledElsewhere)
                hold(PendingRequest(sessionID: sessionID, agent: plugin.id,
                                    kind: .question(questions: questions, raw: input, channel: .permissionRequest),
                                    envelope: envelope, connection: connection, toolUseID: toolUseID(decoded)),
                     transcript: decoded.session.transcriptPath)
            } else {
                withdraw(sessionID: sessionID, outcome: .handledElsewhere)
                hold(PendingRequest(sessionID: sessionID, agent: plugin.id, kind: .approval(tool: tool, input: input, suggestions: suggestions),
                                    envelope: envelope, connection: connection, toolUseID: toolUseID(decoded)),
                     transcript: decoded.session.transcriptPath)
            }
        case .question(let raw):
            guard let questions = AskQuestion.parse(raw) else {
                CubiLog.write("AskUserQuestion input not understood, leaving it to the terminal")
                connection.close()
                return
            }
            withdraw(sessionID: sessionID, outcome: .handledElsewhere)
            hold(PendingRequest(sessionID: sessionID, agent: plugin.id, kind: .question(questions: questions, raw: raw, channel: .preToolUse),
                                envelope: envelope, connection: connection, toolUseID: toolUseID(decoded)),
                 transcript: decoded.session.transcriptPath)
        default:
            connection.close()
        }

        let isNew = store.sessions[sessionID] == nil
        checkRole(decoded, isNew: isNew)
        let effects = store.apply(decoded, now: Date().timeIntervalSinceReferenceDate)
        if isNew { applyRegistryNames(only: sessionID) }
        CubiLog.write("event \(decoded.event.name) session=\(sessionID.prefix(8)) pending=\(pending.count)")
        run(effects)
        sync()
        if decoded.event.isBlocking { Sounds.play(.pending) }
        if case .stop = decoded.event { Sounds.play(.done) }
    }

    /// PermissionRequest carries no tool_use_id; the PreToolUse just before it did.
    private func toolUseID(_ decoded: DecodedHook) -> String? {
        decoded.toolUseID ?? store.sessions[decoded.session.id]?.lastToolUseID
    }

    private func hold(_ request: PendingRequest, transcript: String?) {
        pending.append(request)
        CubiLog.write("holding \(request.isQuestion ? "question" : "approval") session=\(request.sessionID.prefix(8)) tool_use_id=\(request.toolUseID ?? "-")")
        if let w = TranscriptWatcher(path: transcript) { watchers[request.id] = w }
        startWatchingIfNeeded()
    }

    /// The relay went away before we answered: the user pressed Esc, answered in the terminal,
    /// or the relay's deadline passed. Either way the card is moot.
    private func clientClosed(_ connection: HookConnection) {
        guard let i = pending.firstIndex(where: { $0.connection === connection }) else { return }
        let request = pending.remove(at: i)
        watchers.removeValue(forKey: request.id)
        CubiLog.write("relay closed first: session=\(request.sessionID.prefix(8))")
        store.resolvePending(request.sessionID, outcome: .handledElsewhere)
        sync()
    }

    func withdraw(sessionID: String, outcome: SessionStore.PendingOutcome) {   // not private only because SessionCoordinator is split across files: use it from its extensions, nowhere else
        guard let i = pending.firstIndex(where: { $0.sessionID == sessionID }) else { return }
        let request = pending.remove(at: i)
        watchers.removeValue(forKey: request.id)
        request.connection.close()
        store.resolvePending(sessionID, outcome: outcome)
    }
}
