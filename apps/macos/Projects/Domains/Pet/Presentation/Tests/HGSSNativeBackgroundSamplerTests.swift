import AppKit
import Testing
@testable import PetPresentation

@MainActor
struct HGSSNativeBackgroundSamplerTests {
    private func image(width: Int, height: Int, pixels: [(Int, Int, [UInt8])]) throws -> NSImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for (x, y, color) in pixels {
            let offset = (y * width + x) * 4
            bytes.replaceSubrange(offset..<(offset + 4), with: color)
        }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let cg = try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        return NSImage(cgImage: cg, size: CGSize(width: width, height: height))
    }
    private func pixel(_ image: NSImage, x: Int, y: Int) throws -> [Int] {
        let data = try #require(image.tiffRepresentation), bitmap = try #require(NSBitmapImageRep(data: data))
        var rgba = [Int](repeating: 0, count: 4); bitmap.getPixel(&rgba, atX: x, y: y); return rgba
    }

    @Test func background512WrapUsesTheWholeArtworkInsteadOfTheViewport() throws {
        let source = try image(width: 512, height: 512, pixels: [(300, 300, [255, 0, 0, 255]), (44, 44, [0, 0, 255, 255])])
        let result = try #require(HGSSNativeBackgroundSampler.sample(image: source, scrollDS: .init(x: 300, y: 300)))
        #expect(try pixel(result, x: 0, y: 0) == [255, 0, 0, 255])
        #expect(result.size == CGSize(width: 512, height: 384))
        let data = try #require(result.tiffRepresentation), bitmap = try #require(NSBitmapImageRep(data: data))
        #expect(bitmap.pixelsWide == 256 && bitmap.pixelsHigh == 192)
    }

    @Test func surf512By256WrapsNegativeOffsetsAndPreservesTransparentPaletteZero() throws {
        let source = try image(width: 512, height: 256, pixels: [(500, 250, [0, 255, 0, 255])])
        let result = try #require(HGSSNativeBackgroundSampler.sample(image: source, scrollDS: .init(x: -12, y: -6)))
        #expect(try pixel(result, x: 0, y: 0) == [0, 255, 0, 255])
        #expect(try pixel(result, x: 1, y: 0) == [0, 0, 0, 0])
    }

    @Test func fullBackgroundScanlinesOffsetBeforeHardwareWrap() throws {
        let source = try image(width: 512, height: 256, pixels: [(511, 255, [255, 0, 0, 255]), (0, 0, [0, 255, 0, 255]), (256, 1, [0, 0, 255, 255])])
        let result = try #require(HGSSNativeBackgroundSampler.sample(image: source, scrollDS: .zero,
            rowOffsetsDS: [.init(x: -1, y: -1), .init(x: 256, y: 0)]))
        #expect(try pixel(result, x: 0, y: 0) == [255, 0, 0, 255])
        #expect(try pixel(result, x: 0, y: 1) == [0, 0, 255, 255])
        #expect(try pixel(result, x: 1, y: 0) == [0, 0, 0, 0])
        #expect(try pixel(result, x: 0, y: 2) == [0, 0, 0, 0])
    }

    @Test func inputCacheKeepsDifferentImageObjectsDistinct() throws {
        let red = try image(width: 1, height: 1, pixels: [(0, 0, [255, 0, 0, 255])])
        let blue = try image(width: 1, height: 1, pixels: [(0, 0, [0, 0, 255, 255])])
        let a = try #require(HGSSNativeBackgroundSampler.sample(image: red, scrollDS: .zero))
        let b = try #require(HGSSNativeBackgroundSampler.sample(image: blue, scrollDS: .zero))
        let c = try #require(HGSSNativeBackgroundSampler.sample(image: red, scrollDS: .zero))
        #expect(try pixel(a, x: 0, y: 0) == [255, 0, 0, 255])
        #expect(try pixel(b, x: 0, y: 0) == [0, 0, 255, 255])
        #expect(try pixel(c, x: 0, y: 0) == [255, 0, 0, 255])
    }

    @Test func rectangleBoundsAreExclusiveAndWrapEightBitCoordinates() throws {
        let mask = HGSSNativeBackgroundSampler.rectangleMask(left: 250, right: 5, top: 180, bottom: 3)
        #expect(try pixel(mask, x: 0, y: 0) == [255, 255, 255, 255])
        #expect(try pixel(mask, x: 250, y: 191) == [255, 255, 255, 255])
        #expect(try pixel(mask, x: 4, y: 2) == [255, 255, 255, 255])
        #expect(try pixel(mask, x: 5, y: 2) == [0, 0, 0, 0])
        #expect(try pixel(mask, x: 249, y: 0) == [0, 0, 0, 0])
        #expect(try pixel(mask, x: 0, y: 179) == [0, 0, 0, 0])
    }

    @Test func equalWindowBoundsAreEmptyAndRegisterValuesAreEightBit() throws {
        let empty = HGSSNativeBackgroundSampler.rectangleMask(left: 2, right: 2, top: 0, bottom: 192)
        #expect(try pixel(empty, x: 2, y: 2) == [0, 0, 0, 0])
        let wrapped = HGSSNativeBackgroundSampler.rectangleMask(left: 256, right: 258, top: 256, bottom: 258)
        #expect(try pixel(wrapped, x: 0, y: 0) == [255, 255, 255, 255])
        #expect(try pixel(wrapped, x: 2, y: 0) == [0, 0, 0, 0])
    }
    @Test func pictureCopyHasNativeOriginAndTransparentUnusedMapArea() throws {
        let source = try image(width: 80, height: 80, pixels: [(0, 0, [255, 0, 0, 255]), (79, 79, [0, 0, 255, 255])])
        let result = try #require(HGSSNativeBackgroundSampler.picture(image: source, originDS: .init(x: 10, y: 20)))
        #expect(try pixel(result, x: 10, y: 20) == [255, 0, 0, 255])
        #expect(try pixel(result, x: 89, y: 99) == [0, 0, 255, 255])
        #expect(try pixel(result, x: 9, y: 20) == [0, 0, 0, 0])
        #expect(try pixel(result, x: 90, y: 99) == [0, 0, 0, 0])
        #expect(try pixel(result, x: 11, y: 20) == [0, 0, 0, 0])
    }

    @Test func pictureCopyWrapsAt512AndDoesNotDuplicateAt256() throws {
        let source = try image(width: 80, height: 80, pixels: [(0, 0, [255, 0, 0, 255]), (12, 0, [0, 255, 0, 255])])
        let wrapped = try #require(HGSSNativeBackgroundSampler.picture(image: source, originDS: .init(x: 500, y: 0)))
        #expect(try pixel(wrapped, x: 0, y: 0) == [0, 255, 0, 255])
        let noDuplicate = try #require(HGSSNativeBackgroundSampler.picture(image: source, originDS: .init(x: 256, y: 0)))
        #expect(try pixel(noDuplicate, x: 0, y: 0) == [0, 0, 0, 0])
        let fullWrap = try #require(HGSSNativeBackgroundSampler.picture(image: source, originDS: .init(x: 522, y: 0)))
        #expect(try pixel(fullWrap, x: 10, y: 0) == [255, 0, 0, 255])
    }

    @Test func pictureScanlineOffsetsAddToBothHardwareAxes() throws {
        let source = try image(width: 80, height: 80, pixels: [(0, 0, [255, 0, 0, 255]), (1, 1, [0, 255, 0, 255])])
        var rows = [CGPoint](repeating: .zero, count: 192)
        rows[20] = .init(x: 1, y: 1)
        let result = try #require(HGSSNativeBackgroundSampler.picture(image: source, originDS: .init(x: 10, y: 20), rowOffsetsDS: rows))
        #expect(try pixel(result, x: 10, y: 20) == [0, 255, 0, 255])
        #expect(try pixel(result, x: 10, y: 21) == [0, 0, 0, 0])
        let short = try #require(HGSSNativeBackgroundSampler.picture(image: source, originDS: .init(x: 10, y: 20), rowOffsetsDS: []))
        #expect(try pixel(short, x: 10, y: 20) == [255, 0, 0, 255])
    }

}
