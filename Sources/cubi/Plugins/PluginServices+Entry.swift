import Foundation
import CubiKit

// PluginServices' two nested types: what the settings page says about a service, and one service's run.
// Moved from PluginServices.swift as they were.

extension PluginServices {
    struct Status: Equatable {
        enum Tone { case good, warning, danger, neutral }
        var text: String
        var tone: Tone
    }

    /// One plugin's service; internal so the panel's calls (PluginServices+Panel) reach it.
    final class Entry {
        let tool: ToolPlugin
        let spec: ToolPlugin.Service
        var policy: ServiceRestartPolicy
        var process: ServiceProcess?
        var token = UUID()
        var startedAt = ContinuousClock.now
        /// Cubi asked it to end: that end is not a failure.
        var stopping = false
        var relaunchAfterStop = false
        var restart: Task<Void, Never>?
        var reader = ServiceLineReader()
        var lines = ServiceRateLimit(count: ServiceProtocol.linesPerSecond, per: .seconds(1))
        var logs = ServiceRateLimit(count: ServiceProtocol.logsPerMinute, per: .seconds(60))
        var problems = ServiceRateLimit(count: PluginServices.problemsPerMinute, per: .seconds(60))
        var notices = ServiceRateLimit(count: 1, per: ServiceProtocol.noticeInterval)
        var tail = ServiceTail()
        var state: JSONValue?
        var nextCall = 0
        var calls: [Int: CheckedContinuation<CallResult, Never>] = [:]
        var replyBudget = ServiceReplyBudget()

        init(tool: ToolPlugin, spec: ToolPlugin.Service) {
            self.tool = tool
            self.spec = spec
            policy = ServiceRestartPolicy(restart: spec.restart)
        }
    }
}
