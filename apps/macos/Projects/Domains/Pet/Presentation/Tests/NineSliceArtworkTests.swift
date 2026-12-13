import AppKit
import Testing
@testable import PetPresentation

/// macOS 14 drew `resizable(capInsets:)` caps at about half size (summary 회복·대표로, PC buttons, field windows),
/// even with one point per pixel. Nine-slice art is drawn by the app at the target size, in DS pixels, and shown
/// with plain `resizable()` like the party cards that render the same art correctly there.
@MainActor
struct NineSliceArtworkTests {
    private final class Anchor {}
    private var bundle: Bundle { Bundle(for: Anchor.self) }

    private func bitmap(_ image: NSImage?) throws -> NSBitmapImageRep {
        let image = try #require(image)
        return try #require(image.representations.first as? NSBitmapImageRep)
    }

    private func same(_ a: NSBitmapImageRep, _ ax: Int, _ ay: Int, _ b: NSBitmapImageRep, _ bx: Int, _ by: Int) -> Bool {
        guard let p = a.colorAt(x: ax, y: ay)?.usingColorSpace(.sRGB), let q = b.colorAt(x: bx, y: by)?.usingColorSpace(.sRGB)
        else { return false }
        if p.alphaComponent < 0.01, q.alphaComponent < 0.01 { return true }
        return abs(p.alphaComponent - q.alphaComponent) < 0.01 && abs(p.redComponent - q.redComponent) < 0.01
            && abs(p.greenComponent - q.greenComponent) < 0.01 && abs(p.blueComponent - q.blueComponent) < 0.01
    }

    /// The summary's 회복 button (80×36 pt) from the 24×32 `pc-button`: 40×18 DS pixels whose 8-pixel corners are
    /// the art's own, so the 2-pixel dark border and the shaded bottom keep their size.
    @Test func summaryButtonKeepsTheArtsCornersAndBorder() throws {
        let art = try #require(PartyPokemonSummaryView.image("pc-button", bundle: bundle))
        let source = try bitmap(art)
        let drawn = try bitmap(HGSS.nineSlice(art, size: CGSize(width: 80, height: 36), inset: 8))
        #expect(drawn.pixelsWide == 40 && drawn.pixelsHigh == 18)
        for y in 0..<8 {
            for x in 0..<8 {
                #expect(same(drawn, x, y, source, x, y), "top left (\(x),\(y))")
                #expect(same(drawn, 32 + x, 10 + y, source, 16 + x, 24 + y), "bottom right (\(x),\(y))")
            }
        }
        // The middle row and column repeat the art's middle: border, cream fill, border.
        for x in 0..<40 { #expect(same(drawn, x, 9, source, x < 8 ? x : x >= 32 ? x - 16 : 12, 16), "middle row \(x)") }
    }

    @Test func fieldWindowFrameKeepsItsTiles() throws {
        let url = try #require(bundle.url(forResource: "field-window", withExtension: "png", subdirectory: "HGSSFieldWindowArtwork")
            ?? bundle.url(forResource: "field-window", withExtension: "png"))
        let art = try #require(NSImage(contentsOf: url))
        let source = try bitmap(art)
        let drawn = try bitmap(HGSS.nineSlice(art, size: CGSize(width: 120, height: 80), inset: 8))
        #expect(drawn.pixelsWide == 60 && drawn.pixelsHigh == 40)
        let w = source.pixelsWide, h = source.pixelsHigh
        for y in 0..<8 {
            for x in 0..<8 {
                #expect(same(drawn, x, y, source, x, y), "top left (\(x),\(y))")
                #expect(same(drawn, 52 + x, 32 + y, source, w - 8 + x, h - 8 + y), "bottom right (\(x),\(y))")
            }
        }
    }
}
