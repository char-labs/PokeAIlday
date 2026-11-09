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
    @MainActor @Test func native74ImageConversionKeepsFiveBitLumaAlphaAndCacheIdentity() throws {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1,pixelsHigh:1,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0))
        bitmap.setColor(NSColor(deviceRed:1,green:0,blue:0,alpha:0.5),atX:0,y:0)
        let image = NSImage(size:NSSize(width:1,height:1)); image.addRepresentation(bitmap)
        let converted = HGSSSpritePalette.grayscale(image)
        let cg = try #require(converted.cgImage(forProposedRect:nil,context:nil,hints:nil))
        let color = try #require(NSBitmapImageRep(cgImage:cg).colorAt(x:0,y:0)?.usingColorSpace(.deviceRGB))
        #expect(abs(Double(color.redComponent) - 9.0 / 31) < 0.01)
        #expect(abs(Double(color.alphaComponent) - 0.5) < 0.01)
        #expect(HGSSSpritePalette.grayscale(image) === converted)
    }
    @Test func native74UsesOriginalFiveBitLumaWeights() {
        #expect(HGSSMovePaletteTracks.grayscaleRGB555(31) == (9 | (9 << 5) | (9 << 10)))
        #expect(HGSSMovePaletteTracks.grayscaleRGB555(31 << 5) == (18 | (18 << 5) | (18 << 10)))
        #expect(HGSSMovePaletteTracks.grayscaleRGB555(32767) == 32767)
    }
}
