import AppKit
import CubiKit

/// What the store asks for after an event, the minute tick, registry names and sleep timing. Moved from SessionCoordinator.swift as it was, line for line (9f974e1's :358-420); the
/// declarations marked so are internal only because the coordinator spans several files.
extension SessionCoordinator {
    // MARK: - Effects and timers

    func run(_ effects: [StoreEffect]) {   // not private only because SessionCoordinator is split across files: use it from its extensions, nowhere else
        for effect in effects {
            switch effect {
            case .revertToIdle(let id, let after):
                DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
                    MainActor.assumeIsolated {
                        self?.store.revertToIdle(id)
                        self?.sync()
                    }
                }
            case .removeLater(let id, let after):
                DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, let info = self.store.sessions[id], info.ended else { return }
                        self.withdraw(sessionID: id, outcome: .handledElsewhere)
                        self.retireForPlugins(info)
                        self.store.forget(id)
                        self.sync()
                    }
                }
            case .notify(let session, let title, let body):
                notifier.notify(title: title, body: body, thread: session)
            case .usage(let info):
                // The cost moves every tick; only a rate-limit window is worth a log line and a save.
                if SessionStore.windowsChanged(from: lastUsage, to: info) {
                    CubiLog.write("usage 5h=\(info.fiveHour.map { "\(Int($0.usedPercent))%" } ?? "nil") 7d=\(info.sevenDay.map { "\(Int($0.usedPercent))%" } ?? "nil") ctx=\(info.contextPercent.map { "\(Int($0))%" } ?? "nil") name=\(info.sessionName ?? "-")")
                    if let data = try? JSONEncoder().encode(info) { UserDefaults.standard.set(data, forKey: Self.usageKey) }
                }
                lastUsage = info
            }
        }
    }

    func tick() {   // not private only because SessionCoordinator is split across files: use it from its extensions, nowhere else
        store.tick(now: Date().timeIntervalSinceReferenceDate)
        focus.record(Array(store.sessions.values))
        applyRegistryNames()
        sync()
    }

    /// Names from Claude Code's own session registry: a rename only reaches the hooks with the
    /// next status line, the registry has it at once. When a session first shows up, then once a
    /// minute, for every Claude Code session (other agents have no entry there).
    func applyRegistryNames(only sessionID: String? = nil) {
        let candidates = store.sessions.values.filter { $0.agent == ClaudeCodePlugin.agentID && (sessionID == nil || $0.id == sessionID) }
        guard !candidates.isEmpty else { return }
        let registry = ClaudeSessionRegistry.entries(in: ClaudeSessionRegistry.directory(home: CubiPaths.home.path))
        for info in candidates {
            // Only a name the user typed (/rename). Claude Code's own derived names (`proj-32`)
            // would replace the status line's better name and match no tab title.
            guard let name = ClaudeSessionRegistry.entry(for: info.id, in: registry)?.userName, name != info.name else { continue }
            store.setName(name, for: info.id)
            CubiLog.write("name session=\(info.id.prefix(8)) \(info.name) → \(name) (registry)")
        }
    }

    func applyTiming() {   // not private only because SessionCoordinator is split across files: use it from its extensions, nowhere else
        store.sleepAfter = timing.sleepAfter
        store.restAfter = timing.restAfter
        CubiLog.write("timing sleepAfter=\(timing.sleepMinutes)m restAfter=\(SleepTiming.restLabel(timing.restHours))")
    }
}
