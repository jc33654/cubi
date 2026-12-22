import Foundation
import Testing
@testable import cubi
@testable import CubiKit

// What Cubi does with each line a service sends (PluginServices.take), on real services: /bin/sh scripts
// in a scratch plugin folder that print the lines a test gives them and keep what Cubi writes to their
// stdin in `in.<pid>`. A scratch HOME for them and for cubi.log, a defaults suite of this file's own;
// notice and present are closures that record. Nothing here reads or writes UserDefaults.standard, the
// real plugins folder or Cubi.

/// One plugin `id` whose service runs `script` (sh) with these `events`, started by a PluginServices.
@MainActor
final class ServiceRig {
    static let suiteName = "cc.dotdot.cubi.tests.app-wiring"
    let id: String
    let root: URL
    let folder: URL
    let defaults: UserDefaults
    let registry: PluginRegistry
    var services: PluginServices!
    var notices: [[String]] = []
    var presents: [ServiceProtocol.Present] = []
    var senders: [ServiceOverlay.Sender] = []
    /// What `present` answers: nil (drawn), "busy" or "unavailable".
    var presentAnswer: String?
    var states: [JSONValue] = []
    /// What `companion` was given: plugin id, its name, show, color.
    var companions: [(id: String, name: String, show: Bool, color: Int?)] = []
    /// cubi.log's size when this rig was made: only what comes after is this run's (the log outlives runs).
    private let logStart: UInt64

    /// `features`: nil gives PluginServices none, so it keeps its own default.
    init(_ id: String, name: String? = nil, events: [String], restart: String = "never", script: String,
         features: [String]? = nil,
         disclaim: ServiceProcess.Disclaim? = ServiceProcess.systemDisclaim) throws {
        self.id = id
        let fm = FileManager.default
        root = fm.temporaryDirectory.appendingPathComponent("app-tests-" + UUID().uuidString)
        folder = root.appendingPathComponent("plugins/\(id)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("home"), withIntermediateDirectories: true)
        logStart = (try? fm.attributesOfItem(atPath: CubiLog.path))?[.size] as? UInt64 ?? 0
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        let sh = folder.appendingPathComponent("svc.sh")
        try Data(("#!/bin/sh\n" + script + "\n").utf8).write(to: sh)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sh.path)
        let list = events.map { "\"\($0)\"" }.joined(separator: ", ")
        let manifest = """
        {"schema": 1, "kind": "tool", "id": "\(id)", "name": "\(name ?? id)", "panel": {"file": "index.html"},
         "commands": {"date": {"run": ["/bin/date"]}},
         "service": {"run": ["$plugin/svc.sh"], "restart": "\(restart)", "events": [\(list)]}}
        """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        registry = PluginRegistry(defaults: defaults, directory: root.appendingPathComponent("plugins"))
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = root.appendingPathComponent("home").path
        let notice: ([String], String?) -> Void = { [unowned self] lines, _ in notices.append(lines) }
        let present: (ServiceProtocol.Present, ServiceOverlay.Sender) -> String? = { [unowned self] request, sender in
            presents.append(request)
            senders.append(sender)
            return presentAnswer
        }
        let companion: (String, String, Bool, Int?) -> Void = { [unowned self] in companions.append(($0, $1, $2, $3)) }
        services = if let features {
            PluginServices(registry: registry, notice: notice, present: present, companion: companion, features: features,
                           restartDelay: { _ in .milliseconds(50) }, environment: env, disclaim: disclaim)
        } else {
            PluginServices(registry: registry, notice: notice, present: present, companion: companion,
                           restartDelay: { _ in .milliseconds(50) }, environment: env, disclaim: disclaim)
        }
        services.onState = { [unowned self] _, state in states.append(state) }
        registry.setServiceOn(id, true)
    }

    func start() { services.sync() }

