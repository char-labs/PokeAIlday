import Testing
@testable import PetPresentation

struct HGSSParticleTextureSamplerTests {
    @Test func modulateUsesSixBitColorAndFiveBitAlphaEquations() {
        let white = HGSSParticleTextureSampler.modulate([255, 255, 255, 255], vertexColor: 32767, polygonAlpha: 31)
        #expect(white == [255, 255, 255, 255])
        let emitterWhite = HGSSParticleTextureSampler.modulate([255, 255, 255, 255],
            vertexColor: HGSSParticleTextureSampler.vertexColor(32767), polygonAlpha: 31)
        #expect(emitterWhite == [247, 247, 247, 255])
        let low = HGSSParticleTextureSampler.modulate([8, 0, 0, 107], vertexColor: 1, polygonAlpha: 13)
        #expect(low == [0, 0, 0, 49])
    }

    @Test func everyTextureAndPolygonAlphaPairMatchesNativeIntegerModulation() {
        for texture in 0...31 { for polygon in 0...31 {
            let encoded = (texture * 255 + 15) / 31
            let expected = ((((texture + 1) * (polygon + 1) - 1) >> 5) * 255 + 15) / 31
            let actual = HGSSParticleTextureSampler.modulate([255, 255, 255, encoded],
                vertexColor: 32767, polygonAlpha: polygon)
            #expect(actual[3] == expected)
        } }
    }

    @Test func particleColorUsesOriginalFiveBitEmitterModulation() {
        #expect(HGSSParticleTextureSampler.vertexColor(32767) == 31710)
        #expect(HGSSParticleTextureSampler.vertexColor(31) == 30)
        #expect(HGSSParticleTextureSampler.vertexColor(1) == 0)
        #expect(HGSSParticleTextureSampler.vertexColor(32767, emitter: 16) == 15)
    }

    @Test func mirroredRepeatAlternatesTilesIncludingNegativeCoordinates() {
        let positive = (0..<12).map { HGSSParticleTextureSampler.index($0,
            dimension: 4, repeats: true, mirrors: true, negative: false) }
        let negative = (0..<12).map { HGSSParticleTextureSampler.index($0,
            dimension: 4, repeats: true, mirrors: true, negative: true) }
        #expect(positive == [0, 1, 2, 3, 3, 2, 1, 0, 0, 1, 2, 3])
        #expect(negative == positive)
    }

    @Test func ordinaryRepeatWrapsNegativeCoordinates() {
        let samples = (0..<8).map { HGSSParticleTextureSampler.index($0,
            dimension: 4, repeats: true, mirrors: false, negative: true) }
        #expect(samples == [3, 2, 1, 0, 3, 2, 1, 0])
    }

    @Test func clampExtendsEdgesInsteadOfRepeatingOrFlipping() {
        let positive = (0..<8).map { HGSSParticleTextureSampler.index($0,
            dimension: 4, repeats: false, mirrors: false, negative: false) }
        let negative = (0..<8).map { HGSSParticleTextureSampler.index($0,
            dimension: 4, repeats: false, mirrors: false, negative: true) }
        #expect(positive == [0, 1, 2, 3, 3, 3, 3, 3])
        #expect(negative == [0, 0, 0, 0, 0, 0, 0, 0])
    }
}
