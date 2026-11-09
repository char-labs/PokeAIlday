import AppKit
import Testing
@testable import PetPresentation

struct HGSSMovePaletteTracksTests {
    @MainActor @Test func intermediatePaletteCoefficientsMultiplyBeforeShifting() {
        // Original Role Play: RGB555(7,28,24), black coefficient12 -> (1,7,6).
        let sky = 7 | (28 << 5) | (24 << 10)
        #expect(HGSSSpritePalette.blend(sky, with: 0, coefficient: 12) == (1 | (7 << 5) | (6 << 10)))
        #expect(HGSSSpritePalette.blend(0, with: 32767, coefficient: 8) == (15 | (15 << 5) | (15 << 10)))
    }
    @Test func native33KeepsPaletteBanksSeparateAndStartsAtOriginalColour() throws {
        let normal = try #require(HGSSMovePaletteTracks.sample33(args: [0, 1, 0, 12, 0], at: 0))
        #expect(normal.bankMask == 0xff && normal.amount == 0)
        #expect(normal.affects(bank: 7) && !normal.affects(bank: 8) && !normal.affects(bank: 9))
        #expect(HGSSMovePaletteTracks.sample33(args: [1, 0, 0, 8, 0], at: 0)?.bankMask == 0x100)
        #expect(HGSSMovePaletteTracks.sample33(args: [2, -4, 0, 12, 32767], at: 0)?.bankMask == 0x200)
    }
    @Test func native33UsesSourceFirstCallbackAndWaitClock() {
        let args = [0, 1, 0, 12, 0]
        #expect(HGSSMovePaletteTracks.sample33(args: args, at: 0)?.amount == 0)
        #expect(HGSSMovePaletteTracks.sample33(args: args, at: 1)?.amount == 2)
        #expect(HGSSMovePaletteTracks.sample33(args: args, at: 2)?.amount == 2)
        #expect(HGSSMovePaletteTracks.sample33(args: args, at: 3)?.amount == 4)
        #expect(HGSSMovePaletteTracks.sample33(args: args, at: 11)?.amount == 12)
        #expect(HGSSMovePaletteTracks.duration33(args: args) == 13)
        #expect(HGSSMovePaletteTracks.duration33(args: [2, -4, 0, 12, 32767]) == 4)
        #expect(HGSSMovePaletteTracks.sample33(args: [2, -4, 0, 12, 32767], at: 1)?.amount == 6)
    }
    @Test func native74PersistsUntilItsExplicitRestoreWithoutTintingPokepics() {
        let tasks = [HGSSMoveScript.TaskEvent(frame: 2, id: 74, arguments: [1], duration: 0),
                     HGSSMoveScript.TaskEvent(frame: 8, id: 74, arguments: [0], duration: 0)]
        let active = HGSSMoveTaskVisuals.frame(tasks: tasks, at: 7)
        #expect(active.backgroundPaletteGrayscale && active.actorTint == nil && active.targetTint == nil)
        #expect(!HGSSMoveTaskVisuals.frame(tasks: tasks, at: 8).backgroundPaletteGrayscale)
    }
    @Test func native34FixedRoleStillTintsOtherPictureForASelfTargetingMove() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 34, arguments: [0x808, 0, 1, 0, 16, 60], duration: 96)
        let playerActs = HGSSMoveTaskVisuals.frame(tasks: [task], at: 17, attackerIsPlayer: true, targetIsActor: true)
        #expect(playerActs.actorTint == nil)
        #expect(playerActs.targetTint?.amount == 1)
        let opponentActs = HGSSMoveTaskVisuals.frame(tasks: [task], at: 17, attackerIsPlayer: false, targetIsActor: true)
        #expect(opponentActs.actorTint?.amount == 1)
        #expect(opponentActs.targetTint == nil)
    }
    @MainActor @Test func native74ImageConversionKeepsFiveBitLumaAlphaAndCacheIdentity() throws {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1,pixelsHigh:1,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bitmapFormat:.alphaNonpremultiplied,bytesPerRow:0,bitsPerPixel:0))
        var input: [UInt] = [255, 0, 0, 128]
        bitmap.setPixel(&input, atX: 0, y: 0)
        let image = NSImage(size:NSSize(width:1,height:1)); image.addRepresentation(try #require(bitmap.retagging(with: .sRGB)))
        let converted = HGSSSpritePalette.grayscale(image)
        let cg = try #require(converted.cgImage(forProposedRect:nil,context:nil,hints:nil))
        var pixel = [UInt](repeating: 0, count: 4)
        NSBitmapImageRep(cgImage: cg).getPixel(&pixel, atX: 0, y: 0)
        #expect(abs(Int(pixel[0]) - 74) <= 1)
        #expect(abs(Int(pixel[3]) - 128) <= 1)
        #expect(HGSSSpritePalette.grayscale(image) === converted)
    }
    @MainActor @Test func paletteImagesKeepAnExplicitSRGBProfile() throws {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        var input: [UInt] = [58, 230, 197, 255]
        bitmap.setPixel(&input, atX: 0, y: 0)
        let image = NSImage(size: NSSize(width: 1, height: 1)); image.addRepresentation(try #require(bitmap.retagging(with: .sRGB)))
        let faded = HGSSSpritePalette.image(image, tint: 0, amount: 0.75)
        let cg = try #require(faded.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(cg.colorSpace?.name == CGColorSpace.sRGB)
        var pixel = [UInt](repeating: 0, count: 4)
        NSBitmapImageRep(cgImage: cg).getPixel(&pixel, atX: 0, y: 0)
        for (actual, expected) in zip(pixel.prefix(3), [8, 58, 49]) {
            #expect(abs(Int(actual) - expected) <= 1)
        }
    }
    @Test func native74UsesOriginalFiveBitLumaWeights() {
        #expect(HGSSMovePaletteTracks.grayscaleRGB555(31) == (9 | (9 << 5) | (9 << 10)))
        #expect(HGSSMovePaletteTracks.grayscaleRGB555(31 << 5) == (18 | (18 << 5) | (18 << 10)))
        #expect(HGSSMovePaletteTracks.grayscaleRGB555(32767) == 32767)
    }
}
