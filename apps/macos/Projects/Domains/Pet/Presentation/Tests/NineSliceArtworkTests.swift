import AppKit
import Testing
@testable import PetPresentation

/// macOS 14 drew `resizable(capInsets:)` frames with thin borders (summary 회복·대표로, PC buttons, field windows)
/// when the art was doubled by setting `NSImage.size` over a 1× bitmap. Nine-slice art must have one point per pixel.
@MainActor
struct NineSliceArtworkTests {
    private final class Anchor {}
    private var bundle: Bundle { Bundle(for: Anchor.self) }

    private func expectOnePointPerPixel(_ image: NSImage?, width: Int, height: Int) throws {
        let image = try #require(image)
        let bitmap = try #require(image.representations.first as? NSBitmapImageRep)
        #expect(image.representations.count == 1)
        #expect(bitmap.pixelsWide == width && bitmap.pixelsHigh == height)
        #expect(image.size == NSSize(width: width, height: height))
    }

    @Test func fieldWindowFrameHasOnePointPerPixel() throws {
        let source = try #require(bundle.url(forResource: "field-window", withExtension: "png", subdirectory: "HGSSFieldWindowArtwork")
            ?? bundle.url(forResource: "field-window", withExtension: "png")).path
        let original = try #require(NSImage(contentsOfFile: source))
        try expectOnePointPerPixel(HGSSFieldWindowFrame.image(bundle), width: Int(HGSS.ds(original.size.width)),
                                   height: Int(HGSS.ds(original.size.height)))
    }

    @Test func pcButtonIsEnlargedWithCrispPixels() throws {
        let button = try #require(PartyPokemonSummaryView.image("pc-button", bundle: bundle))
        let enlarged = HGSS.dsPixelArt(button)
        try expectOnePointPerPixel(enlarged, width: 48, height: 64)
        // Nearest neighbour: each DS pixel becomes a 2×2 block of the same colour.
        let source = try #require(button.representations.first as? NSBitmapImageRep)
        let bitmap = try #require(enlarged?.representations.first as? NSBitmapImageRep)
        for (x, y) in [(0, 0), (1, 1), (5, 12), (23, 31)] {
            let colour = source.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
            for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                let pixel = bitmap.colorAt(x: x * 2 + dx, y: y * 2 + dy)?.usingColorSpace(.sRGB)
                #expect(pixel?.alphaComponent == colour?.alphaComponent, "(\(x),\(y))")
                if (colour?.alphaComponent ?? 0) > 0.99 {
                    #expect(abs((pixel?.redComponent ?? 0) - (colour?.redComponent ?? 0)) < 0.01, "(\(x),\(y))")
                }
            }
        }
    }
}