    /// Lines written to the service's stdin, per run (file `in.<pid>`), oldest run first.
    func inputs() -> [[String]] {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("in.") }
            .sorted { ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
                    < ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
        return files.map { ((try? String(contentsOf: $0, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    }

    /// cubi.log's lines about this plugin's service, since this rig was made.
    func log() -> [String] {
        guard let handle = FileHandle(forReadingAtPath: CubiLog.path) else { return [] }
        defer { try? handle.close() }
        try? handle.seek(toOffset: logStart)
        let data = (try? handle.readToEnd()) ?? Data()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).filter { $0.contains("service \(id)") }
    }

    func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(condition())
    }

    func cleanUp() {
        services.stopAll()
        defaults.removePersistentDomain(forName: Self.suiteName)
        try? FileManager.default.removeItem(at: root)
    }
}

/// `in.$$` gets every line Cubi writes to the service.
let keepStdin = #"while IFS= read -r l; do printf '%s\n' "$l" >> in.$$; done"#

@MainActor
@Suite(.serialized)
struct PluginServicesWiringTests {
    /// A test run logs to a file of its own in the temporary folder, never to any ~/Library/Logs/cubi.log,
    /// whether or not HOME was changed (12-14: a run without a scratch HOME wrote 446 lines into the real one).
    @Test func aTestRunNeverWritesTheRealLog() {
        #expect(CubiLog.path.hasPrefix(FileManager.default.temporaryDirectory.path))
        #expect(!CubiLog.path.contains("/Library/Logs/"))
        #expect(CubiLog.path.hasSuffix("cubi-tests-\(getpid()).log"))
    }

    @Test func helloIsTheFirstLineAndTheServiceHasCubiBin() async throws {
        let r = try ServiceRig("wire-hello", events: ["log"], script: "printenv CUBI_BIN > bin\n" + keepStdin)
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.inputs().first?.isEmpty == false }
        #expect(r.inputs().first?.first == ServiceProtocol.hello().trimmingCharacters(in: .newlines))
        try await r.waitFor { FileManager.default.fileExists(atPath: r.folder.appendingPathComponent("bin").path) }
        #expect(try String(contentsOf: r.folder.appendingPathComponent("bin"), encoding: .utf8) == ToolRunner.cubiBinary + "\n")
    }

    /// A type the manifest did not list, or no type Cubi knows: nothing is shown, a line is logged.
    @Test func undeclaredAndUnknownTypesAreDroppedAndLogged() async throws {
        let r = try ServiceRig("wire-types", events: ["log"], script: #"""
        printf '%s\n' '{"type":"notice","title":"x"}' '{"type":"bogus"}' '{"type":"log","text":"done"}'
        """# + "\n" + keepStdin)
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.log().contains { $0.hasSuffix(": done") } }
        #expect(r.notices.isEmpty)
        #expect(r.log().contains { $0.contains("notice 沒有列在 service.events") })
        #expect(r.log().contains { $0.contains("不認得的 type「bogus」") })
    }

    /// Lines it gets wrong are logged five a minute at most (reference.md).
    @Test func problemsAreLoggedFiveAMinute() async throws {
        #expect(PluginServices.problemsPerMinute == 5)
        let r = try ServiceRig("wire-problems", events: ["log"], script: #"""
        i=0; while [ $i -lt 8 ]; do echo '{"type":"bogus"}'; i=$((i+1)); done
        echo '{"type":"log","text":"done"}'
        """# + "\n" + keepStdin)
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.log().contains { $0.hasSuffix(": done") } }
        #expect(r.log().filter { $0.contains("不認得的 type") }.count == 5)
    }

    /// Ten lines a second: the eleventh and on are dropped (and that is logged).
    @Test func tenLinesASecondAndTheRestDropped() async throws {
        let r = try ServiceRig("wire-rate", events: ["log"], script: #"""
        i=1; while [ $i -le 12 ]; do echo "{\"type\":\"log\",\"text\":\"n$i\"}"; i=$((i+1)); done
        """# + "\n" + keepStdin)
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.log().contains { $0.contains("一秒超過 10 行") } }
        try await Task.sleep(for: .milliseconds(200))
        let said = r.log().compactMap { $0.split(separator: ": ").last.map(String.init) }.filter { $0.hasPrefix("n") }
        #expect(said == (1...10).map { "n\($0)" })
    }

    /// One notice per five seconds: the second is not shown.
    @Test func aSecondNoticeWithinFiveSecondsIsNotShown() async throws {
        let r = try ServiceRig("wire-notice", events: ["notice", "log"], script: #"""
        printf '%s\n' '{"type":"notice","title":"第一則"}' '{"type":"notice","title":"第二則"}' '{"type":"log","text":"done"}'
        """# + "\n" + keepStdin)
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.log().contains { $0.hasSuffix(": done") } }
        #expect(r.notices == [ServiceProtocol.noticeLines(title: "第一則", plugin: "wire-notice")])
        #expect(r.log().contains { $0.contains("notice 太密") })
    }

    /// A present that breaks a rule is refused whole: not shown, no `presented`. One shown while another
    /// is up gets `presented` with `busy`.
    @Test func aBrokenPresentGetsNoAnswerAndABusyOneSaysSo() async throws {
        let r = try ServiceRig("wire-present", events: ["present"], script: #"""
        printf '%s\n' '{"type":"present","id":1,"effect":"knock","from":"甲","seconds":"2"}' '{"type":"present","id":2,"effect":"knock","from":"甲"}'
        """# + "\n" + keepStdin)
        defer { r.cleanUp() }
        r.presentAnswer = "busy"
        r.start()
        try await r.waitFor { (r.inputs().first ?? []).contains { $0.contains("presented") } }
        try await Task.sleep(for: .milliseconds(200))
        #expect(r.presents.map(\.id) == [2])
        let answers = (r.inputs().first ?? []).filter { $0.contains("presented") }
        #expect(answers == [ServiceProtocol.presented(id: 2, failure: "busy").trimmingCharacters(in: .newlines)])
    }

    /// The latest `state` is kept for the panel; when the service ends it goes, and the panel is told null.
    @Test func theLatestStateIsKeptAndGoesWhenTheServiceEnds() async throws {
        let r = try ServiceRig("wire-state", events: ["state"], script: #"""
        printf '%s\n' '{"type":"state","data":{"a":1}}' '{"type":"state","data":{"a":2}}'
        sleep 0.5
        """#)
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.services.state(of: "wire-state") == .object(["a": .number(2)]) }
        try await r.waitFor { r.services.entries["wire-state"]?.process == nil }   // ended (the entry may stay for its status)
        #expect(r.services.state(of: "wire-state") == nil)
        #expect(r.states.suffix(2) == [.object(["a": .number(2)]), .null])
    }

    /// A Cubi that leaves `companion` out of what it offers (0.3): a companion line is not handed to the
    /// desktop cat, a line is logged.
    @Test func notOfferedACompanionLineIsDroppedAndLogged() async throws {
        let r = try ServiceRig("wire-comp-off", events: ["companion", "log"], script: #"""
        printf '%s\n' '{"type":"companion","show":true}' '{"type":"log","text":"done"}'
        """# + "\n" + keepStdin, features: ["face", "sticky"])
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.log().contains { $0.hasSuffix(": done") } }
        #expect(r.companions.isEmpty)
        #expect(r.log().contains { $0.contains("features 沒有 companion") })
    }

    /// Offered: the line reaches the cat with the plugin's id, its name, show and color, and nothing is logged about it.
    @Test func offeredACompanionLineReachesTheCat() async throws {
        let r = try ServiceRig("wire-comp-on", name: "Comp Name", events: ["companion", "log"], script: #"""
        printf '%s\n' '{"type":"companion","show":true,"color":3}' '{"type":"companion","show":false}' '{"type":"log","text":"done"}'
        """# + "\n" + keepStdin, features: ["face", "sticky", "companion"])
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.log().contains { $0.hasSuffix(": done") } }
        try #require(r.companions.count == 2)
        #expect(r.companions[0] == ("wire-comp-on", "Comp Name", true, 3))
        #expect(r.companions[1] == ("wire-comp-on", "Comp Name", false, nil))
        #expect(!r.log().contains { $0.contains("companion") })
    }

    /// Offered or not, a companion line without `show` goes the way every broken line goes.
    @Test func aBrokenCompanionLineIsLoggedAndNotHandedOn() async throws {
        let r = try ServiceRig("wire-comp-bad", events: ["companion", "log"], script: #"""
        printf '%s\n' '{"type":"companion","color":3}' '{"type":"log","text":"done"}'
        """# + "\n" + keepStdin, features: ["face", "sticky", "companion"])
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.log().contains { $0.hasSuffix(": done") } }
        #expect(r.companions.isEmpty)
        #expect(r.log().contains { $0.contains("show") && $0.contains("必填") })
    }

    /// This Cubi offers the cat: with the features it was built with, a companion line reaches the cat.
    @Test func withTheFeaturesItOffersACompanionLineReachesTheCat() async throws {
        let r = try ServiceRig("wire-comp-default", events: ["companion", "log"], script: #"""
        printf '%s\n' '{"type":"companion","show":true,"color":5}' '{"type":"log","text":"done"}'
        """# + "\n" + keepStdin)
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.log().contains { $0.hasSuffix(": done") } }
        try #require(r.companions.count == 1)
        #expect(r.companions[0] == ("wire-comp-default", "wire-comp-default", true, 5))
    }

    /// Given no features, the gate reads the very list `hello` sends, so the two cannot disagree.
    @Test func theDefaultFeaturesAreTheOnesHelloSends() throws {
        let r = try ServiceRig("wire-comp-default", events: ["log"], script: keepStdin)
        defer { r.cleanUp() }
        #expect(r.services.features == ServiceProtocol.features)
    }
}
