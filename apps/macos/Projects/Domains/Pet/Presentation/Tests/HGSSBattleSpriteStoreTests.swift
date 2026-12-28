import AppKit
import ImageIO
import Testing
@testable import PetPresentation

@MainActor
struct HGSSBattleSpriteStoreTests {
    private final class BundleMarker {}

    private var resources: Bundle { Bundle(for: BundleMarker.self) }

    @Test func productionAssetsUseDistinctBackArtAndOriginalAnimatedCanvas() throws {
        let back = try #require(HGSSBattleSpriteStore.image(name: "Charizard", back: true, bundle: resources))
        let front = try #require(HGSSBattleSpriteStore.image(name: "Charizard", back: false, bundle: resources))
        #expect(back.size == NSSize(width: 80, height: 80))
        #expect(front.size == NSSize(width: 80, height: 80))
        #expect(front.tiffRepresentation != back.tiffRepresentation)
        #expect(HGSSBattleSpriteStore.image(name: "Missing species", back: false, bundle: resources) == nil)
        let repeatFrame = HGSSBattleSpriteStore.image(name: "Charizard", back: false, tick: 0, bundle: resources)
        #expect(repeatFrame?.tiffRepresentation == front.tiffRepresentation)
    }

    @Test func battleTicksDoNotRestartEntryAnimation() throws {
        let base = try #require(HGSSBattleSpriteStore.image(name: "Mewtwo", back: false, tick: 0, bundle: resources))
        for tick in [12, 30, 54, 120, 600] {
            let image = try #require(HGSSBattleSpriteStore.image(name: "Mewtwo", back: false, tick: tick, bundle: resources))
            #expect(image.tiffRepresentation == base.tiffRepresentation)
        }
    }

    @Test func visibleFeetIgnoreOriginalTransparentCanvasPadding() throws {
        let image = try #require(HGSSBattleSpriteStore.image(name: "Charizard", back: true, bundle: resources))
        let row = HGSSBattleSpriteStore.footRow(image)
        #expect(row > 0 && row <= image.size.height)
        #expect(HGSSBattleSpriteStore.footRow(image) == row)
    }

    @Test func footRowIsTheLastRowMoreThanATenthOpaque() throws {
        func image(_ alphas: [UInt8]) throws -> NSImage {
            var pixels = alphas.flatMap { [0, 0, 0, $0] as [UInt8] }
            let context = try #require(CGContext(data: &pixels, width: 1, height: alphas.count, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            return NSImage(cgImage: try #require(context.makeImage()), size: NSSize(width: 2, height: alphas.count * 2))
        }
        #expect(HGSSBattleSpriteStore.footRow(try image([255, 0, 26, 25, 0])) == 6)
        #expect(HGSSBattleSpriteStore.footRow(try image([255, 0, 0, 0, 0])) == 2)
        #expect(HGSSBattleSpriteStore.footRow(try image([0, 0, 0])) == 6)
    }

    /// The battle scene measures the feet before a palette fade.
    @Test func aPaletteTintKeepsTheFeet() throws {
        let image = try #require(HGSSBattleSpriteStore.image(name: "Charizard", back: false, bundle: resources))
        let tinted = HGSSSpritePalette.image(image, tint: 31, amount: 0.5)
        #expect(tinted !== image)
        #expect(HGSSBattleSpriteStore.footRow(tinted) == HGSSBattleSpriteStore.footRow(image))
    }

    @Test func absentBackArtReturnsNilEvenWhenFrontArtExists() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".bundle")
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appending(path: "Contents/Resources")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": "com.pokeailday.test." + UUID().uuidString, "CFBundlePackageType": "BNDL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: root.appending(path: "Contents/Info.plist"))
        let source = try #require(resources.url(forResource: "hgss-front-006", withExtension: "png"))
        try FileManager.default.copyItem(at: source, to: directory.appending(path: "hgss-front-006.png"))
        let fixture = try #require(Bundle(url: root))
        #expect(HGSSBattleSpriteStore.image(name: "Charizard", back: false, bundle: fixture) != nil)
        #expect(HGSSBattleSpriteStore.image(name: "Charizard", back: true, bundle: fixture) == nil)
    }

    private var menuIcons: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../App/Resources/PokemonMenuIcons").standardized
    }

    @Test func everyJohtoSpeciesHasPetMiniAndBattlePictures() {
        for dex in 152...251 {
            let battle = String(format: "%03d", dex)
            let names = ["\(dex)", "\(dex)-shiny", "menu-\(dex)-shiny", "hgss-front-\(battle)", "hgss-back-\(battle)"]
            for name in names {
                #expect(resources.url(forResource: name, withExtension: "png") != nil, "\(name)")
            }
            // The test bundle ships only a few plain menu icons, so read the plain one from the app resources like ShinyPetSpriteTests.
            #expect(FileManager.default.fileExists(atPath: menuIcons.appendingPathComponent("menu-\(dex).png").path), "menu-\(dex)")
        }
    }

    @Test func all251FrontAndBackAssetsDecodeAndPublicFrameBoundsRemainValid() throws {
        for dex in 1...251 {
            for role in ["front", "back", "front-animated"] {
                let name = "hgss-\(role)-" + String(format: "%03d", dex)
                let url = try #require(resources.url(forResource: name, withExtension: "png"))
                let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
                let first = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
                let cached = try #require(SpriteAnimation.load(name: name, directory: "BattleSprites", bundle: resources))
                #expect(cached.image(tick: 0).size == NSSize(width: first.width, height: first.height))
                if role == "front-animated" {
                    #expect(CGImageSourceGetCount(source) > 1)
                    for index in 0..<CGImageSourceGetCount(source) {
                        let frame = try #require(CGImageSourceCreateImageAtIndex(source, index, nil))
                        #expect(frame.width == first.width)
                        #expect(frame.height == first.height)
                    }
                } else {
                    #expect(CGImageSourceGetCount(source) == 1)
                    #expect(first.width == 80 && first.height == 80)
                }
            }
        }
    }

    /// Drawn bounds use the bitmap's pixel size: an 8×4-pixel image drawn at 4×2 points with only two columns drawn
    /// (counting drawn columns would make each pixel 2 points wide, the 2026-12-17 pet icon slip).
    @Test func drawnBoundsMeasureVisiblePixelsInImagePoints() throws {
        func image(drawing pixels: [(Int, Int)]) throws -> NSImage {
            let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 4,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
            for x in 0..<8 { for y in 0..<4 { bitmap.setColor(NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 0), atX: x, y: y) } }
            for (x, y) in pixels { bitmap.setColor(NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), atX: x, y: y) }
            let image = NSImage(size: NSSize(width: 4, height: 2))
            image.addRepresentation(bitmap)
            return image
        }

        let measured = HGSSBattleSpriteStore.drawnBounds(try image(drawing: [(2, 1), (3, 1)]))
        #expect(measured == CGRect(x: 1, y: 0.5, width: 1, height: 0.5))
        #expect(HGSSBattleSpriteStore.drawnBounds(try image(drawing: [])) == nil)
    }
}
