import Testing
@testable import CubiKit

// Settings → 顯示 → 外觀's values. Inputs: AppearanceMode's cases and AppKit's appearance names.

@Test func appearanceModesStoredValuesNeverChange() {
    // In the user's defaults: renaming one would put everyone who chose it back on the system's.
    #expect(AppearanceMode.allCases.map(\.rawValue) == ["system", "light", "dark"])
}

@Test func eachModeIsTheAppearanceItSays() {
    #expect(AppearanceMode.system.appearanceName == nil)
    // NSAppearance.Name.aqua's and .darkAqua's raw values (AppKit's), written out: CubiKit has no AppKit.
    #expect(AppearanceMode.light.appearanceName == "NSAppearanceNameAqua")
    #expect(AppearanceMode.dark.appearanceName == "NSAppearanceNameDarkAqua")
    #expect(AppearanceMode.allCases.map(\.displayName) == ["跟隨系統", "亮色", "暗色"])
}

@Test func whatIsStoredIsReadBackAndAnythingElseFollowsTheSystem() {
    for mode in AppearanceMode.allCases {
        let resolved = AppearanceMode.resolve(stored: mode.rawValue)
        #expect(resolved.mode == mode && resolved.logLine == nil, "\(mode)")
    }
    // Never set: the system's, nothing to say.
    #expect(AppearanceMode.resolve(stored: nil).mode == .system && AppearanceMode.resolve(stored: nil).logLine == nil)
    // Set to something this Cubi does not know (a later version's, a typo, another case): the system's, and said.
    for unknown in ["", "Dark", "sepia", " light"] {
        let resolved = AppearanceMode.resolve(stored: unknown)
        #expect(resolved.mode == .system, "\(unknown)")
        #expect(resolved.logLine == "appearance: unknown appearanceMode \(String(reflecting: unknown)), following the system")
    }
}
