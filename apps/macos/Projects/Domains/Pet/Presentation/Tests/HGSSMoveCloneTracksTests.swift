import CoreGraphics
import Foundation
import Testing
@testable import PetPresentation

struct HGSSMoveCloneTracksTests {
    private typealias Tracks = HGSSMoveCloneTracks
    private var context: Tracks.Context {
        .init(actorIsPlayer: true, actor: .init(center: CGPoint(x: 128, y: 220), back: true),
              target: .init(center: CGPoint(x: 384, y: 120), back: false))
    }
    @Test func transformCloneDoesNotInheritNative40TemporaryPictureHide() throws {
        var hidden = context
        hidden = .init(actorIsPlayer: true,
            actor: .init(center: context.actor.center, back: true, visible: false), target: context.target)
        let events = [Tracks.Event(frame: 0, opcode: 58, args: [0, 0, 0, 0]),
                      .init(frame: 0, opcode: 69, args: [0, 1, 0, 0], nativeTask: true)]
        let first = try #require(Tracks.sample(events: events, at: 0, context: hidden).samples.first)
        let middle = try #require(Tracks.sample(events: events, at: 7, context: hidden).samples.first)
        #expect(first.visible && middle.visible)
        #expect(first.mosaicSize != middle.mosaicSize)
        // D98C checks attr6 VANISHED, not attr14's temporary native40 hide.
        let vanished = Tracks.Context(actorIsPlayer: true,
            actor: .init(center: context.actor.center, back: true, vanished: true), target: context.target)
        #expect(Tracks.sample(events: events, at: 0, context: vanished).samples.first?.visible == false)
    }

    @Test func mosaicRegisterIsSharedByEveryPreviouslyEnabledCopy() {
        let events = [Tracks.Event(frame: 0, opcode: 58, args: [0, 0, 0, 0]),
                      .init(frame: 0, opcode: 58, args: [0, 0, 1, 1]),
                      .init(frame: 0, opcode: 69, args: [0, 1, 0, 0], nativeTask: true),
                      .init(frame: 5, opcode: 69, args: [1, -1, 15, 15], nativeTask: true)]
        let first = Tracks.sample(events: events, at: 0, context: context).samples
        #expect(first[0].mosaicSize == CGSize(width: 3, height: 3))
        #expect(first[1].mosaicSize == nil)
        let replaced = Tracks.sample(events: events, at: 5, context: context).samples
        #expect(replaced.allSatisfy { $0.mosaicSize == CGSize(width: 14, height: 14) })
        #expect(Tracks.sample(events: events, at: 30, context: context).samples.allSatisfy { $0.mosaicSize == CGSize(width: 1, height: 1) })
    }

