import CoreGraphics
import Testing
@testable import PetPresentation

struct HGSSMoveDarkVoidTracksTests {
    @Test func sourceForcedStepsAndWindowRectanglesRemainDeterministic() throws {
        let args = [0,60,255,255,0,1,0]
        func sample(_ age:Int) throws -> HGSSMoveDarkVoidTracks.Sample {
            try #require(HGSSMoveDarkVoidTracks.sample(args:args,at:age,originalCenter:CGPoint(x:384,y:96),seed:0))
        }
        #expect(try sample(4).offset == .zero)
        #expect(try sample(7).offset.y == 8)
        #expect(try sample(12).offset.y == 16)
        #expect(try sample(17).offset.y == 24)
        #expect(try sample(24).offset.y == 40)
        #expect(try sample(24).windowDS == CGRect(x:0,y:160,width:128,height:32))
        #expect(try sample(59).visible == false && !sample(59).windowEnabled)
        let alternate = try #require(HGSSMoveDarkVoidTracks.sample(args:[0,60,255,255,0,1,1],at:0,originalCenter:.zero))
        #expect(alternate.windowDS == CGRect(x:128,y:86,width:128,height:106))
        #expect(alternate.insidePlanes == 0x2f && alternate.outsidePlanes == 0x3f)
    }
}
