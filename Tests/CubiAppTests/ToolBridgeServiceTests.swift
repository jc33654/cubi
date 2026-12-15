import Foundation
import Testing
import WebKit
@testable import cubi
@testable import CubiKit

// A panel's `service.call` and `service.state` as the page sends them: a script message handed to
// ToolBridge (no web view; the message's body is what the page posted), answered through the reply
// handler. The services are ServiceRig's real /bin/sh scripts. And the script that hands an open panel
// a new state (`cubiservicestate`), as ToolPanel runs it in the page.

/// What `window.webkit.messageHandlers.cubi.postMessage(body)` hands the bridge.
private final class PostedMessage: WKScriptMessage {
    private let posted: Any
    init(_ posted: Any) {
        self.posted = posted
        super.init()
    }
    override var body: Any { posted }
}

/// The bridge's answers, in the order they came.
@MainActor
private final class Replies {
    var all: [(reply: Any?, error: String?)] = []
    func handler() -> @MainActor (Any?, String?) -> Void { { [self] reply, error in all.append((reply, error)) } }
    var last: [String: Any]? { all.last?.reply as? [String: Any] }
}

@MainActor
private func ask(_ bridge: ToolBridge, _ replies: Replies, _ body: [String: Any]) {
    bridge.userContentController(WKUserContentController(), didReceive: PostedMessage(body), replyHandler: replies.handler())
}

/// Answers each `call` with a `reply` carrying the call's id as `out`.
private let echoCalls = #"""
while IFS= read -r l; do
  case "$l" in *'"type":"call"'*)
    id=$(printf '%s' "$l" | sed 's/.*"id":\([0-9]*\).*/\1/')
    printf '{"type":"reply","id":%s,"ok":true,"out":%s}\n' "$id" "$id";;
  esac
done
"""#

@MainActor
@Suite(.serialized)
struct ToolBridgeServiceTests {
    /// `service.state`: `{ok: true, state}`, null before the first `state` and the latest after it.
    @Test func serviceStateAnswersTheLatestStateOrNull() async throws {
        let r = try ServiceRig("bridge-state", events: ["state"], script: #"""
        while IFS= read -r l; do case "$l" in *hello*) echo '{"type":"state","data":{"n":7}}';; esac; done
        """#)
        defer { r.cleanUp() }
        let bridge = ToolBridge(isEnabled: { true }, services: { r.services })
        // Unwrapped first: assigned straight to the optional `tool`, #require would check an optional of
        // an optional, which is never nil.
        let tool = try #require(r.registry.tools.first)
        bridge.tool = tool
        let replies = Replies()
        ask(bridge, replies, ["action": "service.state", "args": [String]()])
        #expect(replies.last?["ok"] as? Bool == true && replies.last?["state"] is NSNull)

        r.start()
        try await r.waitFor { r.services.state(of: "bridge-state") != nil }
        ask(bridge, replies, ["action": "service.state", "args": [String]()])
        #expect(replies.last?["ok"] as? Bool == true)
        #expect((replies.last?["state"] as? [String: Any])?["n"] as? Double == 7)
    }

    /// `service.call`: the action goes to the service as a `call`; its `reply` comes back as `{ok, out, err}`.
    @Test func serviceCallGetsTheServicesReply() async throws {
        let r = try ServiceRig("bridge-call", events: ["reply"], script: echoCalls)
        defer { r.cleanUp() }
        let bridge = ToolBridge(isEnabled: { true }, services: { r.services })
        // Unwrapped first: assigned straight to the optional `tool`, #require would check an optional of
        // an optional, which is never nil.
        let tool = try #require(r.registry.tools.first)
        bridge.tool = tool
        r.start()
        try await r.waitFor { r.services.entries["bridge-call"]?.process != nil }
        let replies = Replies()
        ask(bridge, replies, ["action": "service.call", "args": ["ping", #"{"x":1}"#]])
        try await r.waitFor { !replies.all.isEmpty }
        #expect(replies.last?["ok"] as? Bool == true && replies.last?["out"] as? Double == 1 && replies.last?["err"] as? String == "")
        #expect(replies.all.last?.error == nil)
    }

    /// Refused, as `{ok: false, out: null, err}` and never a rejected promise: no `service` in the
    /// manifest, no service running, `args` not a list of strings.
    @Test func whatServiceCallsAreRefusedAndHow() throws {
        let r = try ServiceRig("bridge-refused", events: ["reply"], script: echoCalls)
        defer { r.cleanUp() }
        let tool = try #require(r.registry.tools.first)
        var withoutService = tool
        withoutService.service = nil
        let cases: [(ToolPlugin, PluginServices?, [String: Any], String)] = [
            (withoutService, r.services, ["action": "service.state", "args": [String]()], "manifest 沒有 service"),
            (withoutService, r.services, ["action": "service.call", "args": ["ping"]], "manifest 沒有 service"),
            (tool, nil, ["action": "service.state", "args": [String]()], "背景服務沒有在跑"),
            (tool, r.services, ["action": "service.call", "args": "ping"], "args 要是字串陣列：動作，以及可選的 JSON 物件字串"),
        ]
        for (plugin, services, body, err) in cases {
            let bridge = ToolBridge(isEnabled: { true }, services: { services })
            bridge.tool = plugin
            let replies = Replies()
            ask(bridge, replies, body)
            #expect(replies.all.count == 1 && replies.all[0].error == nil, "\(body)")
            #expect(replies.last?["ok"] as? Bool == false && replies.last?["out"] is NSNull && replies.last?["err"] as? String == err, "\(body)")
        }
    }

    /// The script an open panel runs for a new state: a `cubiservicestate` event whose detail is the state.
    @Test func theStateScriptDispatchesTheEventWithTheStateAsDetail() throws {
        let state = JSONValue.object(["who": .string("甲 \"乙\" </script>"), "n": .number(2)])
        let script = try #require(ToolPanel.serviceStateScript(state))
        let prefix = "window.dispatchEvent(new CustomEvent('cubiservicestate', {detail: ", suffix = "}));"
        #expect(script.hasPrefix(prefix) && script.hasSuffix(suffix))
        let detail = String(script.dropFirst(prefix.count).dropLast(suffix.count))
        #expect(try JSONDecoder().decode(JSONValue.self, from: Data(detail.utf8)) == state)
        #expect(ToolPanel.serviceStateScript(.null) == prefix + "null" + suffix)
    }
}
