import AppKit
import Testing
@testable import PetPresentation

@MainActor
struct HGSSMoveBackgroundCompositorTests {
    @Test func transitionColorUsesTheNativeByteRegister() throws {
        let catalog = HGSSMoveBackgrounds(version: 1, sourceCommit: "fixture", resources: [:])
        for (value, expected) in [(256, 0), (264, 32767)] {
            let event = HGSSMoveScript.BackgroundEvent(frame: 0, opcode: 18, arguments: [22, 1], variables: [4: value])
            let sample = try #require(catalog.sample(events: [event], at: 0, actorIsPlayer: true, targetIsActor: false))
            #expect(sample.tint == expected)
        }
    }

    @Test func intermediateTintAlsoDarkensTheRGB6BackdropPath() throws {
        let base = try image([57, 230, 197, 255], width: 1)
        let sample = HGSSMoveBackgrounds.Sample(resource: nil, variant: 0, tint: 0, tintAmount: 0.75, scroll: .zero)
        let rendered = try #require(HGSSMoveBackgroundCompositor.render(sample: sample, base: base, bundle: .main))
        let value = try pixel(rendered, x: 0)
        #expect(value[0] < 20 && value[1] < 65 && value[2] < 60)
        #expect(value[3] == 255)
    }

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

    @Test func replacementAndReturnBlendTheRelocatedPlatformAsPartOfBG3() throws {
        // Red is a relocated platform texel, blue the adjacent original BG3 texel.
        let base = try image([255,0,0,255, 0,0,255,255], width: 2)
        let effect = try image([0,255,0,255, 0,255,0,255], width: 2)
        let (assets, _) = try bundle(image: effect, name: "replacement")
        let replacement = resource("replacement")
        var sample = HGSSMoveBackgrounds.Sample(resource: replacement, variant: 0, tint: 0, tintAmount: 0, scroll: .zero)
        sample.alpha = .init(foreground: 8, underlay: 8, complete: false)
        let entering = try #require(HGSSMoveBackgroundCompositor.render(sample: sample, base: base, bundle: assets))
        let platform = try pixel(entering, x: 0), field = try pixel(entering, x: 1)
        #expect((120...130).contains(platform[0]) && (120...130).contains(platform[1]) && platform[2] == 0)
        #expect(field[0] == 0 && (120...130).contains(field[1]) && (120...130).contains(field[2]))
        sample = .init(resource: nil, variant: 0, tint: 0, tintAmount: 0, scroll: .zero,
                       underlayResource: replacement, alpha: .init(foreground: 8, underlay: 8, complete: false))
        sample.foregroundLayer = 2; sample.underlayLayer = 3
        let returning = try #require(HGSSMoveBackgroundCompositor.render(sample: sample, base: base, bundle: assets))
        #expect(try pixel(returning, x: 0) == platform)
        sample = .init(resource: replacement, variant: 0, tint: 0, tintAmount: 0, scroll: .zero)
        let steady = try #require(HGSSMoveBackgroundCompositor.render(sample: sample, base: base, bundle: assets))
        #expect(try pixel(steady, x: 0) == [0,255,0,255])
    }

    @Test func blendTruncatesFiveBitChannelsWithIndependentCoefficients() {
        let alpha = HGSSMoveScreenTracks.AlphaSample(foreground: 1, underlay: 16, complete: false)
        #expect(HGSSMoveBackgroundCompositor.blendRGB6(foreground: 30, underlay: 28, alpha: alpha) == 28)
        let full = HGSSMoveScreenTracks.AlphaSample(foreground: 31, underlay: 31, complete: false)
        #expect(HGSSMoveBackgroundCompositor.blendRGB6(foreground: 62, underlay: 63, alpha: full) == 62)
        #expect(HGSSMoveBackgroundCompositor.expandRGB555(32767) == (62 | (62 << 6) | (62 << 12)))
    }
    @Test func paletteFadeAppliesBeforeMixingOnlyItsSelectedBankLayer() throws {
        let blue = try image([0,0,255,255],width:1)
        var sample = HGSSMoveBackgrounds.Sample(resource:nil,variant:0,tint:0,tintAmount:0,scroll:.zero)
        sample.alpha = .init(foreground:8,underlay:8,complete:false)
        let fade = HGSSMovePaletteTracks.Sample(bankMask:1 << 9,rgb555:32767,amount:16,completed:true)
        let result = try #require(HGSSMoveBackgroundCompositor.render(sample:sample,base:blue,bundle:.main,foregroundFade:fade))
        #expect(try pixel(result,x:0) == [123,121,255,255])
    }

    @Test func fullBaseFiveBitChannelsSurviveRenderer() throws {
        let base = try image([8, 0, 0, 255], width: 1)
        let sample = HGSSMoveBackgrounds.Sample(resource: nil, variant: 0, tint: 0, tintAmount: 0, scroll: .zero)
        let result = try #require(HGSSMoveBackgroundCompositor.render(sample: sample, base: base, bundle: .main))
        #expect(try pixel(result, x: 0) == [8, 0, 0, 255])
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
        #expect(try pixel(result, x: 1) == [255, 0, 0, 255])
    }
    @Test func rasterOffsetsFollowHardwareBG3WhenLogicalLayerOrderChanges() throws {
        let stripes = try image([255, 0, 0, 255, 0, 0, 255, 255], width: 2)
        let (bundle, folder) = try bundle(image: stripes, name: "stripes")
        defer { try? FileManager.default.removeItem(at: folder) }
        let base = try image([0, 255, 0, 255], width: 1)
        var sample = HGSSMoveBackgrounds.Sample(resource: resource("stripes"), variant: 0, tint: 0, tintAmount: 0, scroll: .zero)
        var offsets = Array(repeating: CGPoint.zero, count: 192); offsets[0].x = 2
        let entry = try #require(HGSSMoveBackgroundCompositor.render(sample: sample, base: base, bundle: bundle, raster: offsets))
        #expect(try pixel(entry, x: 0) == [0, 0, 255, 255])
        #expect(try pixel(entry, x: 0, y: 1) == [255, 0, 0, 255])
        var reverse = HGSSMoveBackgrounds.Sample(resource: nil, variant: 0, tint: 0, tintAmount: 0, scroll: .zero)
        reverse.underlayResource = resource("stripes")
        reverse.foregroundLayer = 2; reverse.underlayLayer = 3
        reverse.alpha = .init(foreground: 0, underlay: 16, complete: false)
        let returning = try #require(HGSSMoveBackgroundCompositor.render(sample: reverse, base: base, bundle: bundle, raster: offsets))
        #expect(try pixel(returning, x: 0) == [0, 0, 255, 255])
    }
}
