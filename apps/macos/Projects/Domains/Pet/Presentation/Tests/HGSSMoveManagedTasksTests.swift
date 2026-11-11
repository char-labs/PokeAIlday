import Foundation
import Testing
@testable import PetPresentation

struct HGSSMoveManagedTasksTests {
    @Test func affineCloneUsesUniformScalePackedDurationsAndSourceFootDistance() {
        let args = [1,8,10,12,10,1,589833,0]
        #expect(HGSSMoveManagedTasks.duration(taskID:35,args:args) == 24)
        let first = HGSSMoveManagedTasks.frame(taskID:35,args:args,at:0,sourceFootDistanceDS:30)
        #expect(first?.slot == 0 && first?.sourceActor == false)
        #expect(first?.scale == CGSize(width:1,height:1) && first?.offset == nil)
        let peak = HGSSMoveManagedTasks.frame(taskID:35,args:args,at:10,sourceFootDistanceDS:30)
        #expect(peak?.scale?.width == 307.0 / 256)
        #expect(peak?.offset == CGPoint(x:0,y:-12))
        #expect(peak?.blendAlphaA == 8 && peak?.blendAlphaB == 8)
        #expect(peak?.diagnostics.isEmpty == true)
        #expect(HGSSMoveManagedTasks.frame(taskID:35,args:args,at:50,sourceFootDistanceDS:30)?.scale?.width == 255.0 / 256)
    }

    @Test func managedPaletteUsesCustomDelayStepAndPersistsFinalColor() {
        let args = [2,3,2,0,10,32767]
        #expect(HGSSMoveManagedTasks.duration(taskID:63,args:args) == 16)
        let before = HGSSMoveManagedTasks.frame(taskID:63,args:args,at:14)
        #expect(before?.selector == 2 && before?.tintAmount == 8.0 / 16)
        #expect(HGSSMoveManagedTasks.frame(taskID:63,args:args,at:15)?.tintAmount == 10.0 / 16)
        #expect(HGSSMoveManagedTasks.frame(taskID:63,args:args,at:100)?.tintAmount == 10.0 / 16)
        let instant = [2,0,1,14,14,6342]
        #expect(HGSSMoveManagedTasks.duration(taskID:63,args:instant) == 1)
        #expect(HGSSMoveManagedTasks.frame(taskID:63,args:instant,at:0)?.tintRGB555 == 6342)
    }
    @Test func nightShadeCloneRetainsLiteralScaleUntilItsDelayedAffinePhase() {
        #expect(HGSSMoveManagedTasks.duration(taskID:17,args:[]) == 52)
        // Clone poses reach the display one frame after their callback.
        #expect(HGSSMoveManagedTasks.frames(taskID:17,args:[],at:0)[0].hidden == true)
        let first = HGSSMoveManagedTasks.frames(taskID:17,args:[],at:1)[0]
        #expect(first.slot == 0 && first.scale?.width == CGFloat(Float(bitPattern:0x3fb33333)))
        #expect(first.blendAlphaA == 4 && first.blendAlphaB == 27)
        let hold = HGSSMoveManagedTasks.frames(taskID:17,args:[],at:42)[0]
        #expect(hold.scale == first.scale && hold.blendAlphaA == 16 && hold.blendAlphaB == 15)
        let shrink = HGSSMoveManagedTasks.frames(taskID:17,args:[],at:43,reversed:true)[0]
        #expect(shrink.scale == CGSize(width:-345.0 / 256,height:345.0 / 256))
        #expect(HGSSMoveManagedTasks.frames(taskID:17,args:[],at:50)[0].scale == CGSize(width:1,height:1))
        #expect(HGSSMoveManagedTasks.frames(taskID:17,args:[],at:50)[0].hidden == false)
        #expect(HGSSMoveManagedTasks.frames(taskID:17,args:[],at:51)[0].hidden == true)
    }

    @Test func quickAttackTrailCopiesStartTwoFramesApart() {
        func hidden(_ tick: Int) -> [Bool] { HGSSMoveManagedTasks.frames(taskID:8,args:[],at:tick).map { $0.hidden == true } }
        #expect(hidden(2) == [true,true])
        #expect(hidden(3) == [false,true] && hidden(4) == [false,true])
        #expect(hidden(5) == [false,false])
        #expect(hidden(12) == [false,false] && hidden(13) == [true,false])
        #expect(hidden(14) == [true,false] && hidden(15) == [true,true])
    }

    @Test func nativeTwentyThreeRunsTwoLoopsAndIndependentAlphaOutAndBack() {
        #expect(HGSSMoveManagedTasks.duration(taskID:23,args:[]) == 85)
        let created = HGSSMoveManagedTasks.frames(taskID:23,args:[],at:0)[0]
        #expect(created.hidden != true && created.blendAlphaA == 15 && created.blendAlphaB == 0)
        let first = HGSSMoveManagedTasks.frames(taskID:23,args:[],at:1)[0]
        #expect(first.blendAlphaA == 15 && first.blendAlphaB == 1)
        #expect(HGSSMoveManagedTasks.frames(taskID:23,args:[],at:31)[0].blendAlphaA == 0)
        #expect(HGSSMoveManagedTasks.frames(taskID:23,args:[],at:49)[0].blendAlphaA == 0)
        #expect(HGSSMoveManagedTasks.frames(taskID:23,args:[],at:50)[0].blendAlphaA == 0)
        #expect(HGSSMoveManagedTasks.frames(taskID:23,args:[],at:82)[0].blendAlphaA == 16)
        #expect(HGSSMoveManagedTasks.frames(taskID:23,args:[],at:82)[0].hidden == false)
    }

    @Test func nativeTwentySixSelectsPictureAndRetainsSourceLineEndpoint() {
        #expect(HGSSMoveManagedTasks.duration(taskID:26,args:[0]) == 22)
        let first = HGSSMoveManagedTasks.frames(taskID:26,args:[0],at:0)[0]
        #expect(first.sourceActor == false && first.offset == .zero)
        let end = HGSSMoveManagedTasks.frames(taskID:26,args:[1],at:20)[0]
        #expect(end.sourceActor == true && end.offset == CGPoint(x:-40,y:40))
        // The copy fades out against the second target.
        #expect(end.blendAlphaA == 0 && end.blendAlphaB == 30)
    }

}