    @Test func native38InterpolatesIndependentHardwareCoefficientsAndPersists() throws {
        let events = [Tracks.Event(frame: 0, opcode: 58, args: [0, 0, 0, 0]),
                      .init(frame: 0, opcode: 58, args: [1, 0, 1, 0]),
                      .init(frame: 2, opcode: 38, args: [1, 16, 0, 7, 15, 4], nativeTask: true)]
        #expect(Tracks.duration(taskID: 38, args: events[2].args) == 6)
        let first = Tracks.sample(events: events, at: 2, context: context).samples
        #expect(first[0].blendAlphaA == 16 && first[0].blendAlphaB == 7)
        #expect(first[1].blendAlphaA == nil)
        // Measured on the move 413 capture: the creation frame shows the start value and
        // every later frame is one step ahead of its age.
        let middle = try #require(Tracks.sample(events: events, at: 3, context: context).samples.first)
        #expect(middle.blendAlphaA == 8 && middle.blendAlphaB == 11)
        let end = try #require(Tracks.sample(events: events, at: 40, context: context).samples.first)
        #expect(end.blendAlphaA == 0 && end.blendAlphaB == 15)
    }
    @Test func snapshotDoesNotFollowMovementUnlessRequested() throws {
        let events = [Tracks.Event(frame: 2, opcode: 58, args: [0, 0, 1, 3])]
        let receipt = Tracks.sample(events: events, at: 20, context: context) { time in
            .init(actorIsPlayer: true, actor: .init(center: CGPoint(x: time, y: 220), back: true), target: context.target)
        }
        let clone = try #require(receipt.samples.first)
        #expect(clone.center.x == 2)
        #expect(clone.snapshotFrame == 2 && clone.resourceIndex == 3)
        #expect(clone.snapshotPose.back && clone.drawPriority == 100 && clone.bgPriority == 1)
        #expect(receipt.diagnostics.isEmpty)
    }
    @Test func stopFollowerFreezesCenterAndDeletionIsSeparate() throws {
        let events = [Tracks.Event(frame: 0, opcode: 58, args: [0, 1, 0, 0]),
                      .init(frame: 5, opcode: 61, args: [0]), .init(frame: 9, opcode: 60, args: [0])]
        let track: (Int) -> Tracks.Context = { time in
            .init(actorIsPlayer: true, actor: .init(center: CGPoint(x: time, y: 220), back: true), target: context.target)
        }
        // Script deletion reaches the same main tick's OAM, one app frame before its command frame.
        #expect(Tracks.sample(events: events, at: 7, context: context, poseAtFrame: track).samples.first?.center.x == 5)
        #expect(Tracks.sample(events: events, at: 8, context: context, poseAtFrame: track).samples.isEmpty)
    }
    @Test func cloneVisibilityUsesIndependentGraphAndManagerFreeIsImmediate() {
        let events = [Tracks.Event(frame: 0, opcode: 58, args: [1, 0, 4, 0]),
                      .init(frame: 1, opcode: 79, args: [0, 4, 0, 0, 0, 0, 0, 0]),
                      .init(frame: 2, opcode: 82, args: [2, 0, 4]),
                      .init(frame: 3, opcode: 81, args: [4, 1]), .init(frame: 5, opcode: 59, args: [])]
        #expect(Tracks.sample(events: events, at: 1, context: context).samples.count == 1)
        #expect(Tracks.sample(events: events, at: 2, context: context).samples.first?.visible == false)
        #expect(Tracks.sample(events: events, at: 3, context: context).samples.first?.visible == true)
        #expect(Tracks.sample(events: events, at: 4, context: context).samples.isEmpty)
    }
    @Test func basicTask75TicksThenHidesWithoutMovingSnapshot() {
        let args = [0, 3, 2, 20, 0]
        #expect(Tracks.duration(taskID: 75, args: args) == 3)
        let events = [Tracks.Event(frame: 0, opcode: 58, args: [0, 0, 0, 0]),
                      .init(frame: 1, opcode: 75, args: args, nativeTask: true)]
        let running = Tracks.sample(events: events, at: 2, context: context).samples.first
        #expect(running?.visible == true && running?.animationTick == 2)
        #expect(running?.bgPriority == 3 && running?.drawPriority == 20)
        #expect(running?.center == context.actor.center)
        // The copy is still drawn on its last counter callback (move 461 tick 111).
        #expect(Tracks.sample(events: events, at: 3, context: context).samples.first?.visible == true)
        #expect(Tracks.sample(events: events, at: 4, context: context).samples.first?.visible == false)
        #expect(Tracks.duration(taskID: 75, args: [0, 3, 0, 0, 0, 1]) == 3)
        #expect(Tracks.duration(taskID: 75, args: [0, 30, 0, 0, 2]) == 0)
    }
    @Test func singleBattleSelectorsUseSourcePartnerAndMissingTypeFallbacks() {
        let enemyActs = Tracks.Context(actorIsPlayer: false, actor: context.target, target: context.actor)
        let events = [Tracks.Event(frame: 0, opcode: 58, args: [4, 0, 0, 0]),
                      .init(frame: 0, opcode: 58, args: [6, 0, 1, 1])]
        let result = Tracks.sample(events: events, at: 0, context: enemyActs)
        #expect(result.samples.first?.source == .target)
        #expect(result.samples.first?.snapshotPose.back == true)
        #expect(result.samples.count == 2)
        #expect(result.samples[1].source == .target)
        #expect(result.diagnostics.isEmpty)
    }
    @Test func destinyBondBindsExistingCopiesAndRetainsImageSnapshots() {
        var context = self.context
        context = .init(actorIsPlayer:true,actor:.init(center:context.actor.center,back:true,footDistanceDS:30,shadowHeightDS:18),target:context.target)
        let events = [Tracks.Event(frame:0,opcode:58,args:[0,0,0,7]),
                      .init(frame:0,opcode:58,args:[1,0,1,8]),
                      .init(frame:1,opcode:32,args:[],nativeTask:true)]
        let result = Tracks.sample(events:events,at:26,context:context)
        #expect(result.diagnostics.isEmpty)
        #expect(result.samples[0].resourceIndex == 7 && result.samples[0].source == .actor)
        #expect(result.samples[1].resourceIndex == 8 && result.samples[1].source == .target)
        #expect(result.samples[0].visible == false && result.samples[1].visible)
        #expect(result.samples[1].pivot == CGPoint(x:0,y:80))
        #expect(result.samples[1].center.y == context.target.center.y - 112)
        #expect(result.samples.allSatisfy { $0.blendAlphaA == 8 && $0.blendAlphaB == 8 })
    }
    @Test func tailGlowMovesExistingCopiesAndTintsTheirSharedPalette() {
        let events = [Tracks.Event(frame:0,opcode:58,args:[0,0,0,2]),
                      .init(frame:0,opcode:58,args:[0,0,1,3]),
                      .init(frame:2,opcode:59,args:[],nativeTask:true)]
        let samples = Tracks.sample(events:events,at:9,context:context).samples
        #expect(samples[0].center.x == context.actor.center.x + 96)
        #expect(samples[1].center.x < samples[0].center.x)
        #expect(samples.allSatisfy { $0.paletteTone == 196 && $0.bgPriority == 2 })
        #expect(samples.allSatisfy { $0.blendAlphaA == 8 && $0.blendAlphaB == 8 })
    }
    @Test func objectWindowNativeCopiesNeverBecomeOrdinaryVisibleArtworkAtCleanup() {
        let create = [Tracks.Event(frame:0,opcode:58,args:[0,0,0,2]),
                      .init(frame:0,opcode:58,args:[0,0,1,3])]
        let voice = Tracks.sample(events:create + [.init(frame:1,opcode:55,args:[],nativeTask:true)],at:200,context:context)
        #expect(voice.samples[0].objectWindow && !voice.samples[1].objectWindow)
        #expect(voice.samples[1].blendAlphaA == 16 && voice.samples[1].blendAlphaB == 2)
        let power = Tracks.sample(events:create + [.init(frame:1,opcode:56,args:[],nativeTask:true)],at:10,context:context)
        #expect(power.samples[0].objectWindow && power.samples[0].scale.width == CGFloat(Float(bitPattern:0x3f99999a)))
        #expect(power.samples[1].scale == CGSize(width:1,height:1))
    }
    @Test func rolePlayRequiresTargetFacingOffsetAndPreservesCopyIdentity() {
        var context = self.context
        context.targetActorFacingYOffsetDS = 6
        let events = [Tracks.Event(frame:0,opcode:58,args:[1,0,0,9]),
                      .init(frame:0,opcode:58,args:[0,0,1,10]),
                      .init(frame:0,opcode:58,args:[0,0,2,11]),
                      .init(frame:1,opcode:70,args:[],nativeTask:true)]
        let start = Tracks.sample(events:events,at:1,context:context)
        #expect(start.samples[0].resourceIndex == 9 && start.samples[0].source == .target)
        #expect(start.samples[0].center.y == 236)
        #expect(start.samples[0].drawPriority == 0)
        #expect(Tracks.sample(events:events,at:30,context:context).samples[0].visible == false)
        let missing = Tracks.sample(events:events,at:1,context:self.context)
        #expect(missing.diagnostics.contains { $0.contains("Role Play clone requires") })
    }

