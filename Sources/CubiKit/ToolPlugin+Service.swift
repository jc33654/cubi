import Foundation

// `service` (stable since 0.4): one program Cubi starts and keeps running while the plugin is on. Its
// stdin and stdout are Cubi's channel to it, so it takes no arguments. Its argv is its own, not a
// name in `commands`: a Cubi that does not know `service` (0.2.0 and older) only warns about the key
// and has no way to start it, from a panel or `cubi --tool-run`.
extension ToolPlugin {
    public struct Service: Sendable, Equatable {
        /// argv, resolved like a command's: an absolute executable, then arguments.
        public var run: [String]
        public var restart: Restart
        /// What the program may ask Cubi for on stdout; anything else it prints is dropped.
        public var events: Set<ServiceEvent>
    }

    public enum Restart: String, Sendable, Equatable, CaseIterable {
        /// Start it again after it dies (exit other than 0, or a signal); exit 0 means it stopped on purpose.
        case onFailure = "on-failure"
        case never
    }

    public enum ServiceEvent: String, Sendable, Equatable, CaseIterable {
        case notice, present, state, log, reply, companion
    }

    static func parseService(_ s: JSONValue, baseDirectory: String, home: String) throws -> Service {
        guard s.object != nil else { throw LoadError.badField("service", "要是物件") }
        guard let raw = s["run"] else { throw LoadError.missingField("service.run") }
        // Stricter than `commands.<action>.run`: an entry that is not a string is an error, not dropped.
        guard let items = raw.array, !items.isEmpty else { throw LoadError.badField("service.run", "要是非空的字串陣列") }
        let run = items.compactMap(\.string)
        guard run.count == items.count, !run[0].isEmpty else { throw LoadError.badField("service.run", "要是非空的字串陣列") }
        guard run[0].contains("/") || run[0] == "~" else {
            throw LoadError.badField("service.run", "執行檔要是路徑（絕對、~ 或相對插件目錄，不能只寫名字）")
        }
        if let word = run.first(where: { placeholder($0) != nil }) {
            throw LoadError.badField("service.run", "不能用 \(word)：背景服務沒有參數（stdin 是 Cubi 跟它溝通用的）")
        }
        let argv = [absolutePath(pluginPath(run[0], base: baseDirectory), base: baseDirectory, home: home)]
            + run.dropFirst().map { pluginPath($0, base: baseDirectory) }
        var restart = Restart.onFailure
        if let raw = s["restart"] {
            guard let r = raw.string.flatMap(Restart.init(rawValue:)) else {
                throw LoadError.badField("service.restart", "只能是 \(Restart.allCases.map(\.rawValue).joined(separator: "、"))")
            }
            restart = r
        }
        guard let list = s["events"]?.array else { throw LoadError.missingField("service.events") }
        var events: Set<ServiceEvent> = []
        var named: Set<String> = []
        for (i, e) in list.enumerated() {
            guard let name = e.string else { throw LoadError.badField("service.events[\(i)]", "要是字串") }
            guard named.insert(name).inserted else { throw LoadError.badField("service.events[\(i)]", "「\(name)」重複了") }
            // A name from a newer Cubi is left out (a warning, unknownServiceEvents), not the whole plugin.
            if let event = ServiceEvent(rawValue: name) { events.insert(event) }
        }
        guard !events.isEmpty else {
            throw LoadError.badField("service.events", "至少要列一種這個 Cubi 認得的：\(ServiceEvent.allCases.map(\.rawValue).joined(separator: "、"))")
        }
        return Service(run: argv, restart: restart, events: events)
    }

    /// The warnings for `service.events` names this Cubi does not know: a newer Cubi's, or a typo.
    /// Those are left out and the rest of the plugin loads.
    static func unknownServiceEvents(_ m: JSONValue) -> [String] {
        (m["service"]?["events"]?.array ?? []).enumerated().compactMap { i, e in
            guard let name = e.string, ServiceEvent(rawValue: name) == nil else { return nil }
            return "不認得的背景服務事件 service.events[\(i)]「\(ServiceProtocol.quoted(name))」（比這個 Cubi 新，或拼錯了），略過；認得的是 \(ServiceEvent.allCases.map(\.rawValue).joined(separator: "、"))"
        }
    }

    /// What Cubi runs for the service, in the plugin's directory like every command.
    public var serviceInvocation: Invocation? {
        guard let service else { return nil }
        return Invocation(executable: service.run[0], arguments: Array(service.run.dropFirst()), stdin: nil, reveal: false, directory: directory)
    }
}
