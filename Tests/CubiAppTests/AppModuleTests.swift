import AppKit
import Testing
@testable import cubi

// What every test here relies on: importing the app module runs none of main.swift's top level, which
// would set up NSApplication (and, unbundled, take the user's focus). Tests here never touch
// NSApplication.shared, open windows, or read or write UserDefaults.standard.

@MainActor
@Test func importingTheAppRunsNoneOfMainSwift() {
    // main.swift makes NSApplication.shared before anything else it does; NSApp is nil until someone does.
    #expect(NSApp == nil)
    // A symbol from the app module, so this test is sure to link it.
    #expect(ToolRunner.hookTimeout == 20)
}