    @Test func darkVoidSubtypeSinksExistingSnapshotAndHidesAtExactTaskCompletion() {
        let args = [0,60,255,255,0,1,1]
        let events = [Tracks.Event(frame:0,opcode:58,args:[1,0,0,7]),
                      .init(frame:1,opcode:75,args:args,nativeTask:true)]
        let early = Tracks.sample(events:events,at:25,context:context)
        #expect(early.diagnostics.isEmpty)
        #expect(early.samples[0].resourceIndex == 7 && early.samples[0].snapshotFrame == 0)
        #expect(early.samples[0].center.y == context.target.center.y + 40)
        #expect(early.samples[0].visible)
        #expect(Tracks.sample(events:events,at:60,context:context).samples[0].visible == false)
        #expect(Tracks.duration(taskID:75,args:args) == 60)
    }

    @Test func managedShakePacksSelectedCopiesAndTicksWhileHoldingOffset() {
        let events = [Tracks.Event(frame:0,opcode:58,args:[0,0,0,4]),
                      .init(frame:0,opcode:58,args:[1,0,1,5]),
                      .init(frame:1,opcode:36,args:[3,2,2,1,520],nativeTask:true)]
        let first = Tracks.sample(events:events,at:3,context:context).samples
        #expect(first[0].center == CGPoint(x:context.actor.center.x + 6,y:context.actor.center.y + 4))
        #expect(first[0].animationTick == 1 && first[1].center == context.target.center)
        let held = Tracks.sample(events:events,at:4,context:context).samples[0]
        #expect(held.center == first[0].center && held.animationTick == 2)
        let negative = Tracks.sample(events:events,at:7,context:context).samples[0]
        #expect(negative.center.x == context.actor.center.x - 6 && negative.animationTick == 5)
        let finish = Tracks.sample(events:events,at:10,context:context).samples[0]
        #expect(finish.center == context.actor.center && finish.animationTick == 7)
        #expect(HGSSMoveManagedShakeTracks.slots(args:[3,2,1,1,526]) == [0,1,2])
        #expect(HGSSMoveManagedShakeTracks.slots(args:[3,2,1,1,770]).isEmpty)
    }

