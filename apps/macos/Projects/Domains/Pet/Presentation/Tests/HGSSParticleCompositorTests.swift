import AppKit
import Testing
@testable import PetPresentation

private final class PokepicCompositorResources: NSObject {}

@MainActor
struct HGSSParticleCompositorTests {
    typealias Pixel = HGSSParticleCompositor.Pixel
    private let red: UInt32 = 63 | (31 << 24)
    private let blue: UInt32 = (63 << 16) | (31 << 24)

    @Test func opaqueFragmentsWriteDepthAndRejectFartherFragments() {
        var pixel = Pixel()
        let plotted1 = pixel.plot(color: red, depth: 100, polygonID: 6)
        #expect(plotted1)
        let plotted2 = pixel.plot(color: blue, depth: 200, polygonID: 7)
        #expect(!plotted2)
        #expect(pixel.color == red && pixel.depth == 100 && pixel.opaqueID == 6)
        let plotted3 = pixel.plot(color: blue, depth: 50, polygonID: 7)
        #expect(plotted3)
        #expect(pixel.color == blue)
    }

    @Test func transparentTexelsDoNotOccludeLaterFragments() {
        var pixel = Pixel()
        let plotted4 = pixel.plot(color: 63, depth: 10, polygonID: 6)
        #expect(!plotted4)
        #expect(pixel.depth == 0xFFFFFF)
        let plotted5 = pixel.plot(color: blue, depth: 100, polygonID: 7)
        #expect(plotted5)
    }

    @Test func translucentFragmentsKeepOpaqueDepthAndSuppressRepeatedPolygonID() {
        var pixel = Pixel()
        _ = pixel.plot(color: blue, depth: 1000, polygonID: 6)
        let translucentRed: UInt32 = 63 | (15 << 24)
        let plotted6 = pixel.plot(color: translucentRed, depth: 100, polygonID: 7)
        #expect(plotted6)
        let once = pixel.color
        #expect(pixel.depth == 1000 && pixel.opaqueID == 6 && pixel.translucentID == 7)
        let plotted7 = pixel.plot(color: translucentRed, depth: 90, polygonID: 7)
        #expect(!plotted7)
        #expect(pixel.color == once)
        let plotted8 = pixel.plot(color: translucentRed, depth: 90, polygonID: 8)
        #expect(plotted8)
        #expect(pixel.color != once)
    }

    @Test func opaqueFragmentKeepsTheLastTranslucentPolygonID() {
        var pixel = Pixel()
        let translucentRed: UInt32 = 63 | (15 << 24)
        _ = pixel.plot(color: translucentRed, depth: 300, polygonID: 3)
        _ = pixel.plot(color: blue, depth: 200, polygonID: 52)
        #expect(pixel.opaqueID == 52 && pixel.translucentID == 3)
        // Move 217 tick 36: the reference rejects polygon 3 again over the opaque fragment.
        let plotted = pixel.plot(color: translucentRed, depth: 100, polygonID: 3)
        #expect(!plotted && pixel.color == blue)
    }

    @Test func nativeBlendUsesAlphaPlusOneAndMaximumAlpha() {
        var pixel = Pixel()
        _ = pixel.plot(color: (63 << 16) | (8 << 24), depth: 200, polygonID: 6)
        _ = pixel.plot(color: 63 | (15 << 24), depth: 100, polygonID: 7)
        #expect(pixel.color == UInt32(31 | (31 << 16) | (15 << 24)))
        #expect(pixel.depth == 0xFFFFFF)
    }

    @Test func equalDepthFrontFaceCanReplaceOpaqueBackFaceOnly() {
        var pixel = Pixel()
        _ = pixel.plot(color: red, depth: 100, polygonID: 6, frontFacing: false)
        let plotted9 = pixel.plot(color: blue, depth: 100, polygonID: 7, frontFacing: true)
        #expect(plotted9)
        let plotted10 = pixel.plot(color: red, depth: 100, polygonID: 8, frontFacing: true)
        #expect(!plotted10)
    }

    @Test func explicitTranslucentDepthWriteUpdatesDepth() {
        var pixel = Pixel()
        _ = pixel.plot(color: 63 | (15 << 24), depth: 100, polygonID: 6, translucentDepthWrite: true)
        #expect(pixel.depth == 100)
        let plotted11 = pixel.plot(color: blue, depth: 200, polygonID: 7)
        #expect(!plotted11)
    }

