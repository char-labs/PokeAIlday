import AppKit
import Testing
@testable import PetPresentation

private final class BattleBackdropResources: NSObject {}
struct HGSSBattleBackdropTests {
    @MainActor @Test func originalDayTextureRetainsFullHardwareMapAndPalette() throws {
        let bundle = Bundle(for: BattleBackdropResources.self)
        let image = try #require(HGSSBattleBackdrop.texture(bundle: bundle))
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(cg.width == 512 && cg.height == 256)
        #expect(try pixel(image, x: 0, y: 0) == [66, 239, 255, 255])
        #expect(try pixel(image, x: 128, y: 128) == [115, 222, 107, 255])
        #expect(try pixel(image, x: 255, y: 191)[3] == 0)
        #expect(HGSSBattleBackdrop.texture(bundle: bundle) === image)
    }
    @MainActor @Test func nativeViewportDoesNotRescaleMapAndUsesSourceBackdropZero() throws {
        let bundle = Bundle(for: BattleBackdropResources.self)
        let image = try #require(HGSSBattleBackdrop.image(bundle: bundle))
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(cg.width == 256 && cg.height == 192)
        #expect(image.size == CGSize(width: 512, height: 384))
        #expect(try pixel(image, x: 192, y: 88) == [74, 189, 107, 255])
        #expect(try pixel(image, x: 64, y: 136) == [99, 214, 132, 255])
        #expect(try pixel(image, x: 64, y: 150) == [74, 189, 107, 255])
        #expect(try pixel(image, x: 255, y: 191) == [0, 0, 0, 255])
        #expect(HGSSBattleBackdrop.image(bundle: bundle) === image)
    }
    @MainActor @Test func battleBackgroundContainsRelocatedPlatformsAndRetainsIntroObjectArtwork() throws {
        let bundle = Bundle(for: BattleBackdropResources.self)
        let background = try #require(HGSSBattleBackdrop.backgroundImage(bundle: bundle))
        let platforms = try #require(HGSSBattleBackdrop.platformsImage(bundle: bundle))
        // BattleSystem_SetBackground relocates OBJ texels into BG3 before move playback.
        #expect(try pixel(background, x: 192, y: 88) == [74, 189, 107, 255])
        #expect(try pixel(platforms, x: 192, y: 88) == [74, 189, 107, 255])
        #expect(try pixel(platforms, x: 64, y: 136) == [99, 214, 132, 255])
        #expect(try pixel(platforms, x: 0, y: 0) == [0, 0, 0, 0])
        #expect(HGSSBattleBackdrop.backgroundImage(bundle: bundle) === background)
        #expect(HGSSBattleBackdrop.platformsImage(bundle: bundle) === platforms)
    }

    private func pixel(_ image: NSImage, x: Int, y: Int) throws -> [UInt8] {
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        var rgba = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let rendered = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: cg.width, height: cg.height,
                bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height)); return true
        }
        #expect(rendered)
        let index = (y * cg.width + x) * 4
        return Array(rgba[index..<index + 4])
    }
}
