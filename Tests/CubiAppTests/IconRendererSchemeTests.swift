import Testing
import SwiftUI
@testable import cubi

// `--render-island --color-scheme` must really reach what it draws: through the one entry point the island
// renders use (IconRenderer.scheme), text in the default colour comes out different light and dark. If
// it did not, every island picture would match light and dark whatever the island holds.

@MainActor
private func png(_ scheme: ColorScheme?) throws -> Data {
    let renderer = ImageRenderer(content: IconRenderer.scheme(Text("Cubi A").font(.system(size: 20)).padding(8), scheme))
    renderer.scale = 2
    let image = try #require(renderer.nsImage)
    let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
    return try #require(rep.representation(using: .png, properties: [:]))
}

@MainActor
@Test func theOverrideReachesTextInTheDefaultColour() throws {
    let light = try png(.light), dark = try png(.dark)
    #expect(light != dark)
    // Each one is the same picture every time: the difference is the scheme, not noise.
    #expect(try png(.light) == light && png(.dark) == dark)
}
