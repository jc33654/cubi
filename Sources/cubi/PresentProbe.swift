import AppKit
import CubiKit

/// `cubi --probe-present '<present line>'`: the real overlay for one `present`, as a service would get
/// it, with no plugin, no service and nothing written to the settings. Prints what Cubi would answer
/// the service (`presented`, then `confirmed` for a sticky one) and when the card went, then exits:
/// 0 shown and gone (or confirmed), 1 not shown, 2 a line Cubi refuses, 3 a sticky one not confirmed
/// within `stickyTimeout` seconds, 4 not the `make probe` build. For trying the overlay on one Mac:
/// click-through, 確認, focus.
@MainActor
enum PresentProbe {
    static let stickyTimeout = 120.0
    /// Tick for noticing the card has gone.
    static let tick = 0.05
    /// The only bundle id it runs under: `make probe` embeds Packaging/probe-Info.plist. Any other cubi
    /// (a plain `swift build` has no Info.plist and checks in as an ordinary app, which takes focus;
    /// Cubi.app shares the user's settings and permissions) stops before NSApplication exists.
    static let bundleID = "cc.dotdot.cubi.scratch-probe"

    static func run(_ line: String) -> Never {
        guard Bundle.main.bundleIdentifier == bundleID else {
            FileHandle.standardError.write(Data("cubi: --probe-present runs only from `make probe` (bundle id \(bundleID)); this cubi's is \(Bundle.main.bundleIdentifier ?? "none")\n".utf8))
            exit(4)
        }
        guard case .success(.present(let request)) = ServiceProtocol.event(Data(line.utf8), allowed: [.present]) else {
            FileHandle.standardError.write(Data("cubi: Cubi would refuse this present: \(line)\n".utf8))
            exit(2)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Sounds.prewarm()
        let overlay = ServiceOverlay()
        let start = Date()
        let sender = ServiceOverlay.Sender(id: "probe", name: "探針") {
            print(ServiceProtocol.confirmed(id: request.id), terminator: "")
            print("confirmed after \(since(start))")
            exit(0)
        }
        let failure = overlay.show(request, from: sender)
        print(ServiceProtocol.presented(id: request.id, failure: failure), terminator: "")
        guard failure == nil else { exit(1) }
        var bubbleSaid = false
        Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { _ in
            MainActor.assumeIsolated {
                if let panel = overlay.panel, let bubble = overlay.waiting?.bubble, !bubble.isNull, !bubbleSaid {
                    bubbleSaid = true
                    print("bubble \(rect(bubble)) in panel \(rect(panel.frame))")
                }
                if overlay.panel == nil {
                    print("closed after \(since(start))")
                    exit(0)
                }
                if request.sticky, Date().timeIntervalSince(start) > stickyTimeout {
                    print("timeout: not confirmed within \(Int(stickyTimeout))s")
                    exit(3)
                }
            }
        }
        app.run()
        exit(0)
    }

    private static func since(_ start: Date) -> String { String(format: "%.2fs", Date().timeIntervalSince(start)) }

    private static func rect(_ r: CGRect) -> String {
        "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))×\(Int(r.height))"
    }
}
