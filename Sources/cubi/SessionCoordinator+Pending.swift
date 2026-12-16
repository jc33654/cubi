import AppKit
import CubiKit

/// The requests waiting on the island: a terminal that answered first, and the user's decisions. Moved from SessionCoordinator.swift as it was, line for line (9f974e1's :284-356); the
/// declarations marked so are internal only because the coordinator spans several files.
extension SessionCoordinator {
    // MARK: - Transcript watching (terminal decisions that do not cancel the hook)

    func startWatchingIfNeeded() {   // not private only because SessionCoordinator is split across files: use it from its extensions, nowhere else
        guard watchTimer == nil, !watchers.isEmpty else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollTranscripts() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchTimer = timer
    }

    private func pollTranscripts() {
        var settled: [String] = []
        for request in pending {
            guard var w = watchers[request.id] else { continue }
            if w.settled(toolUseID: request.toolUseID) { settled.append(request.sessionID) } else { watchers[request.id] = w }
        }
        for id in settled {
            CubiLog.write("transcript moved on: session=\(id.prefix(8))")
            withdraw(sessionID: id, outcome: .handledElsewhere)
        }
        if !settled.isEmpty { sync() }
        if watchers.isEmpty {
            watchTimer?.invalidate()
            watchTimer = nil
        }
    }

    // MARK: - Decisions from the island

    func decide(_ id: UUID, _ decision: Decision) {   // not private only because SessionCoordinator is split across files: use it from its extensions, nowhere else
        guard let i = pending.firstIndex(where: { $0.id == id }) else { return }
        let request = pending.remove(at: i)
        watchers.removeValue(forKey: request.id)
        let outcome: SessionStore.PendingOutcome
        let canonical: CanonicalReply?
        switch decision {
        case .allow: canonical = .allow
        case .always: canonical = .always
        case .deny: canonical = .deny(message: "Denied from Cubi")
        case .answers(let a): canonical = .answers(a)
        case .deferToTerminal: canonical = nil
        }
        if let canonical, let plugin = registry.plugin(for: request.agent),
           let line = plugin.reply(canonical, for: request.context) {
            request.connection.reply(line)
            switch canonical {
            case .allow, .always: outcome = .allowed
            case .deny: outcome = .denied
            case .answers: outcome = .answered
            }
        } else {
            if canonical == nil {
                CubiLog.write("deferred to terminal: session=\(request.sessionID.prefix(8))")
                // Only a PreToolUse question is followed by a PermissionRequest for the same
                // tool, which must then be left to the terminal as well.
                if case .question(_, _, .preToolUse) = request.kind { deferredQuestions[request.sessionID] = Date() }
            } else {
                CubiLog.write("plugin \(request.agent) has no reply for \(decision); leaving it to the agent")
            }
            request.connection.close()
            outcome = .handledElsewhere
        }
        CubiLog.write("decided \(outcome): session=\(request.sessionID.prefix(8))")
        store.resolvePending(request.sessionID, outcome: outcome)
        sync()
        switch outcome {
        case .allowed: Sounds.play(.allow)
        case .denied: Sounds.play(.deny)
        case .answered: Sounds.play(.answer)
        case .handledElsewhere: break
        }
    }
}
