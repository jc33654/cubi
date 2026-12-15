import Foundation
import Testing
@testable import cubi
@testable import CubiKit

// A service's run as Cubi sees it from outside: panel calls and their replies, which run a confirmation
// goes to, what the settings page says when it ends or cannot start. Same real /bin/sh services and
// scratch folders as PluginServicesWiringTests (ServiceRig).

/// Answers each `call` with a `reply` carrying the call's own id, after `flood` log lines.
private func replier(flood: Int) -> String {
    #"""
    while IFS= read -r l; do
      printf '%s\n' "$l" >> in.$$
      case "$l" in *'"type":"call"'*)
        i=0; while [ $i -lt \#(flood) ]; do echo '{"type":"log","text":"flood"}'; i=$((i+1)); done
        id=$(printf '%s' "$l" | sed 's/.*"id":\([0-9]*\).*/\1/')
        printf '{"type":"reply","id":%s,"ok":true,"out":%s}\n' "$id" "$id";;
      esac
    done
    """#
}

@MainActor
@Suite(.serialized)
struct PluginServicesRunTests {
    /// Each call gets the next id (1, 2), and its reply goes through even past ten lines a second.
    @Test func callsAreNumberedAndAReplyGetsThroughAFlood() async throws {
        let r = try ServiceRig("run-calls", events: ["log", "reply"], script: replier(flood: 15))
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.inputs().first?.isEmpty == false }
        let first = await r.services.call("run-calls", action: "ping", args: nil)
        let second = await r.services.call("run-calls", action: "ping", args: nil)
        #expect(first.ok && first.out == .number(1) && first.err == nil)
        #expect(second.ok && second.out == .number(2) && second.err == nil)
    }

    /// A reply to an id nobody waits for is dropped (and logged); a call still waiting when the service
    /// ends is answered with a failure.
    @Test func anUnknownReplyIsDroppedAndAWaitingCallFailsWhenTheServiceEnds() async throws {
        let r = try ServiceRig("run-ends", events: ["reply"], script: #"""
        while IFS= read -r l; do
          case "$l" in *'"type":"call"'*) echo '{"type":"reply","id":99,"ok":true,"out":null}'; sleep 0.3; exit 0;; esac
        done
        """#)
        defer { r.cleanUp() }
        r.start()
        try await r.waitFor { r.services.entries["run-ends"]?.process != nil }
        let result = await r.services.call("run-ends", action: "ping", args: nil)
        #expect(!result.ok && result.err == "背景服務結束了")
        try await r.waitFor { r.log().contains { $0.contains("reply 的 id 99") } }
    }

    /// The `confirmed` of a sticky present goes to the run that sent it, and never to a later one.
    @Test func aConfirmationGoesOnlyToTheRunThatAskedForIt() async throws {
        let r = try ServiceRig("run-sticky", events: ["present"], script: #"""
        echo '{"type":"present","id":7,"effect":"knock","from":"甲","sticky":true}'
        """# + "\n" + keepStdin)
        defer { r.cleanUp() }
        let confirmed = ServiceProtocol.confirmed(id: 7).trimmingCharacters(in: .newlines)
        r.start()
        try await r.waitFor { r.presents.count == 1 }
        r.senders[0].confirm()
        try await r.waitFor { r.inputs().first?.contains(confirmed) == true }

        #expect(await r.services.stopAndWait("run-sticky"))
        r.services.finishRemoving("run-sticky")
        r.services.sync()
        try await r.waitFor { r.presents.count == 2 && r.inputs().count == 2 }
        r.senders[0].confirm()                                              // the first run's card: not this run's
        try await Task.sleep(for: .milliseconds(300))
        #expect(r.inputs()[1].contains(confirmed) == false)
        r.senders[1].confirm()
        try await r.waitFor { r.inputs()[1].contains(confirmed) }
    }

    /// The settings page: red when it fails and is not restarted, yellow when it ends by itself at once.
    @Test func theSettingsPageIsRedOnFailureAndYellowOnAQuickStop() async throws {
        let failing = try ServiceRig("run-fails", events: ["log"], restart: "never", script: "exit 1")
        defer { failing.cleanUp() }
        failing.start()
        try await failing.waitFor { failing.registry.serviceStatus["run-fails"]?.tone == .danger }

        let quick = try ServiceRig("run-quick", events: ["log"], script: "exit 0")
        defer { quick.cleanUp() }
        quick.start()
        try await quick.waitFor { quick.registry.serviceStatus["run-quick"]?.tone == .warning }
    }

    /// Without the call that makes a service answer for its own permissions it does not start, and the
    /// settings page says why in red.
    @Test func withoutTheDisclaimItIsNotStartedAndTheSettingsPageSaysWhyInRed() async throws {
        let r = try ServiceRig("run-nodisclaim", events: ["log"], script: keepStdin, disclaim: nil)
        defer { r.cleanUp() }
        r.start()
        let why = try #require(ServiceProcess.StartError.noDisclaim.errorDescription)
        #expect(r.registry.serviceStatus["run-nodisclaim"] == PluginServices.Status(text: why, tone: .danger))
        #expect(r.services.entries["run-nodisclaim"] == nil)
    }
}