    @Test func sourceProjectionQuantizesViewportDepthAndKeepsNearerFragmentsInFront() {
        let perspective = HGSSParticleCompositor.DepthTransform(near: 4096, far: 3686400, perspective: true)
        #expect(perspective.project(-4096) < perspective.project(-16384))
        #expect(perspective.project(-16384) < perspective.project(-3686400))
        #expect(perspective.project(-16384) & 511 == 0)
        let orthographic = HGSSParticleCompositor.DepthTransform(near: 4096, far: 3686400, perspective: false)
        #expect(orthographic.project(-4096) < orthographic.project(-16384))
    }
    private func image(_ pixels: [UInt8], width: Int = 1, height: Int = 1) throws -> NSImage {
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

    @Test func pokepicSoftwareCameraUsesSourceDepths() {
        #expect(HGSSParticleCompositor.pokepicDepth(z: -512) == 0xBFFE00)
        #expect(HGSSParticleCompositor.pokepicDepth(z: -640) == 0xCFFE00)
        #expect(HGSSParticleCompositor.pokepicDepth(z: -1000) == 0xFCFE00)
    }

    @Test func pokepicQuadsShareDepthAndSkipTransparentPalettePixels() throws {
        let red = try image([0, 0, 0, 0, 255, 0, 0, 255], width: 2)
        let blue = try image([0, 0, 255, 255])
        let quad = [CGPoint.zero, CGPoint(x: 4, y: 0), .init(x: 4, y: 4), .init(x: 0, y: 4)]
        let result = try #require(HGSSParticleCompositor.render(samples: [], programs: [:], projection: { _ in .init() },
            pokepics: [.init(image: red, corners: quad, z: -512, polygonID: 0),
                       .init(image: blue, corners: quad, z: -640, polygonID: 1)], bundle: .main))
        #expect(try pixel(result, x: 0, y: 0) == [0, 0, 255, 255])
        #expect(try pixel(result, x: 1, y: 0) == [255, 0, 0, 255])
    }

    @Test func pokepicPolygonAlphaRemainsInFiveBitDomain() throws {
        let red = try image([255, 0, 0, 255])
        let quad = [CGPoint.zero, CGPoint(x: 4, y: 0), .init(x: 4, y: 4), .init(x: 0, y: 4)]
        let result = try #require(HGSSParticleCompositor.render(samples: [], programs: [:], projection: { _ in .init() },
            pokepics: [.init(image: red, corners: quad, z: -512, polygonID: 0, alpha: 15)], bundle: .main))
        let rgba = try pixel(result, x: 0, y: 0)
        #expect(rgba[3] == 128) // BG0 over 2D weighs (alpha + 1) / 32.
    }

    @Test func particleAndPokepicDepthTestAcrossTheirDifferentProjectionMatrices() throws {
        let bundle = Bundle(for: PokepicCompositorResources.self)
        let catalog = try #require(HGSSOriginalMoveEffects.load(bundle: bundle))
        let source = try #require(catalog.programs["107"])
        // Use the source texture2/emitter10 pair; emitter0 tiles its own flare2×2,
        // making the centre of a substituted beam texture transparent.
        let program = HGSSOriginalMoveEffects.Program(textures: [source.textures[2]],
            textureParameters: source.textureParameters.map { [$0[2]] }, emitters: [source.emitters[10]])
        let red = try image([255, 0, 0, 255])
        let quad = [CGPoint(x: 254, y: 190), .init(x: 258, y: 190), .init(x: 258, y: 194), .init(x: 254, y: 194)]
        let actor = HGSSParticleCompositor.PokepicCommand(image: red, corners: quad, z: -512, polygonID: 0)
        func render(_ z: Double) throws -> [Int] {
            let particle = HGSSParticleSimulation.Particle(position: .init(z: z), velocity: .init(y: 4096), life: 1,
                scale: 1, rotation: 0, angularVelocity: 0, texture: 0, color: 31 << 10, alpha: 1, polygonID: 6)
            let result = try #require(HGSSParticleCompositor.render(samples: [.init(emitter: 0, particle: particle)],
                programs: [0: program], projection: { _ in .init() }, pokepics: [actor], bundle: bundle))
            return try pixel(result, x: 128, y: 96)
        }
        let near = try render(4096), far = try render(-8192)
        #expect(near[2] > near[0])
        #expect(far == [255, 0, 0, 255])
    }

    @Test func translucentHitIsCompositedAfterOpaqueActorDespiteEarlierSubmission() throws {
        let bundle = Bundle(for: PokepicCompositorResources.self)
        let catalog = try #require(HGSSOriginalMoveEffects.load(bundle: bundle))
        let source = try #require(catalog.programs["107"])
        // Use the source texture2/emitter10 pair; emitter0 tiles its own flare2×2,
        // making the centre of a substituted beam texture transparent.
        let program = HGSSOriginalMoveEffects.Program(textures: [source.textures[2]],
            textureParameters: source.textureParameters.map { [$0[2]] }, emitters: [source.emitters[10]])
        let red = try image([255, 0, 0, 255])
        let quad = [CGPoint(x: 254, y: 190), .init(x: 258, y: 190), .init(x: 258, y: 194), .init(x: 254, y: 194)]
        let actor = HGSSParticleCompositor.PokepicCommand(image: red, corners: quad, z: -512, polygonID: 0)
        func render(_ z: Double) throws -> [Int] {
            let particle = HGSSParticleSimulation.Particle(position: .init(z: z), velocity: .init(y: 4096), life: 1,
                scale: 1, rotation: 0, angularVelocity: 0, texture: 0, color: 31 << 10, alpha: 15.0 / 31, polygonID: 6)
            let result = try #require(HGSSParticleCompositor.render(samples: [.init(emitter: 0, particle: particle)],
                programs: [0: program], projection: { _ in .init() }, pokepics: [actor], bundle: bundle))
            return try pixel(result, x: 128, y: 96)
        }
        let near = try render(4096), far = try render(-8192)
        #expect(near[2] > 0 && near[0] > 0)
        #expect(near != [255, 0, 0, 255])
        #expect(far == [255, 0, 0, 255])
    }

}
