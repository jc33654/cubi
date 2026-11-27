import Testing
import Foundation
@testable import CubiKit

// What Cubi tells a service it can do (`hello`'s `features`) and the parts of the protocol that
// go with them: `sticky` on a present, the `companion` event, Cubi's `confirmed`. Inputs: lines made
// by PluginIO.encode (the app's own JSON writer) or by ServiceProtocol's own encoders; every value
// is a constant from the code (the event names, the palette's size, the protocol version) or one
// past it.

private typealias P = ServiceProtocol
private let all = Set(ToolPlugin.ServiceEvent.allCases)

private func event(_ o: [String: JSONValue], allowed: Set<ToolPlugin.ServiceEvent> = all) -> Result<P.Event, P.Problem> {
    P.event(Data(PluginIO.encode(JSONValue.object(o)).utf8), allowed: allowed)
}
private func s(_ x: String) -> JSONValue { .string(x) }
private func n(_ x: Double) -> JSONValue { .number(x) }
private let present: [String: JSONValue] = ["type": s("present"), "id": n(3), "effect": s("knock"), "from": s("knock")]

@Test func helloSaysTheProtocolAndWhatThisCubiCanDo() throws {
    #expect(P.hello() == "{\"features\":[],\"protocol\":\(P.version),\"type\":\"hello\"}\n")
    let hello = try JSONDecoder().decode(JSONValue.self, from: Data(P.hello().utf8))
    #expect(hello["features"] == .array(P.features.map(JSONValue.string)))
    // Each feature comes with its drawing: none of them is offered yet.
    #expect(P.features.isEmpty)
}

@Test func aPresentIsStickyOnlyWhenItSaysSo() {
    #expect(event(present) == .success(.present(P.Present(id: 3, effect: "knock", from: "knock"))))
    #expect(event(present.merging(["sticky": .bool(false)]) { $1 }) == .success(.present(P.Present(id: 3, effect: "knock", from: "knock"))))
    #expect(event(present.merging(["sticky": .bool(true)]) { $1 }) == .success(.present(P.Present(id: 3, effect: "knock", from: "knock", sticky: true))))
    for bad: JSONValue in [s("true"), n(1), .null] {
        #expect(event(present.merging(["sticky": bad]) { $1 }) == .failure(.badField("sticky", "要是 true 或 false")))
    }
}

@Test func confirmedAnswersAStickyPresentById() {
    #expect(P.confirmed(id: 3) == "{\"id\":3,\"type\":\"confirmed\"}\n")
}

@Test func companionShowsOrHidesWithAPaletteColor() throws {
    let last = Double(SessionPalette.colors.count - 1)
    #expect(event(["type": s("companion"), "show": .bool(true)]) == .success(.companion(show: true, color: nil)))
    #expect(event(["type": s("companion"), "show": .bool(false)]) == .success(.companion(show: false, color: nil)))
    #expect(event(["type": s("companion"), "show": .bool(true), "color": n(0)]) == .success(.companion(show: true, color: 0)))
    #expect(event(["type": s("companion"), "show": .bool(true), "color": n(last)]) == .success(.companion(show: true, color: Int(last))))
    #expect(try event(["type": s("companion"), "show": .bool(true)]).get().kind == .companion)

    let colorProblem = P.Problem.badField("color", "要是 0–\(SessionPalette.colors.count - 1) 的整數（島上機器人調色盤的編號）")
    for bad: JSONValue in [n(last + 1), n(-1), n(0.5), s("0")] {
        #expect(event(["type": s("companion"), "show": .bool(true), "color": bad]) == .failure(colorProblem))
    }
    #expect(event(["type": s("companion")]) == .failure(.badField("show", "必填")))
    #expect(event(["type": s("companion"), "show": s("yes")]) == .failure(.badField("show", "要是 true 或 false")))
    // Like every event: dropped unless the manifest lists it.
    #expect(event(["type": s("companion"), "show": .bool(true)], allowed: all.subtracting([.companion])) == .failure(.notDeclared("companion")))
}
