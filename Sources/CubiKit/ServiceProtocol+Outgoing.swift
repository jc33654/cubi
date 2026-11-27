import Foundation

extension ServiceProtocol {
    // MARK: - Cubi to the service

    /// The first line Cubi writes, with what it can do (`features`).
    public static func hello() -> String {
        line(["type": .string("hello"), "protocol": .number(Double(version)), "features": .array(features.map(JSONValue.string))])
    }

    /// A panel's `service.call`, passed on.
    public static func call(id: Int, action: String, args: JSONValue?) -> String {
        var o: [String: JSONValue] = ["type": .string("call"), "id": .number(Double(id)), "action": .string(action)]
        o["args"] = args
        return line(o)
    }

    /// The answer to `present`: drawn, or why not (`presentFailures`).
    public static func presented(id: Int, failure: String?) -> String {
        var o: [String: JSONValue] = ["type": .string("presented"), "id": .number(Double(id)), "ok": .bool(failure == nil)]
        o["reason"] = failure.map(JSONValue.string)
        return line(o)
    }

    /// A `sticky` present's 確認 was clicked (same id): the user has seen it.
    public static func confirmed(id: Int) -> String {
        line(["type": .string("confirmed"), "id": .number(Double(id))])
    }

    private static func line(_ o: [String: JSONValue]) -> String { PluginIO.encode(JSONValue.object(o)) + "\n" }
}
