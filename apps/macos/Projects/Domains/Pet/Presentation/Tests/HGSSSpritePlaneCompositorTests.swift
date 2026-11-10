import AppKit
import Testing
@testable import PetPresentation

@MainActor
struct HGSSSpritePlaneCompositorTests {
    private func image(_ pixels: [UInt8], width: Int, height: Int) throws -> NSImage {
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let cg = try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        return NSImage(cgImage: cg, size: CGSize(width: width, height: height))
    }
    private func pixel(_ image: NSImage, x: Int, y: Int) throws -> [Int] {
        let data = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: data))
        var rgba = [Int](repeating: 0, count: 4)
        bitmap.getPixel(&rgba, atX: x, y: y)
        return rgba
    }
    private let quad = [CGPoint(x: 0, y: 0), .init(x: 4, y: 0), .init(x: 4, y: 4), .init(x: 0, y: 4)]

    @Test func coefficientsSaturateIndependentlyAndAddRatherThanNormalize() {
        #expect(HGSSSpritePlaneCompositor.blend(source: 62, destination: 0, alphaA: 15, alphaB: 16) == 58)
        #expect(HGSSSpritePlaneCompositor.blend(source: 62, destination: 63, alphaA: 15, alphaB: 16) == 63)
        #expect(HGSSSpritePlaneCompositor.blend(source: 62, destination: 0, alphaA: 31, alphaB: 0) == 62)
        #expect(HGSSSpritePlaneCompositor.blend(source: 0, destination: 63, alphaA: 0, alphaB: 31) == 63)
    }

    @Test func fiveBitBackgroundChannelsAreRetained() throws {
        #expect(HGSSSpritePlaneCompositor.blend(source: 1, destination: 0, alphaA: 8, alphaB: 0) == 1)
        // The display keeps 5 bits per channel: 8 is one 5-bit step.
        let background = try image([8, 0, 0, 255], width: 1, height: 1)
        let black = try image([0, 0, 0, 255], width: 1, height: 1)
        let result = try #require(HGSSSpritePlaneCompositor.render(base: background,
            commands: [.init(image: black, corners: quad, alphaA: 0, alphaB: 16)]))
        #expect(try pixel(result, x: 0, y: 0) == [8, 0, 0, 255])
    }

    @Test func transparentTexelsSkipAndKinesisCoefficientsPreserveFullBackgroundChannel() throws {
        let background = try image([0, 255, 0, 255], width: 1, height: 1)
        let sprite = try image([0, 0, 0, 0, 255, 0, 0, 255, 0, 0, 0, 0, 255, 0, 0, 255], width: 2, height: 2)
        let result = try #require(HGSSSpritePlaneCompositor.render(base: background,
            commands: [.init(image: sprite, corners: quad, alphaA: 15, alphaB: 16)]))
        #expect(try pixel(result, x: 0, y: 0) == [0, 255, 0, 255])
        #expect(try pixel(result, x: 1, y: 0) == [238, 255, 0, 255]) // (31 * 15) >> 4 = 29
        #expect(result.size == CGSize(width: 512, height: 384))
    }

    @Test func mirroredAffineQuadUsesNearestTextureCoordinates() throws {
        let background = try image([0, 255, 0, 255], width: 1, height: 1)
        let sprite = try image([0, 0, 0, 0, 255, 0, 0, 255], width: 2, height: 1)
        let mirror = [CGPoint(x: 4, y: 0), .init(x: 0, y: 0), .init(x: 0, y: 4), .init(x: 4, y: 4)]
        let result = try #require(HGSSSpritePlaneCompositor.render(base: background,
            commands: [.init(image: sprite, corners: mirror, alphaA: 16, alphaB: 0)]))
        #expect(try pixel(result, x: 0, y: 0) == [255, 0, 0, 255])
        #expect(try pixel(result, x: 1, y: 0) == [0, 255, 0, 255])
    }

    @Test func onlyTopOBJBlendsAgainstTheBackground() throws {
        let background = try image([0, 255, 0, 255], width: 1, height: 1)
        let red = try image([255, 0, 0, 255], width: 1, height: 1)
        let blue = try image([0, 0, 255, 255], width: 1, height: 1)
        let result = try #require(HGSSSpritePlaneCompositor.render(base: background, commands: [
            .init(image: red, corners: quad, alphaA: 8, alphaB: 16),
            .init(image: blue, corners: quad, alphaA: 8, alphaB: 8)
        ]))
        #expect(try pixel(result, x: 0, y: 0) == [0, 121, 123, 255]) // (31 * 8) >> 4 = 15 in both channels
    }
    @Test func transparentTopOBJRevealsLowerOBJWithoutCumulativeBlend() throws {
        let background = try image([0, 255, 0, 255], width: 1, height: 1)
        let red = try image([255, 0, 0, 255], width: 1, height: 1)
        let top = try image([0, 0, 0, 0, 0, 0, 255, 255], width: 2, height: 1)
        let result = try #require(HGSSSpritePlaneCompositor.render(base: background, commands: [
            .init(image: red, corners: quad, alphaA: 16, alphaB: 0),
            .init(image: top, corners: quad, alphaA: 8, alphaB: 16)
        ]))
        #expect(try pixel(result, x: 0, y: 0) == [255, 0, 0, 255])
        #expect(try pixel(result, x: 1, y: 0) == [0, 255, 123, 255])
    }

    @Test func frontOBJMaskPreventsBehindOBJFromLeakingIntoBlendTarget() throws {
        let background = try image([0, 255, 0, 255], width: 1, height: 1)
        let red = try image([255, 0, 0, 255], width: 1, height: 1)
        let top = try image([0, 0, 0, 0, 0, 0, 255, 255], width: 2, height: 1)
        let result = try #require(HGSSSpritePlaneCompositor.render(base: background,
            commands: [.init(image: red, corners: quad, alphaA: 16, alphaB: 0)],
            occludingCommands: [.init(image: top, corners: quad, alphaA: 8, alphaB: 16)]))
        #expect(try pixel(result, x: 0, y: 0) == [255, 0, 0, 255])
        #expect(try pixel(result, x: 1, y: 0) == [0, 255, 0, 255])
    }

    @Test func horizontalMosaicUsesScreenPhaseAndKeepsTransparentDestinationTexels() throws {
        let background = try image([0, 0, 0, 255], width: 1, height: 1)
        let sprite = try image([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255], width: 4, height: 1)
        let offset = [CGPoint(x: 2, y: 0), .init(x: 10, y: 0), .init(x: 10, y: 2), .init(x: 2, y: 2)]
        let shifted = try #require(HGSSSpritePlaneCompositor.render(base: background,
            commands: [.init(image: sprite, corners: offset, alphaA: 16, alphaB: 0, mosaicSize: .init(width: 3, height: 1))]))
        #expect(try pixel(shifted, x: 1, y: 0) == [255, 0, 0, 255])
        #expect(try pixel(shifted, x: 2, y: 0) == [255, 0, 0, 255])
        #expect(try pixel(shifted, x: 3, y: 0) == [0, 0, 255, 255])
        #expect(try pixel(shifted, x: 4, y: 0) == [0, 0, 255, 255])
        let transparent = try image([255, 0, 0, 255, 0, 0, 0, 0, 0, 255, 0, 255, 255, 255, 255, 255], width: 4, height: 1)
        let repeated = try #require(HGSSSpritePlaneCompositor.render(base: background,
            commands: [.init(image: transparent, corners: [.zero, .init(x: 8, y: 0), .init(x: 8, y: 2), .init(x: 0, y: 2)],
                alphaA: 16, alphaB: 0, mosaicSize: .init(width: 2, height: 1))]))
        #expect(try pixel(repeated, x: 1, y: 0) == [0, 0, 0, 255])
    }

    @Test func verticalMosaicClampsTheFirstLatchedRowAtTheObjectTop() throws {
        let background = try image([0, 0, 0, 255], width: 1, height: 1)
        let sprite = try image([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255], width: 1, height: 4)
        let shifted = [CGPoint(x: 0, y: 2), .init(x: 2, y: 2), .init(x: 2, y: 10), .init(x: 0, y: 10)]
        let result = try #require(HGSSSpritePlaneCompositor.render(base: background,
            commands: [.init(image: sprite, corners: shifted, alphaA: 16, alphaB: 0, mosaicSize: .init(width: 1, height: 3))]))
        #expect(try pixel(result, x: 0, y: 1) == [255, 0, 0, 255])
        #expect(try pixel(result, x: 0, y: 2) == [255, 0, 0, 255])
        #expect(try pixel(result, x: 0, y: 3) == [0, 0, 255, 255])
    }

    @Test func nearerPriorityAndNonMosaicPixelsResetHorizontalLatch() throws {
        let background = try image([0, 0, 0, 255], width: 1, height: 1)
        let red = try image([255, 0, 0, 255], width: 1, height: 1)
        let blue = try image([0, 0, 255, 255], width: 1, height: 1)
        let full = [CGPoint.zero, CGPoint(x: 8, y: 0), .init(x: 8, y: 2), .init(x: 0, y: 2)]
        let one = [CGPoint(x: 2, y: 0), .init(x: 4, y: 0), .init(x: 4, y: 2), .init(x: 2, y: 2)]
        let mosaic = CGSize(width: 4, height: 1)
        let priority = try #require(HGSSSpritePlaneCompositor.render(base: background, commands: [
            .init(image: red, corners: full, alphaA: 16, alphaB: 0, mosaicSize: mosaic, bgPriority: 2),
            .init(image: blue, corners: one, alphaA: 16, alphaB: 0, mosaicSize: mosaic, bgPriority: 1)
        ]))
        #expect(try pixel(priority, x: 1, y: 0) == [0, 0, 255, 255])
        #expect(try pixel(priority, x: 2, y: 0) == [0, 0, 255, 255])
        let normal = try #require(HGSSSpritePlaneCompositor.render(base: background, commands: [
            .init(image: red, corners: full, alphaA: 16, alphaB: 0, mosaicSize: mosaic),
            .init(image: blue, corners: one, alphaA: 16, alphaB: 0)
        ]))
        #expect(try pixel(normal, x: 2, y: 0) == [255, 0, 0, 255])
    }

    @Test func objectWindowsUnionVisibleTexelsIgnoreMosaicAndHardClipBothSides() throws {
        let sprite = try image([255, 0, 0, 255, 0, 0, 0, 0], width: 2, height: 1)
        let mask = try #require(HGSSSpritePlaneCompositor.objectWindowMask(commands: [
            .init(image: sprite, corners: [.zero, .init(x: 4, y: 0), .init(x: 4, y: 2), .init(x: 0, y: 2)],
                alphaA: 0, alphaB: 0, mosaicSize: .init(width: 2, height: 2))
        ]))
        #expect(try pixel(mask, x: 0, y: 0) == [255, 255, 255, 255])
        #expect(try pixel(mask, x: 1, y: 0) == [0, 0, 0, 0])
        let green = try image([0, 255, 0, 255], width: 1, height: 1)
        let inside = try #require(HGSSSpritePlaneCompositor.applyWindowMask(image: green, mask: mask, inside: true))
        let outside = try #require(HGSSSpritePlaneCompositor.applyWindowMask(image: green, mask: mask, inside: false))
        #expect(try pixel(inside, x: 0, y: 0) == [0, 255, 0, 255])
        #expect(try pixel(inside, x: 1, y: 0) == [0, 0, 0, 0])
        #expect(try pixel(outside, x: 0, y: 0) == [0, 0, 0, 0])
        #expect(try pixel(outside, x: 1, y: 0) == [0, 255, 0, 255])
    }

    @Test func backgroundOverlayKeepsWindowedPixelsOutOfTheOBJQuantizer() throws {
        let backdrop = try image([0, 0, 0, 255], width: 1, height: 1)
        var pixels = [UInt8](repeating: 0, count: 256 * 192 * 4)
        pixels.replaceSubrange(0..<4, with: [82, 239, 222, 255])
        let clipped = try image(pixels, width: 256, height: 192)
        let result = try #require(HGSSSpritePlaneCompositor.overlay(clipped, over: backdrop))
        #expect(try pixel(result, x: 0, y: 0) == [82, 239, 222, 255])
        #expect(try pixel(result, x: 1, y: 0) == [0, 0, 0, 255])
        #expect(result.size == CGSize(width: 512, height: 384))
    }
}
