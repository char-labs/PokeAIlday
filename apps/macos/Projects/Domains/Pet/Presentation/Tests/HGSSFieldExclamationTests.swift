import AppKit
import SwiftUI
import Testing
@testable import PetPresentation

private final class FieldEmoteResources: NSObject {}

@MainActor
struct HGSSFieldExclamationTests {
    @Test func followsTheSpriteSilhouetteAndStaysInTheTopTrailingInset() {
        let side = HGSSFieldExclamation.side, inset = HGSSFieldExclamation.inset
        // No sprite: the top-trailing inset.
        #expect(HGSSFieldExclamation.origin(silhouette: [], columnWidth: 1, surfaceWidth: 144) == CGPoint(x: 144 - inset.trailing - side, y: inset.top))
        // A small sprite ending at x 100 with its top at y 90: the frame overhangs it and the bubble's
        // visible bottom (frame bottom minus the 1.5pt margin) rests 15pt above the pixels under it (rounded down).
        let small = (60..<100).map { CGPoint(x: CGFloat($0), y: 90) }
        #expect(HGSSFieldExclamation.origin(silhouette: small, columnWidth: 1, surfaceWidth: 144) == CGPoint(x: 100 - side / 2, y: 90 - 15 - 23))
        // A wide, tall sprite is clamped into the inset instead of leaving the surface.
        let big = (10..<140).map { CGPoint(x: CGFloat($0), y: 20) }
        #expect(HGSSFieldExclamation.origin(silhouette: big, columnWidth: 1, surfaceWidth: 144) == CGPoint(x: 144 - inset.trailing - side, y: inset.top))
    }

    @Test func longLowTailDoesNotMoveTheAlertAwayFromTheUpperSilhouette() {
        let upper = (36..<58).map { CGPoint(x: CGFloat($0), y: 60) }
        let tail = (80..<120).map { CGPoint(x: CGFloat($0), y: 93) }
        for (scale, width): (CGFloat, CGFloat) in [(1, 144), (0.5, 84)] {
            let scaledUpper = upper.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
            let full = scaledUpper + tail.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
            let origin = HGSSFieldExclamation.origin(silhouette: full, columnWidth: scale, surfaceWidth: width, gap: 9)
            let withoutTail = HGSSFieldExclamation.origin(silhouette: scaledUpper, columnWidth: scale, surfaceWidth: width, gap: 9)
            #expect(origin == withoutTail)
            #expect(origin.x + HGSSFieldExclamation.side / 2 == 58 * scale)
        }
    }

    @Test func highThinTailDoesNotOverrideTheBodyAnchor() throws {
        let context = try #require(CGContext(data: nil, width: 48, height: 48, bitsPerComponent: 8, bytesPerRow: 192,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.clear(CGRect(x: 0, y: 0, width: 48, height: 48))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 12, y: 5, width: 13, height: 23))
        context.fill(CGRect(x: 38, y: 38, width: 6, height: 3))
        let frame = try #require(context.makeImage())
        let image = NSImage(cgImage: frame, size: CGSize(width: 48, height: 48))
        let columns = HGSSBattleSpriteStore.columnTops(image)
        let body = HGSSBattleSpriteStore.encounterBodyColumns(image)
        #expect(columns.contains { $0.x >= 38 })
        #expect(body.allSatisfy { (12..<25).contains($0.x) })
        let origin = HGSSFieldExclamation.origin(silhouette: columns, body: body, columnWidth: 1, surfaceWidth: 84)
        #expect((19...25).contains(origin.x + HGSSFieldExclamation.side / 2))
    }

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
            #expect(cg.width == 72 && cg.height == 72)
            let bitmap = NSBitmapImageRep(cgImage: cg)
            let background = try #require(bitmap.colorAt(x: 0, y: 0))
            #expect(abs(background.redComponent - (white ? 1 : 0)) < 0.01)
            var changed = 0
            for y in 0..<72 { for x in 0..<72 {
                let color = try #require(bitmap.colorAt(x: x, y: y))
                if abs(color.redComponent - background.redComponent) + abs(color.greenComponent - background.greenComponent) + abs(color.blueComponent - background.blueComponent) > 0.05 {
                    changed += 1
                    // The 24-point image sits inside 6-point padding at scale 2.
                    // Source alpha margins are checked above; raster edges vary by host.
                    #expect((12..<60).contains(x) && (12..<60).contains(y))
                }
            } }
            #expect(changed > 170)
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: output.appendingPathComponent(white ? "original-alert-white.png" : "original-alert-dark.png"))
        }
    }
}
