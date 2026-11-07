import AppKit
import Foundation
import Testing
@testable import PetPresentation

private final class MoveSpriteTestResources: NSObject {}

@MainActor
struct HGSSMoveSpriteEffectsTests {
    @Test func everyOriginalSpriteCombinationAndFrameLoads() throws {
        let bundle = Bundle(for: MoveSpriteTestResources.self)
        let catalog = try #require(HGSSMoveSpriteEffects.load(bundle: bundle))
        #expect(catalog.resources.count == 28)
        #expect(catalog.diagnostics.isEmpty)
        #expect(catalog.sources.count == 4)
        for resource in catalog.resources.values {
            #expect(catalog.resource(for: resource.resourceIDs)?.resourceIDs == resource.resourceIDs)
            for (index, sequence) in resource.sequences.enumerated() {
                #expect(resource.duration(sequence: index) > 0)
                #expect(sequence.frames.allSatisfy { $0.duration > 0 })
                for frame in sequence.frames {
                    let image = try #require(catalog.image(for: frame, bundle: bundle))
                    #expect(image.size == CGSize(width: frame.width, height: frame.height))
                }
            }
        }
    }

    @Test func sourceCellOriginIsRetainedInsteadOfCenterCropping() throws {
        let bundle = Bundle(for: MoveSpriteTestResources.self)
        let catalog = try #require(HGSSMoveSpriteEffects.load(bundle: bundle))
        let wave = try #require(catalog.resource(for: [0, 0, 0, 0, 0, 0]))
        let frame = try #require(wave.frame(at: 0))
        #expect(frame.originX == -87)
        #expect(frame.originY == -40)
        #expect(frame.width == 190)
        #expect(frame.height == 64)
        #expect(wave.duration() == 4)
        #expect(wave.isFinished(at: 3) == false)
        #expect(wave.isFinished(at: 4))
    }

    @Test func originalOnceAndLoopFrameDurations() throws {
        let json = #"{"resourceIDs":[1,1,1,1],"sequences":[{"playMode":1,"loopStart":0,"frames":[{"image":"a","originX":0,"originY":0,"width":8,"height":8,"cell":0,"duration":2},{"image":"b","originX":0,"originY":0,"width":8,"height":8,"cell":1,"duration":3}]},{"playMode":2,"loopStart":1,"frames":[{"image":"a","originX":0,"originY":0,"width":8,"height":8,"cell":0,"duration":2},{"image":"b","originX":0,"originY":0,"width":8,"height":8,"cell":1,"duration":3},{"image":"c","originX":0,"originY":0,"width":8,"height":8,"cell":2,"duration":4}]}]}"#
        let resource = try JSONDecoder().decode(HGSSMoveSpriteEffects.Resource.self, from: Data(json.utf8))
        #expect(resource.frame(at: 1)?.cell == 0)
        #expect(resource.frame(at: 2)?.cell == 1)
        #expect(resource.frame(at: 100)?.cell == 1)
        #expect(resource.isFinished(at: 5))
        #expect(resource.frame(at: 1, sequence: 1)?.cell == 0)
        #expect(resource.frame(at: 2, sequence: 1)?.cell == 1)
        #expect(resource.frame(at: 5, sequence: 1)?.cell == 2)
        #expect(resource.frame(at: 9, sequence: 1)?.cell == 1)
        #expect(resource.isFinished(at: 100, sequence: 1) == false)
        #expect(resource.frame(at: 0, sequence: 9) == nil)
    }
}
