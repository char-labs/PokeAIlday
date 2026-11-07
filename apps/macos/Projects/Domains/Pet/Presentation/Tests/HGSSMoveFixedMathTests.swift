import Testing
@testable import PetPresentation

struct HGSSMoveFixedMathTests {
    @Test func sdkRoundsHighPrecisionQuotientForBothSigns() {
        #expect(HGSSMoveFixedMath.increment(delta:8,count:3) == 10923)
        #expect(HGSSMoveFixedMath.increment(delta:-8,count:3) == -10923)
        #expect(HGSSMoveFixedMath.increment(delta:51,count:9) == 23211)
        #expect(HGSSMoveFixedMath.increment(delta:51,count:7) == 29842)
        #expect(HGSSMoveFixedMath.increment(delta:128,count:12) == 43691)
    }

    @Test func positiveHalfRoundingDoesNotSnapEndpoints() {
        #expect(HGSSMoveFixedMath.increment(delta:1,count:8192) == 1)
        #expect(HGSSMoveFixedMath.increment(delta:-1,count:8192) == 0)
        let delta = HGSSMoveFixedMath.increment(delta:-51,count:9)
        #expect((307 * 4096 + delta * 9) >> 12 == 255)
        let other = HGSSMoveFixedMath.increment(delta:51,count:7)
        #expect((256 * 4096 + other * 7) >> 12 == 306)
    }
}
