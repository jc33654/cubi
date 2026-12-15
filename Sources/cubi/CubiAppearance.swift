import AppKit
import CubiKit

/// Puts Settings → 顯示 → 外觀 on the whole app (AppearanceMode decides; this only reads, sets, logs).
@MainActor
enum CubiAppearance {
    static let key = "appearanceMode"

    /// What is chosen (a value this Cubi does not know: the system's).
    static var current: AppearanceMode { AppearanceMode.resolve(stored: UserDefaults.standard.string(forKey: key)).mode }

    static func apply() {
        let resolved = AppearanceMode.resolve(stored: UserDefaults.standard.string(forKey: key))
        resolved.logLine.map(CubiLog.write)
        NSApp.appearance = resolved.mode.appearanceName.flatMap { NSAppearance(named: NSAppearance.Name($0)) }
    }

    static func set(_ mode: AppearanceMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: key)
        apply()
    }
}
