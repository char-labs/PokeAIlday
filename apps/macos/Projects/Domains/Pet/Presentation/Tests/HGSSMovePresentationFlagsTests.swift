import Foundation
import Testing
@testable import PetPresentation

private final class MovePresentationResources: NSObject {}

@MainActor
struct HGSSMovePresentationFlagsTests {
    @Test func everyMoveUsesOriginalAttributeNineHudBit() throws {
        let bundle = Bundle(for: MovePresentationResources.self)
        let catalog = try #require(HGSSMovePresentationFlags.load(bundle: bundle))
        #expect(catalog.flags.count == 468)
        #expect(catalog.sourceSHA256 == "654d7edd0b0be66f6189ee87026dd701a2b8d98afa19a3991c8417803c50faea")
        var hidden = 0
        for id in 1...467 {
            let sourceHides = catalog.flags[id] & 0x40 == 0
            #expect(HGSSMovePresentationFlags.hidesHUD(moveID: id, bundle: bundle) == sourceHides)
            if sourceHides { hidden += 1 }
        }
        #expect(hidden == 348)
        for id in [33, 45, 103, 144] {
            #expect(!HGSSMovePresentationFlags.hidesHUD(moveID: id, bundle: bundle))
        }
        for id in [53, 63, 76, 177, 192, 200] {
            #expect(HGSSMovePresentationFlags.hidesHUD(moveID: id, bundle: bundle))
        }
        #expect(!HGSSMovePresentationFlags.hidesHUD(moveID: 0, bundle: bundle))
        #expect(!HGSSMovePresentationFlags.hidesHUD(moveID: 468, bundle: bundle))
    }

    @Test func attributeNineShadowBitMatchesTheMovesWithoutReferenceShadows() throws {
        let bundle = Bundle(for: MovePresentationResources.self)
        let catalog = try #require(HGSSMovePresentationFlags.load(bundle: bundle))
        let hidden = (1...467).filter { HGSSMovePresentationFlags.hidesShadow(moveID: $0, bundle: bundle) }
        #expect(hidden == (1...467).filter { catalog.flags[$0] & 0x80 != 0 })
        #expect(hidden.count == 53)
        #expect(!HGSSMovePresentationFlags.hidesShadow(moveID: 0, bundle: bundle))
        #expect(!HGSSMovePresentationFlags.hidesShadow(moveID: 468, bundle: bundle))
    }
}
