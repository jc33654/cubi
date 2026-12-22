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
    #expect(P.hello() == "{\"features\":[\"face\",\"sticky\",\"companion\"],\"protocol\":\(P.version),\"type\":\"hello\"}\n")
    let hello = try JSONDecoder().decode(JSONValue.self, from: Data(P.hello().utf8))
    #expect(hello["features"] == .array(P.features.map(JSONValue.string)))
    // Each feature comes with its drawing: the face, sticky and the desktop cat are all drawn.
    #expect(P.features == ["face", "sticky", "companion"])
    #expect(P.effects.contains("face"))
}

@Test func aFaceStaysUpAtLeastFourSeconds() {
    // Inputs: ServiceProtocol.presentSeconds' ends, its default (no seconds), faceMinSeconds itself,
    // and 1e300 (kept to the top as any number is).
    let face = present.merging(["effect": s("face")]) { $1 }
    func seconds(_ line: [String: JSONValue]) -> Double? {
        guard case .success(.present(let p)) = event(line) else { return nil }
        return p.seconds
    }
    #expect(P.faceMinSeconds == 4)
    #expect(seconds(face) == P.faceMinSeconds)
    for (asked, shown) in [(1.0, 4.0), (2, 4), (4, 4), (5.5, 5.5), (10, 10), (1e300, 10)] {
        #expect(seconds(face.merging(["seconds": n(asked)]) { $1 }) == shown)
    }
    // Only the face: a knock keeps what it asks.
    #expect(seconds(present) == P.defaultPresentSeconds)
    #expect(seconds(present.merging(["seconds": n(1)]) { $1 }) == 1)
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
