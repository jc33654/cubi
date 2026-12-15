import Foundation

/// Settings → 顯示 → 外觀: light or dark for all of Cubi's own windows (the island stays black). The
/// raw values are what is stored, so they never change.
public enum AppearanceMode: String, CaseIterable, Sendable {
    case system, light, dark

    public var displayName: String {
        switch self {
        case .system: "跟隨系統"
        case .light: "亮色"
        case .dark: "暗色"
        }
    }

    /// The AppKit appearance's name (NSAppearance.Name's raw value); nil: the system's.
    public var appearanceName: String? {
        switch self {
        case .system: nil
        case .light: "NSAppearanceNameAqua"
        case .dark: "NSAppearanceNameDarkAqua"
        }
    }

    /// What `stored` (the defaults value; nil: never set) means. A value this Cubi does not know is
    /// the system's, said in `logLine`.
    public static func resolve(stored: String?) -> (mode: AppearanceMode, logLine: String?) {
        guard let stored else { return (.system, nil) }
        if let mode = AppearanceMode(rawValue: stored) { return (mode, nil) }
        return (.system, "appearance: unknown appearanceMode \(String(reflecting: stored)), following the system")
    }
}