    @Test func overlappingManagedShakesSubmitBothPosesForTheSamePackedSlot() {
        let events = [Tracks.Event(frame: 0, opcode: 58, args: [0, 0, 0, 4]),
                      .init(frame: 0, opcode: 36, args: [-20, 0, 1, 10, 514], nativeTask: true),
                      .init(frame: 0, opcode: 36, args: [20, 0, 1, 10, 516], nativeTask: true)]
        let draws = Tracks.sample(events: events, at: 2, context: context).samples
        #expect(draws.map(\.center.x) == [context.actor.center.x + 40, context.actor.center.x - 40])
    }

    @Test func copyIsOnlyDrawnWhileADrawingNativeTaskRuns() {
        // Only callbacks that push the copy sprite manager to OAM show the copy in singles.
        let drawing = HGSSMoveScript.TaskEvent(frame: 10, id: 35, arguments: [], duration: 5)
        let silent = HGSSMoveScript.TaskEvent(frame: 0, id: 40, arguments: [], duration: 100)
        let sprite = HGSSMoveScript.TaskEvent(frame: 0, id: 35, arguments: [], duration: 100, sprite: true)
        #expect(!Tracks.isDrawn(tasks: [drawing, silent, sprite], at: 9))
        #expect(Tracks.isDrawn(tasks: [drawing, silent, sprite], at: 10))
        #expect(Tracks.isDrawn(tasks: [drawing, silent, sprite], at: 13))
        #expect(!Tracks.isDrawn(tasks: [drawing, silent, sprite], at: 14))
    }
}
