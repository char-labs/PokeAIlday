import AppKit
import Testing
@testable import PetPresentation

@MainActor
struct HGSSMoveBackgroundCompositorTests {
    private func image(_ pixels: [UInt8], width: Int, height: Int = 1) throws -> NSImage {
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let cg = try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        return NSImage(cgImage: cg, size: CGSize(width: width, height: height))
    }
    private func pixel(_ image: NSImage, x: Int, y: Int = 0) throws -> [Int] {
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let bitmap = NSBitmapImageRep(cgImage: cg)
        var value = [Int](repeating: 0, count: 4)
        bitmap.getPixel(&value, atX: x, y: y)
        return value
    }
    private func bundle(image: NSImage, name: String) throws -> (Bundle, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bundle")
        let resources = folder.appendingPathComponent("Contents/Resources/HGSSBattleBackgrounds")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": "test.hgss.background", "CFBundlePackageType": "BNDL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: folder.appendingPathComponent("Contents/Info.plist"))
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let png = try #require(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
        try png.write(to: resources.appendingPathComponent(name + ".png"))
        return (try #require(Bundle(url: folder)), folder)
    }
    private func resource(_ name: String, width: Int = 2) -> HGSSMoveBackgrounds.Resource {
        .init(characterID: 0, paletteID: 0, variants: [.init(image: name, width: width, height: 1, screenID: 0)])
    }

