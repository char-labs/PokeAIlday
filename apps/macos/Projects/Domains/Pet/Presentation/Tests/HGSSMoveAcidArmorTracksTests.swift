import Foundation
import Testing
@testable import PetPresentation

struct HGSSMoveAcidArmorTracksTests {
    @Test func copiedPictureUsesRawPictureCentreAndShadowHeight() {
        let frame = HGSSMoveAcidArmorTracks.frame(at:0,actorPicturePoint:CGPoint(x:128,y:224),shadowHeightDS:18,attackerIsPlayer:true)!
        #expect(frame.pictureOriginDS == CGPoint(x:24,y:54))
        #expect(frame.rows.count == 192 && frame.rows[0].sourceOffsetXDS == -24)
        #expect(frame.rows[45].sourceOffsetYDS == -54) //row46 writes predecessor45, integer delta truncates0
        #expect(frame.hidesActor && frame.blendAlphaA == 31 && frame.blendAlphaB == 0)
    }
    @Test func rasterStopsBeforeHoldAndRestoresActorAfterReverseBlend() {
        let hold = HGSSMoveAcidArmorTracks.frame(at:42,actorPicturePoint:CGPoint(x:128,y:224),shadowHeightDS:18,attackerIsPlayer:true)!
        #expect(hold.rows.allSatisfy { $0.sourceOffsetXDS == -24 && $0.sourceOffsetYDS == -54 })
        #expect(hold.blendAlphaA == 0 && hold.blendAlphaB == 31)
        let restored = HGSSMoveAcidArmorTracks.frame(at:67,actorPicturePoint:CGPoint(x:128,y:224),shadowHeightDS:18,attackerIsPlayer:true)!
        #expect(!restored.hidesActor && restored.blendAlphaA == 31 && restored.blendAlphaB == 0)
        #expect(HGSSMoveAcidArmorTracks.duration == 69)
    }
}
