import Foundation
import Testing
@testable import PetPresentation

struct HGSSMoveCloneDistortionTests {
    @Test func stretchAndReturnUseSeparateFixedPointCountsAndAlternateHorizontalBias() {
        let first = HGSSMoveCloneDistortion.frame(at: 0)
        #expect(first.scale.width > 1.1 && first.scale.height > 1)
        #expect(first.offset.x == 4 && first.alphaA == 28 && first.alphaB == 15)
        let endStretch = HGSSMoveCloneDistortion.frame(at: 6)
        #expect(abs(Double(endStretch.scale.width) - (Double(306) / 256 + 0.1)) < 1e-9)
        #expect(abs(Double(endStretch.scale.height) - Double(383) / 256) < 1e-9)
        #expect(HGSSMoveCloneDistortion.frame(at: 11).scale.width == 0.9)
        #expect(HGSSMoveCloneDistortion.frame(at: 12).scale == CGSize(width: 1, height: 1))
        #expect(HGSSMoveCloneDistortion.frame(at: 12).alphaA == nil)
    }
}
