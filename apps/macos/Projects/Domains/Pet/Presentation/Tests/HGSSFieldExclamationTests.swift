import AppKit
import SwiftUI
import Testing
@testable import PetPresentation

private final class FieldEmoteResources: NSObject {}

@MainActor
struct HGSSFieldExclamationTests {
    @Test func originalTextureHasTransparentMarginsAndRendersWholeTailOnLightAndDark() throws {
        let bundle = Bundle(for: FieldEmoteResources.self)
        let url = try #require(bundle.url(forResource: "hgss-field-exclamation", withExtension: "png"))
        let source = try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
        #expect(source.pixelsWide == 16 && source.pixelsHigh == 16)
        for edge in 0..<16 {
            #expect(source.colorAt(x: edge, y: 0)?.alphaComponent == 0)
            #expect(source.colorAt(x: edge, y: 15)?.alphaComponent == 0)
            #expect(source.colorAt(x: 0, y: edge)?.alphaComponent == 0)
            #expect(source.colorAt(x: 15, y: edge)?.alphaComponent == 0)
        }
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
        let output = root.appendingPathComponent("build/ux-review/pet-drag-alert")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for white in [false, true] {
            let view = HGSSFieldExclamation().environment(\.hgssAssetBundle, bundle)
                .padding(6).background(white ? Color.white : Color.black)
            let renderer = ImageRenderer(content: view); renderer.scale = 2
            let cg = try #require(renderer.cgImage)
            #expect(cg.width == 88 && cg.height == 88)
            let bitmap = NSBitmapImageRep(cgImage: cg)
            let background = try #require(bitmap.colorAt(x: 0, y: 0))
            #expect(abs(background.redComponent - (white ? 1 : 0)) < 0.01)
            var changed = 0
            for y in 0..<88 { for x in 0..<88 {
                let color = try #require(bitmap.colorAt(x: x, y: y))
                if abs(color.redComponent - background.redComponent) + abs(color.greenComponent - background.greenComponent) + abs(color.blueComponent - background.blueComponent) > 0.05 {
                    changed += 1
                    // The 32-point image sits inside 6-point padding at scale 2.
                    // Source alpha margins are checked above; raster edges vary by host.
                    #expect((12..<76).contains(x) && (12..<76).contains(y))
                }
            } }
            #expect(changed > 300)
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: output.appendingPathComponent(white ? "original-alert-white.png" : "original-alert-dark.png"))
        }
    }
}