    @Test func returningPriorityOneBg2OccludesPlatformsWithoutBlendingUnselectedObj() {
        var sample = HGSSMoveBackgrounds.Sample(resource:nil,variant:0,tint:0,tintAmount:0,scroll:.zero)
        sample.foregroundLayer = 2; sample.underlayLayer = 3
        sample.alpha = .init(foreground:8,underlay:8,complete:false)
        // E0B4 selects BG2(priority1) then OBJ(priority3), not underlying BG3.
        // OBJ is absent from second target8, so the BG2 pixel remains unblended.
        #expect(HGSSMoveBackgroundCompositor.compositePixel(foreground:62,underlay:62 << 6,
            platform:62 << 12,sample:sample) == 62)
        #expect(HGSSMoveBackgroundCompositor.compositePixel(foreground:nil,underlay:62 << 6,
            platform:62 << 12,sample:sample) == 62 << 12)
        let expected = HGSSMoveBackgroundCompositor.blendRGB6(foreground:62,underlay:62 << 6,alpha:sample.alpha!)
        #expect(HGSSMoveBackgroundCompositor.compositePixel(foreground:62,underlay:62 << 6,
            platform:nil,sample:sample) == expected)
        sample.foregroundLayer = 3; sample.underlayLayer = 2
        #expect(HGSSMoveBackgroundCompositor.compositePixel(foreground:62,underlay:62 << 6,
            platform:62 << 12,sample:sample) == 62 << 12)
        sample.alpha = nil
        #expect(HGSSMoveBackgroundCompositor.compositePixel(foreground:62,underlay:nil,
            platform:62 << 12,sample:sample) == 62 << 12)
    }

    @Test func platformInputParticipatesInNativeBackgroundPlaneSelection() throws {
        let base = try image([0,0,255,255],width:1)
        let platform = try image([255,0,0,255],width:1)
        var sample = HGSSMoveBackgrounds.Sample(resource:nil,variant:0,tint:0,tintAmount:0,scroll:.zero)
        sample.foregroundLayer = 2; sample.underlayLayer = 3
        sample.alpha = .init(foreground:8,underlay:8,complete:false)
        let returning = try #require(HGSSMoveBackgroundCompositor.render(sample:sample,base:base,bundle:.main,platforms:platform))
        #expect(try pixel(returning,x:0) == [0,0,255,255])
        sample.alpha = nil; sample.foregroundLayer = 3
        let steady = try #require(HGSSMoveBackgroundCompositor.render(sample:sample,base:base,bundle:.main,platforms:platform))
        #expect(try pixel(steady,x:0) == [251,0,0,255])
    }

    @Test func blendRetainsOddRGB6AndIndependentCoefficients() {
        let alpha = HGSSMoveScreenTracks.AlphaSample(foreground: 8, underlay: 0, complete: false)
        #expect(HGSSMoveBackgroundCompositor.blendRGB6(foreground: 1, underlay: 0, alpha: alpha) == 1)
        let full = HGSSMoveScreenTracks.AlphaSample(foreground: 31, underlay: 31, complete: false)
        #expect(HGSSMoveBackgroundCompositor.blendRGB6(foreground: 62, underlay: 63, alpha: full) == 63)
        #expect(HGSSMoveBackgroundCompositor.expandRGB555(32767) == (62 | (62 << 6) | (62 << 12)))
    }
    @Test func paletteFadeAppliesBeforeMixingOnlyItsSelectedBankLayer() throws {
        let blue = try image([0,0,255,255],width:1)
        var sample = HGSSMoveBackgrounds.Sample(resource:nil,variant:0,tint:0,tintAmount:0,scroll:.zero)
        sample.alpha = .init(foreground:8,underlay:8,complete:false)
        let fade = HGSSMovePaletteTracks.Sample(bankMask:1 << 9,rgb555:32767,amount:16,completed:true)
        let result = try #require(HGSSMoveBackgroundCompositor.render(sample:sample,base:blue,bundle:.main,foregroundFade:fade))
        #expect(try pixel(result,x:0) == [125,125,255,255])
    }

    @Test func fullBaseSixBitChannelsSurviveRenderer() throws {
        let base = try image([4, 0, 0, 255], width: 1)
        let sample = HGSSMoveBackgrounds.Sample(resource: nil, variant: 0, tint: 0, tintAmount: 0, scroll: .zero)
        let result = try #require(HGSSMoveBackgroundCompositor.render(sample: sample, base: base, bundle: .main))
        #expect(try pixel(result, x: 0) == [4, 0, 0, 255])
        #expect(result.size == CGSize(width: 512, height: 384))
    }
    @Test func indexPaletteIdentityAndTransparentZeroArePreserved() throws {
        let indices = try image([0, 0, 0, 0, 1, 1, 1, 255], width: 2)
        let (bundle, folder) = try bundle(image: indices, name: "indexed")
        defer { try? FileManager.default.removeItem(at: folder) }
        let base = try image([0, 255, 0, 255], width: 1)
        var sample = HGSSMoveBackgrounds.Sample(resource: resource("indexed"), variant: 0, tint: 0, tintAmount: 0, scroll: .zero)
        sample.paletteIndexImage = "indexed"; sample.paletteOverride = [0, 31]
        sample.alpha = .init(foreground: 16, underlay: 0, complete: true)
        let result = try #require(HGSSMoveBackgroundCompositor.render(sample: sample, base: base, bundle: bundle))
        #expect(try pixel(result, x: 0) == [0, 255, 0, 255])
        #expect(try pixel(result, x: 1) == [251, 0, 0, 255])
    }
    @Test func rasterOffsetsFollowHardwareBG3WhenLogicalLayerOrderChanges() throws {
        let stripes = try image([255, 0, 0, 255, 0, 0, 255, 255], width: 2)
        let (bundle, folder) = try bundle(image: stripes, name: "stripes")
        defer { try? FileManager.default.removeItem(at: folder) }
        let base = try image([0, 255, 0, 255], width: 1)
        var sample = HGSSMoveBackgrounds.Sample(resource: resource("stripes"), variant: 0, tint: 0, tintAmount: 0, scroll: .zero)
        var offsets = Array(repeating: CGPoint.zero, count: 192); offsets[0].x = 2
        let entry = try #require(HGSSMoveBackgroundCompositor.render(sample: sample, base: base, bundle: bundle, raster: offsets))
        #expect(try pixel(entry, x: 0) == [0, 0, 251, 255])
        #expect(try pixel(entry, x: 0, y: 1) == [251, 0, 0, 255])
        var reverse = HGSSMoveBackgrounds.Sample(resource: nil, variant: 0, tint: 0, tintAmount: 0, scroll: .zero)
        reverse.underlayResource = resource("stripes")
        reverse.foregroundLayer = 2; reverse.underlayLayer = 3
        reverse.alpha = .init(foreground: 0, underlay: 16, complete: false)
        let returning = try #require(HGSSMoveBackgroundCompositor.render(sample: reverse, base: base, bundle: bundle, raster: offsets))
        #expect(try pixel(returning, x: 0) == [0, 0, 251, 255])
    }
}
