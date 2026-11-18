import Foundation
import Testing
@testable import PetPresentation

struct HGSSMoveSpriteTracksTests {
    @Test func clawsUseFourCopiesAndDelayedRightHandAnimation() {
        let task = HGSSMoveScript.TaskEvent(frame: 4, id: 22, arguments: [4], duration: 40, sprite: true)
        let samples = HGSSMoveSpriteTracks.samples(for: task, at: 9, actor: .zero,
            target: .init(x: 300, y: 100), animationDuration: 20)
        #expect(samples.count == 4)
        #expect(samples[0].position.x == 236 && samples[2].position.x == 364)
        #expect(samples[0].scaleX == -1 && samples[2].scaleX == 1)
        #expect(samples[0].tick == 6 && samples[2].tick == 0)
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 44, actor: .zero, target: .zero, animationDuration: 20).isEmpty)
    }

    @Test func icicleSpearUsesSourceArcAndDurationRatherThanGenericTypeMotion() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 17, arguments: [-15, -5, 10, 32], duration: 11, sprite: true)
        let samples = HGSSMoveSpriteTracks.samples(for: task, at: 4, actor: .init(x: 100, y: 200),
            target: .init(x: 300, y: 100), animationDuration: 1)
        #expect(samples.count == 1)
        #expect(samples[0].position.y < 145)
        #expect(samples[0].rotation != 0)
        // The OBJ leads the callback count by one frame, so the last pose is callback 9.
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 100) == 10)
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 10, actor: .init(x: 100, y: 200),
            target: .init(x: 300, y: 100), animationDuration: 1).isEmpty)
    }

    @Test func angryMarkPopsOnBothSidesWithSourceHold() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 10, arguments: [], duration: 24, sprite: true)
        let target = CGPoint(x: 300, y: 100)
        let first = HGSSMoveSpriteTracks.samples(for: task, at: 1, actor: .zero, target: target, animationDuration: 1)
        let hold = HGSSMoveSpriteTracks.samples(for: task, at: 10, actor: .zero, target: target, animationDuration: 1)
        let second = HGSSMoveSpriteTracks.samples(for: task, at: 14, actor: .zero, target: target, animationDuration: 1)
        #expect(first.first?.position.x == 348)
        #expect(hold.isEmpty)
        #expect(second.first?.position.x == 252)
    }

    @Test func frenzyPlantUsesEightStationaryStaggeredVines() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 24, arguments: [8], duration: 156, sprite: true)
        let first = HGSSMoveSpriteTracks.samples(for: task, at: 0, actor: .zero,
            target: .init(x: 400, y: 200), animationDuration: 4)
        #expect(first.count == 8)
        #expect(first[0].position == CGPoint(x: 40, y: 20))
        #expect(first[7].position == CGPoint(x: 320, y: 160))
        #expect(first[0].tick == 1 && first[7].tick == 0)
        let later = HGSSMoveSpriteTracks.samples(for: task, at: 30, actor: .zero,
            target: .init(x: 400, y: 200), animationDuration: 4)
        #expect(later[0].position == first[0].position)
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 155, actor: .zero,
            target: .zero, animationDuration: 4).isEmpty)
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 4) == 156)
    }

    @Test func zeroDelayPalettePulseUsesRepeatOperandAndOnlyHoldsFirstCycle() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 34,
            arguments: [2, 0, 2, 13311, 10, 3], duration: 52)
        let first = HGSSMoveTaskVisuals.frame(tasks: [task], at: 6)
        let second = HGSSMoveTaskVisuals.frame(tasks: [task], at: 33)
        #expect(first.actorTint?.amount == 5.0 / 16)
        #expect(second.actorTint?.amount == 5.0 / 16)
        #expect(first.targetTint == nil)
    }

    @Test func swallowUsesLiteralSideToSideThenRotationAtFixedHeight() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 26, arguments: [0,24,0], duration: 72, sprite: true)
        let target = CGPoint(x: 300, y: 100)
        let first = HGSSMoveSpriteTracks.samples(for: task, at: 0, actor: .zero, target: target, animationDuration: 1)
        let rotate = HGSSMoveSpriteTracks.samples(for: task, at: 43, actor: .zero, target: target, animationDuration: 1)
        #expect(first[0].position == CGPoint(x: 310, y: 124))
        #expect(rotate[0].position.y == 124 && rotate[0].rotation > 0)
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 1) == 72)
        // Move 266's capture hides the leftward pass behind the picture.
        func behind(_ age: Int) -> Bool {
            HGSSMoveSpriteTracks.samples(for: task, at: age, actor: .zero, target: target, animationDuration: 1)[0].behindActor
        }
        #expect(!behind(9) && behind(10) && behind(30) && !behind(31))
    }

    @Test func scaryFaceGrowsBesideActorAndStretchesOnlyActorHeight() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 7, arguments: [], duration: 44, sprite: true)
        let actor = CGPoint(x: 100, y: 200)
        let face = HGSSMoveSpriteTracks.samples(for: task, at: 31, actor: actor, target: .zero, animationDuration: 1)
        #expect(face[0].position == CGPoint(x: 164, y: 152))
        #expect(face[0].scaleY == 307.0 / 256)
        #expect(face[0].tick == 62 && face[0].opacity == 1)
        // The fade-out starts one frame ahead of the callback count.
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 32, actor: actor, target: .zero, animationDuration: 1)[0].opacity == 7.0 / 8)
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 41, actor: actor, target: .zero, animationDuration: 1).isEmpty)
        let stretch = HGSSMoveTaskVisuals.frame(tasks: [task], at: 12)
        #expect(stretch.actorScale.height == 1.5) // SDK FX_Div rounds the fx12 increment.
        #expect(stretch.actorScale.width == 1 && stretch.targetScale.height == 1)
    }

    @Test func constrictRevealsFourBandsThenSqueezesOnlyTheirWidth() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 5, arguments: [], duration: 59, sprite: true)
        let early = HGSSMoveSpriteTracks.samples(for: task, at: 4, actor: .zero, target: .zero, animationDuration: 1)
        let squeezed = HGSSMoveSpriteTracks.samples(for: task, at: 29, actor: .zero, target: .zero, animationDuration: 1)
        #expect(early.count == 1 && early[0].position.y == 32)
        #expect(squeezed.count == 4 && squeezed[0].scaleX == 204.0 / 256)
        #expect(squeezed[1].scaleX < 0 && squeezed[1].scaleY == 1)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 18).targetOffset.x == 8)
    }

    @Test func bonemerangTravelsOutAboveAndReturnsBelowThenActorRecovers() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 6, arguments: [], duration: 41, sprite: true)
        let actor = CGPoint(x: 100, y: 200), target = CGPoint(x: 300, y: 100)
        let outward = HGSSMoveSpriteTracks.samples(for: task, at: 12, actor: actor, target: target, animationDuration: 1)
        let returning = HGSSMoveSpriteTracks.samples(for: task, at: 23, actor: actor, target: target, animationDuration: 1)
        #expect(outward[0].position.y < 150 && returning[0].position.y > 150)
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 7, actor: actor, target: target, animationDuration: 1).isEmpty)
        #expect(outward[0].tick == 8) // Two cell frames per tick on the move 155 capture.
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 4).actorOffset.x == -32)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 39).actorOffset.x == 0)
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 29, actor: actor, target: target, animationDuration: 1).isEmpty)
    }

    @Test func foresightSearchesSixSourceLineSegments() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 8, arguments: [], duration: HGSSMoveForesightTracks.duration, sprite: true)
        let target = CGPoint(x: 300, y: 100)
        let waiting = HGSSMoveSpriteTracks.samples(for: task, at: 4, actor: .zero, target: target, animationDuration: 1)
        let firstCorner = HGSSMoveSpriteTracks.samples(for: task, at: 12, actor: .zero, target: target, animationDuration: 1)
        let finish = HGSSMoveSpriteTracks.samples(for: task, at: 83, actor: .zero, target: target, animationDuration: 1)
        #expect(waiting[0].position == target)
        #expect(firstCorner[0].position == CGPoint(x: 380, y: 180))
        #expect(finish[0].position == CGPoint(x: 300, y: 100)) // The move 193 capture ends back on the target.
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 94).targetTint?.amount == 10.0 / 16)
    }

    @Test func grudgeOrbitsSixCopiesWithSourceDepthAndAnimatedCells() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 15, arguments: [], duration: 53, sprite: true)
        let samples = HGSSMoveSpriteTracks.samples(for: task, at: 10,
            actor: CGPoint(x: 100, y: 200), target: .zero, animationDuration: 1)
        #expect(samples.count == 6)
        #expect(Set(samples.map { $0.position.x }).count > 1)
        #expect(samples.contains { $0.behindActor } && samples.contains { !$0.behindActor })
        // The flame cell animation advances two ticks per frame.
        #expect(samples.allSatisfy { $0.tick == 20 && abs($0.position.x - 100) <= 100 })
        // An opposing user runs the orbit backwards from the same phases, so flame i mirrors the
        // player's flame (6 - i) horizontally and keeps its vertical phase (within the 4-unit
        // phase rounding of 6 * 0x2AAA).
        let mirrored = HGSSMoveSpriteTracks.samples(for: task, at: 10,
            actor: CGPoint(x: 100, y: 200), target: .zero, attackerIsPlayer: false, animationDuration: 1)
        #expect((0..<6).allSatisfy { index in
            let player = samples[index].position, opponent = mirrored[(6 - index) % 6].position
            return abs((player.x - 100) + (opponent.x - 100)) <= 2 && abs(player.y - opponent.y) <= 2
        })
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 1) == 53)
    }

    @Test func lockOnWaitsMovesChangesSequenceAndBlinks() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 9, arguments: [], duration: 83, sprite: true)
        let target = CGPoint(x: 300, y: 100)
        let wait = HGSSMoveSpriteTracks.samples(for: task, at: 17, actor: .zero, target: target, animationDuration: 1)
        let first = HGSSMoveSpriteTracks.samples(for: task, at: 21, actor: .zero, target: target, animationDuration: 1)
        let lock = HGSSMoveSpriteTracks.samples(for: task, at: 44, actor: .zero, target: target, animationDuration: 1)
        #expect(wait[0].position == CGPoint(x: 220, y: 20))
        #expect(first[0].position == CGPoint(x: 380, y: 180))
        // The locked sequence advances two animation ticks per frame.
        #expect(lock[0].position == target && lock[0].sequence == 1 && lock[0].tick == 2)
        #expect(!HGSSMoveSpriteTracks.samples(for: task, at: 62, actor: .zero, target: target, animationDuration: 1).isEmpty)
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 63, actor: .zero, target: target, animationDuration: 1).isEmpty)
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 67, actor: .zero, target: target, animationDuration: 1).isEmpty)
        #expect(!HGSSMoveSpriteTracks.samples(for: task, at: 68, actor: .zero, target: target, animationDuration: 1).isEmpty)
        #expect(!HGSSMoveSpriteTracks.samples(for: task, at: 82, actor: .zero, target: target, animationDuration: 1).isEmpty)
        // Measured white blend: the background peaks one frame after the battlers.
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 53).backgroundTint?.amount == 0)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 53).actorTint?.amount == 14.0 / 16)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 55).backgroundTint?.amount == 1)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 55).actorTint?.amount == 1)
    }

    @Test func batonPassUsesBothOriginalSequenceDurationsThenShrinksAndDeparts() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 13, arguments: [], duration: 26, sprite: true)
        let durations: (Int) -> Int = { $0 == 0 ? 3 : 4 }
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 3) == nil)
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 3, sequenceDuration: durations) == 26)
        let actor = CGPoint(x: 100, y: 200)
        let opening = HGSSMoveSpriteTracks.samples(for: task, at: 1, actor: actor, target: .zero,
            animationDuration: 3, sequenceDuration: durations)
        #expect(opening[0].sequence == 0 && opening[0].tick == 2)
        let closed = HGSSMoveSpriteTracks.samples(for: task, at: 12, actor: actor, target: .zero,
            animationDuration: 3, sequenceDuration: durations)
        #expect(closed[0].sequence == 1 && closed[0].position == actor)
        let departed = HGSSMoveSpriteTracks.samples(for: task, at: 24, actor: actor, target: .zero,
            animationDuration: 3, sequenceDuration: durations)
        #expect(departed[0].position == CGPoint(x: 100, y: 0))
        let shrink = HGSSMoveTaskVisuals.frame(tasks: [task], at: 7,
            spriteSequenceDuration: { _, sequence in durations(sequence) })
        #expect(shrink.actorScale.width == 0.5)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 12,
            spriteSequenceDuration: { _, sequence in durations(sequence) }).actorOpacity == 0)
    }

    @Test func helpingHandUsesOriginalScreenCoordinatesAndPairedSequences() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 20, arguments: [6], duration: 57, sprite: true)
        let initial = HGSSMoveSpriteTracks.samples(for: task, at: 0, actor: .zero, target: .zero, animationDuration: 1)
        #expect(initial[0].position == CGPoint(x: 160, y: 100))
        #expect(initial[1].position == CGPoint(x: 360, y: 200))
        #expect(initial[0].tick == 9 && initial[0].opacity == 2.0 / 16)
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 21, actor: .zero, target: .zero, animationDuration: 1).isEmpty)
        let final = HGSSMoveSpriteTracks.samples(for: task, at: 39, actor: .zero, target: .zero, animationDuration: 1)
        #expect(final[0].position == CGPoint(x: 174, y: 160))
        #expect(final[1].position == CGPoint(x: 336, y: 160))
        #expect(final[0].sequence == 2 && final[1].sequence == 3 && final[0].tick == 87)
    }

    @Test func ingrainUsesSourceGroundRootsPalettePulseAndSeededStagger() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 23, arguments: [4], duration: 124, sprite: true)
        let samples = HGSSMoveSpriteTracks.samples(for: task, at: 55, actor: CGPoint(x:100,y:200),
            target: .zero, animationDuration: 1, seed: 123)
        #expect(samples.count == 4)
        #expect(samples[0].position == CGPoint(x:36,y:280))
        #expect(samples[1].position == CGPoint(x:180,y:288))
        #expect(samples[1].scaleX == -1 && samples[2].scaleX == -1)
        #expect(samples.allSatisfy { $0.tintRGB555 == 32767 && $0.tintAmount == 10.0 / 16 })
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 123, actor: .zero,
            target: .zero, animationDuration: 1).isEmpty)
    }

    @Test func assistRunsSeededTwelvePawBarrierAndFlightStateMachines() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 21, arguments: [12], duration: 100, sprite: true)
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 1) == 51)
        let first = HGSSMoveSpriteTracks.samples(for: task, at: 23, actor: .zero, target: .zero,
            animationDuration: 1, seed: 123)
        let repeatSamples = HGSSMoveSpriteTracks.samples(for: task, at: 23, actor: .zero, target: .zero,
            animationDuration: 1, seed: 123)
        let otherSeed = HGSSMoveSpriteTracks.samples(for: task, at: 23, actor: .zero, target: .zero,
            animationDuration: 1, seed: 124)
        #expect(first.count == 12 && first.allSatisfy { $0.sequence == 0 && $0.tick == 24 })
        #expect(first.map(\.position) == repeatSamples.map(\.position))
        #expect(first.map(\.position) != otherSeed.map(\.position))
        let duration = HGSSMoveSpriteTracks.duration(for: task, animationDuration: 1, seed: 123)!
        #expect(duration > 40 && duration < 100)
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: duration - 1, actor: .zero,
            target: .zero, animationDuration: 1, seed: 123).isEmpty)
    }

    @Test func meanLookPulsesThenPlaysEyeAndUsesHardwarePlaneBrightness() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 11, arguments: [], duration: 124, sprite: true)
        let pulse = HGSSMoveSpriteTracks.samples(for: task, at: 0, actor: .zero, target: .zero, animationDuration: 120)
        #expect(pulse[0].scaleX == 1.375 && pulse[0].tick == 62)
        let open = HGSSMoveSpriteTracks.samples(for: task, at: 52, actor: .zero, target: .zero, animationDuration: 120)
        #expect(open[0].tick == 2 && open[0].opacity == 0.5)
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 120) == 124)
        let flash = HGSSMoveTaskVisuals.frame(tasks: [task], at: 90)
        #expect(flash.screenBrightness == 16 && flash.screenBrightnessPlanes == 0xD)
        #expect(flash.actorTint == nil)
    }

    @Test func tormentStaggersSixSymbolsAndRestartsTheirOriginalNANR() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 12, arguments: [], duration: 91, sprite: true)
        #expect(HGSSMoveSpriteTracks.tormentStarts(animationDuration: 69) == [0,19,38,49,60,71])
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 69) == 91)
        let early = HGSSMoveSpriteTracks.samples(for: task, at: 9, actor: .zero, target: .zero, animationDuration: 69)
        #expect(early.count == 1 && early[0].sequence == 1 && early[0].tick == 0)
        let all = HGSSMoveSpriteTracks.samples(for: task, at: 82, actor: .zero, target: .zero, animationDuration: 69)
        #expect(all.count == 6 && all.allSatisfy { $0.sequence == 0 && $0.tick == 55 })
        let squash = HGSSMoveTaskVisuals.frame(tasks: [task], at: 3, spriteSequenceDuration: { _,_ in 69 })
        #expect(squash.actorScale.width == 230.0 / 256 && squash.actorScale.height == 204.0 / 256)
    }

    @Test func trickUsesOriginalItemsDescentAndFiveExchangeArcs() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 3, arguments: [2], duration: 120, sprite: true)
        let visible = HGSSMoveSpriteTracks.samples(for: task, at: 48, actor: .zero, target: .zero, animationDuration: 1)
        #expect(visible[0].position == CGPoint(x:200,y:212) && visible[1].position == CGPoint(x:360,y:182))
        #expect(visible[0].opacity == 1 && visible[0].tick == 2)
        #expect(visible[0].behindActor && !visible[1].behindActor)
        let swap = HGSSMoveSpriteTracks.samples(for: task, at: 60, actor: .zero, target: .zero, animationDuration: 1)
        #expect(swap[0].position.x == 360 && swap[1].position.x == 200)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 9).actorScale.height == 179.0 / 256)
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 1) == 120)
    }

    @Test func kinesisRunsSourceEllipsesStaggerAndIndependentBlendWeights() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 2, arguments: [], duration: 209, sprite: true)
        let actor = CGPoint(x:100,y:200)
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 96) == 209)
        let first = HGSSMoveSpriteTracks.samples(for: task, at: 41, actor: actor, target: .zero, animationDuration: 96)
        let second = HGSSMoveSpriteTracks.samples(for: task, at: 49, actor: actor, target: .zero, animationDuration: 96)
        #expect(first.count == 2 && second.count == 3)
        #expect(second[1].position != second[2].position)
        #expect(second[1].blendAlphaA == 31 && second[1].blendAlphaB == 31)
        let animation = HGSSMoveSpriteTracks.samples(for: task, at: 81, actor: actor, target: .zero, animationDuration: 96)
        #expect(animation.count == 1 && animation[0].tick == 1)
        let transition = HGSSMoveSpriteTracks.samples(for: task, at: 176, actor: actor, target: .zero, animationDuration: 96)
        #expect(transition[0].blendAlphaA == 30 && transition[0].blendAlphaB == 1)
    }

    @Test func nativeBlinkAndTranslationRespectSourceCallbackClocks() {
        let blink = HGSSMoveScript.TaskEvent(frame:0,id:50,arguments:[2,0],duration:5)
        #expect(HGSSMoveTaskVisuals.duration(taskID:50,args:[2,0]) == 5)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[blink],at:0).actorOpacity == 1)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[blink],at:1).actorOpacity == 0)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[blink],at:4).actorOpacity == 1)
        let vanish = HGSSMoveScript.TaskEvent(frame: 0, id: 15, arguments: [], duration: 27)
        let reappear = HGSSMoveScript.TaskEvent(frame: 27, id: 50, arguments: [2, 0], duration: 5)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [vanish, reappear], at: 27).actorOpacity == 0)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [vanish, reappear], at: 28).actorOpacity == 1)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [vanish, reappear], at: 32).actorOpacity == 1)
        let move = HGSSMoveScript.TaskEvent(frame:0,id:51,arguments:[3,8,264],duration:6)
        #expect(HGSSMoveTaskVisuals.duration(taskID:51,args:[3,8,264]) == 6)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[move],at:0).targetOffset.x == 0)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[move],at:1).targetOffset.x == 0)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[move],at:2).targetOffset.x == -6)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[move],at:8).targetOffset.x == -18)
    }

    @Test func nativeRoarExitsAtSourceScreenEdgeThenRestoresCanonicalAnchor() {
        let exit = HGSSMoveScript.TaskEvent(frame:0,id:61,arguments:[8,2],duration:4)
        let reset = HGSSMoveScript.TaskEvent(frame:4,id:62,arguments:[8],duration:0)
        let actor = CGPoint(x:128,y:224), target = CGPoint(x:384,y:96)
        #expect(HGSSMoveTaskVisuals.duration(taskID:61,args:[8,2]) == 4)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[exit],at:0,actorPoint:actor,targetPoint:target).targetOffset.x == 0)
        let first = HGSSMoveTaskVisuals.frame(tasks:[exit],at:1,actorPoint:actor,targetPoint:target)
        #expect(first.targetOffset.x == 144)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[exit],at:3,actorPoint:actor,targetPoint:target).targetOffset.x == 288)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[exit,reset],at:4,actorPoint:actor,targetPoint:target).targetOffset == .zero)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[exit],at:0).targetOffset == .zero)
    }

    @Test func stockpileBodyPreservesSourceShakeAndResetsAffineScale() {
        let args = [70,120,10,5,15]
        #expect(HGSSMoveAffineTasks.duration(id:53,args:args) == 35)
        #expect(HGSSMoveAffineTasks.sample(id:53,args:args,at:10)?.scale.width == 179.0 / 256)
        #expect(HGSSMoveAffineTasks.sample(id:53,args:args,at:34)?.scale.width == 1)
        #expect(HGSSMoveAffineTasks.sample(id:53,args:args,at:50)?.xOffset == 2)
        let task = HGSSMoveScript.TaskEvent(frame:0,id:53,arguments:args,duration:35)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:50).actorOffset.x == 4)
    }

    @Test func charmAndFlailUseSourceRotationPivotsAndIntegerClocks() {
        let charm = HGSSMoveScript.TaskEvent(frame:0,id:25,arguments:[0],duration:34)
        let peak = HGSSMoveTaskVisuals.frame(tasks:[charm],at:3)
        #expect(peak.actorRotation == 2730.0 * 360 / 65536)
        #expect(peak.actorPivot == CGPoint(x:-32,y:100) && peak.actorOffset.y == 4)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[charm],at:9).actorRotation < 0)
        let flail = HGSSMoveScript.TaskEvent(frame:0,id:27,arguments:[0],duration:34)
        #expect(HGSSMoveTaskVisuals.duration(taskID:27,args:[0]) == 34)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[flail],at:0).actorRotation == 0)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[flail],at:1).actorRotation == -1214.0 * 360 / 65536)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[flail],at:5).actorRotation == 1213.0 * 360 / 65536)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[flail],at:33).actorRotation == 0)
    }

    @Test func nativeShakeInitializesBeforeFirstStepAndSupportsAllBattlerSelector() {
        let shake = HGSSMoveScript.TaskEvent(frame:0,id:36,arguments:[2,0,3,1,320],duration:13)
        #expect(HGSSMoveTaskVisuals.duration(taskID:36,args:shake.arguments) == 13)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[shake],at:0).actorOffset == .zero)
        let first = HGSSMoveTaskVisuals.frame(tasks:[shake],at:2)
        #expect(first.actorOffset.x == 4 && first.targetOffset.x == 4)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[shake],at:8).actorOffset.x == -4)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[shake],at:11).actorOffset == .zero)
        // Move 223: a shake created while an earlier one is displaced keeps that displacement as its base.
        let earlier = HGSSMoveScript.TaskEvent(frame:0,id:36,arguments:[1,0,1,2,264],duration:10)
        let later = HGSSMoveScript.TaskEvent(frame:5,id:36,arguments:[4,0,1,1,264],duration:6)
        let base = HGSSMoveTaskVisuals.frame(tasks:[earlier],at:4).targetOffset.x
        #expect(base != 0)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[earlier, later],at:7).targetOffset.x
            == HGSSMoveTaskVisuals.frame(tasks:[later],at:7).targetOffset.x + base)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[earlier, later],at:30).targetOffset.x == base)
        let clone = HGSSMoveScript.TaskEvent(frame:0,id:36,arguments:[2,0,3,1,514],duration:13)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[clone],at:1).actorOffset == .zero)
    }

    @Test func peckRotatesSelectedDefenderWithSourcePivotAndCleanup() {
        let task = HGSSMoveScript.TaskEvent(frame:0,id:4,arguments:[65535,63714,2],duration:7)
        #expect(HGSSMoveTaskVisuals.duration(taskID:4,args:task.arguments) == 7)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:0).targetRotation == 0)
        let peak = HGSSMoveTaskVisuals.frame(tasks:[task],at:2)
        #expect(peak.targetRotation == 1821.0 * 360 / 65536)
        #expect(peak.targetPivot == CGPoint(x:-80,y:80))
        let finish = HGSSMoveTaskVisuals.frame(tasks:[task],at:7)
        #expect(finish.targetRotation == 0 && finish.targetPivot == .zero)
    }

    @Test func submissionLoopsEllipseThenRestoresPoseAndEarthquakeUsesSteppedPhases() {
        let loop = HGSSMoveScript.TaskEvent(frame:0,id:10,arguments:[7,10,2],duration:71)
        #expect(HGSSMoveTaskVisuals.duration(taskID:10,args:loop.arguments) == 71)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[loop],at:0).actorOffset == .zero)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[loop],at:1).actorOffset.x == -38)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[loop],at:71).actorOffset == .zero)
        let quake = HGSSMoveScript.TaskEvent(frame:0,id:24,arguments:[0],duration:180)
        #expect(HGSSMoveTaskVisuals.duration(taskID:24,args:[0]) == 180)
        let scroll = HGSSMoveTaskVisuals.frame(tasks:[quake],at:10)
        #expect(scroll.actorOffset == .zero && scroll.backgroundOffset.x == 24)
        #expect(scroll.backgroundPaletteFades.first?.rgb555 == 0 && scroll.backgroundPaletteFades.first?.amount == 10)
        let picture = HGSSMoveTaskVisuals.frame(tasks:[quake],at:11)
        #expect(picture.actorOffset.x == 24 && picture.targetOffset.x == 24 && picture.backgroundOffset == .zero)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[quake],at:13).backgroundPaletteFades.isEmpty)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[quake],at:32).backgroundPaletteFades.first?.rgb555 == 32767)
    }

    @Test func metronomeUsesFirstCallbackScaleAndTruncatedRotationEndpoints() {
        let task = HGSSMoveScript.TaskEvent(frame:0,id:4,arguments:[],duration:49,sprite:true)
        let first = HGSSMoveSpriteTracks.samples(for:task,at:0,actor:.zero,target:.zero,animationDuration:1)
        #expect(first[0].scaleX == 53.0 / 256)
        let rotation = HGSSMoveSpriteTracks.samples(for:task,at:12,actor:.zero,target:.zero,animationDuration:1)
        #expect(rotation[0].rotation == -7284.0 * 360 / 65536)
        #expect(HGSSMoveSpriteTracks.samples(for:task,at:48,actor:.zero,target:.zero,animationDuration:1).isEmpty)
    }

    @Test func teleportUsesProvidedSourceFootDistanceThenLeavesAndVanishes() {
        let task = HGSSMoveScript.TaskEvent(frame:0,id:15,arguments:[],duration:27)
        let actor = CGPoint(x:128,y:224)
        #expect(HGSSMoveTaskVisuals.duration(taskID:15,args:[]) == 27)
        let stretch = HGSSMoveTaskVisuals.frame(tasks:[task],at:11,actorPoint:actor,actorFootDistanceDS:30)
        #expect(stretch.actorScale.height == 459.0 / 256 && stretch.actorOffset.y == -48)
        #expect(!stretch.actorAnchorsFeet && stretch.diagnostics.isEmpty)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:18,actorPoint:actor,actorFootDistanceDS:30).actorOffset.y == -226)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:27,actorPoint:actor,actorFootDistanceDS:30).actorOpacity == 0)
        #expect(!HGSSMoveTaskVisuals.frame(tasks:[task],at:10).diagnostics.isEmpty)
    }

    @Test func magnitudeMapsActualPacketPowerToOriginalShakeRank() {
        let task = HGSSMoveScript.TaskEvent(frame:0,id:28,arguments:[1],duration:44)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:1,movePower:70).actorOffset == .zero)
        let power70 = HGSSMoveTaskVisuals.frame(tasks:[task],at:2,movePower:70)
        #expect(power70.actorOffset.x == 10 && power70.targetOffset.x == 10)
        // The BG scroll reaches the display one frame before the Pokepic quads.
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:1,movePower:70).backgroundOffset == CGPoint(x:10,y:6))
        #expect(power70.backgroundOffset == .zero)
        #expect(power70.diagnostics.isEmpty)
        let missing = HGSSMoveTaskVisuals.frame(tasks:[task],at:1)
        #expect(missing.backgroundOffset == CGPoint(x:4,y:0) && !missing.diagnostics.isEmpty)
    }

    @Test func digCropCarriesSourceTextureRectAndBodyTranslation() {
        let task = HGSSMoveScript.TaskEvent(frame:0,id:67,arguments:[2,0,0,8,10],duration:91)
        let crop = HGSSMoveTaskVisuals.frame(tasks:[task],at:10,actorFootDistanceDS:30)
        #expect(crop.actorCrop == CGRect(x:0,y:0,width:80,height:62))
        #expect(crop.actorOffset.y == 16 && !crop.actorAnchorsFeet)
        #expect(crop.actorScale == CGSize(width:1,height:1))
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:91,actorFootDistanceDS:30).actorCrop == nil)
        #expect(!HGSSMoveTaskVisuals.frame(tasks:[task],at:9).diagnostics.isEmpty)
    }

    @Test func snatchCarriesSourceDepthRowsAndFinalFixedPointPosition() {
        let task = HGSSMoveScript.TaskEvent(frame:0,id:71,arguments:[2],duration:50)
        #expect(HGSSMoveTaskVisuals.duration(taskID:71,args:[2]) == 50)
        let behind = HGSSMoveTaskVisuals.frame(tasks:[task],at:17,actorPoint:CGPoint(x:128,y:224))
        #expect(behind.actorZ == -650 && behind.actorOffset.y == -128)
        let end = HGSSMoveTaskVisuals.frame(tasks:[task],at:49,attackerIsPlayer:false,actorPoint:CGPoint(x:384,y:96))
        #expect(end.actorZ == -640 && end.actorOffset.x == -2)
    }

    @Test func unknownSpriteTaskIsExplicitlyUnported() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 1000, arguments: [], duration: 1, sprite: true)
        #expect(HGSSMoveSpriteTracks.duration(for: task, animationDuration: 12) == nil)
        #expect(HGSSMoveSpriteTracks.samples(for: task, at: 0, actor: .zero, target: .zero, animationDuration: 12).isEmpty)
    }
    @Test func nightShadeTargetShakesFourCyclesAndSamplesBothBlackFadeEndpoints() {
        #expect(HGSSMoveTaskVisuals.duration(taskID:18,args:[]) == 36)
        let task = HGSSMoveScript.TaskEvent(frame:0,id:18,arguments:[],duration:36)
        let start = HGSSMoveTaskVisuals.frame(tasks:[task],at:0)
        #expect(start.targetOffset == .zero && start.targetTint?.amount == 0)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:1).targetOffset.x == 8)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:3).targetOffset.x == -8)
        let peak = HGSSMoveTaskVisuals.frame(tasks:[task],at:16)
        #expect(peak.targetOffset.x == -2 && peak.targetTint?.amount == 1)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:17).targetTint?.amount == 1)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:33).targetTint?.amount == 0)
    }

    @Test func returnBobsAfterItsSetupCallback() {
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 29, arguments: [], duration: 33)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 1).actorOffset.y == 0)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 2).actorOffset.y == 10)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 7).actorOffset.y == 62)
    }

    @Test func nativeThirtySeparatesShoveAndReturnCompletionCallbacks() {
        #expect(HGSSMoveTaskVisuals.duration(taskID:30,args:[]) == 90)
        let task = HGSSMoveScript.TaskEvent(frame:0,id:30,arguments:[],duration:90)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:0).actorOffset == .zero)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:1).actorOffset == .zero)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:2,attackerIsPlayer:false).actorOffset.x == -8)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:66).actorOffset.x == 32)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:68).actorOffset.x == 64)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:68).targetOffset.x == 0)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:69).targetOffset.x == 32)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:79).actorOffset.x == 0)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:81,attackerIsPlayer:false).targetOffset.x == -56)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:88).targetOffset.x == 0)
    }

    @Test func nightmareCropUsesRawPicturePointAndSourceShadowHeight() {
        let task = HGSSMoveScript.TaskEvent(frame:0,id:79,arguments:[],duration:158)
        #expect(HGSSMoveTaskVisuals.duration(taskID:79,args:[]) == 158)
        let missing = HGSSMoveTaskVisuals.frame(tasks:[task],at:0)
        #expect(missing.diagnostics.contains { $0.contains("Nightmare requires") })
        let first = HGSSMoveTaskVisuals.frame(tasks:[task],at:1,targetPoint:CGPoint(x:384,y:96),targetShadowHeightDS:16)
        #expect(first.targetCrop == CGRect(x:0,y:76,width:79,height:2))
        #expect(first.targetOpacity == 8.0 / 31 && !first.targetAnchorsFeet)
        let same = HGSSMoveTaskVisuals.frame(tasks:[task],at:1,targetIsActor:true,actorPoint:CGPoint(x:128,y:224),actorShadowHeightDS:18)
        #expect(same.actorCrop == first.targetCrop && same.targetCrop == nil)
        let finish = HGSSMoveTaskVisuals.frame(tasks:[task],at:157,targetPoint:CGPoint(x:384,y:96),targetShadowHeightDS:16)
        #expect(finish.targetCrop == nil && finish.targetOpacity == 1)
    }

    @Test func acidArmorHidesOriginalOnlyWhileTheCopiedBackgroundIsVisible() {
        let task = HGSSMoveScript.TaskEvent(frame:0,id:12,arguments:[],duration:69)
        #expect(HGSSMoveTaskVisuals.duration(taskID:12,args:[]) == 69)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:0).diagnostics.contains { $0.contains("Acid Armor requires") })
        let hidden = HGSSMoveTaskVisuals.frame(tasks:[task],at:66,actorPoint:CGPoint(x:128,y:224),actorShadowHeightDS:18)
        #expect(hidden.actorOpacity == 0)
        let restored = HGSSMoveTaskVisuals.frame(tasks:[task],at:67,actorPoint:CGPoint(x:128,y:224),actorShadowHeightDS:18)
        #expect(restored.actorOpacity == 1)
    }

    @Test func fakeOutImmediatelyStretchesTargetThenReturnsWithSourceFootCorrection() {
        #expect(HGSSMoveTaskVisuals.duration(taskID:43,args:[]) == 10)
        let task = HGSSMoveScript.TaskEvent(frame:0,id:43,arguments:[],duration:10)
        // The 3D Pokepic shows each callback's squash one frame later.
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:0,targetFootDistanceDS:30).targetScale == CGSize(width:1,height:1))
        let peak = HGSSMoveTaskVisuals.frame(tasks:[task],at:4,targetFootDistanceDS:30)
        #expect(peak.targetScale == CGSize(width:179.0 / 256,height:3))
        #expect(peak.targetOffset == CGPoint(x:0,y:-120) && !peak.targetAnchorsFeet)
        let reverse = HGSSMoveTaskVisuals.frame(tasks:[task],at:6,targetFootDistanceDS:30)
        #expect(reverse.targetScale.height < 3 && reverse.targetScale.height > 2)
        let clean = HGSSMoveTaskVisuals.frame(tasks:[task],at:10,targetFootDistanceDS:30)
        #expect(clean.targetScale == CGSize(width:1,height:1) && clean.targetOffset == .zero)
    }

    @Test func newHelperBodyTracksPreserveEndpointsAndSourceDurations() {
        #expect(HGSSMoveTaskVisuals.duration(taskID:56,args:[]) == 2)
        #expect(HGSSMoveTaskVisuals.duration(taskID:59,args:[]) == 22)
        #expect(HGSSMoveTaskVisuals.duration(taskID:70,args:[]) == 38)
        #expect(HGSSMoveTaskVisuals.duration(taskID:77,args:[0,2,3]) == 5)
        let glow = HGSSMoveScript.TaskEvent(frame:0,id:59,arguments:[],duration:22)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[glow],at:4).actorOffset.x == 96)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[glow],at:100).actorOffset.x == 0)
        let baton = HGSSMoveScript.TaskEvent(frame:0,id:77,arguments:[0,2,3],duration:5)
        let initial = HGSSMoveTaskVisuals.frame(tasks:[baton],at:0,actorPoint:CGPoint(x:128,y:224))
        #expect(initial.actorOffset.x == -96)
        let final = HGSSMoveTaskVisuals.frame(tasks:[baton],at:100,actorPoint:CGPoint(x:128,y:224))
        #expect(final.actorOffset.x == -288)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[baton],at:0).diagnostics.contains { $0.contains("Baton Pass movement requires") })
    }

    @Test func bodyLinearTasksMirrorSelectedBattlerAndUseOriginalFixedPointSteps() {
        #expect(HGSSMoveTaskVisuals.duration(taskID:52,args:[3,8,264]) == 5)
        let target = HGSSMoveScript.TaskEvent(frame:0,id:52,arguments:[3,8,264],duration:5)
        //Selected enemy reverses8DS; source first update floors -8/3 to-3.
        #expect(HGSSMoveTaskVisuals.frame(tasks:[target],at:0).targetOffset.x == -6)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[target],at:2).targetOffset.x == -18)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[target],at:0,attackerIsPlayer:false).targetOffset.x == 4)
        let both = HGSSMoveScript.TaskEvent(frame:0,id:57,arguments:[3,8,5,264],duration:5)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[both],at:0).targetOffset == CGPoint(x:-6,y:-4))
        let alias = HGSSMoveTaskVisuals.frame(tasks:[both],at:0,targetIsActor:true)
        #expect(alias.actorOffset == CGPoint(x:4,y:2) && alias.targetOffset == .zero)
    }
    @Test func overlappingLinearTasksWriteAbsolutePositionsAndTheLastWriterWins() {
        // Bide variant 1: both tasks move the self-targeted actor from the same tick. The later
        // task bases itself on the earlier one's first write and overrides it from then on.
        let tasks = [HGSSMoveScript.TaskEvent(frame:0,id:57,arguments:[2,-14,-4,258],duration:4),
                     HGSSMoveScript.TaskEvent(frame:0,id:57,arguments:[4,14,4,264],duration:6)]
        func x(_ tick: Int) -> Double { HGSSMoveTaskVisuals.frame(tasks:tasks,at:tick,targetIsActor:true).actorOffset.x }
        #expect([0, 1, 2, 3, 5].map(x) == [-8, 0, 6, 14, 14])
        #expect(HGSSMoveTaskVisuals.frame(tasks:tasks,at:3,targetIsActor:true).actorOffset.y == 4)
    }
    @Test func selectorOneRotationWithoutPivotArgumentsTurnsAboutTheOrigin() {
        // D0E8 zeroes the shared registers past the given arguments (Skull Bash variant 1).
        let bare = HGSSMoveScript.TaskEvent(frame:0,id:4,arguments:[65535,68265,10,1],duration:23)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[bare],at:2).actorPivot == .zero)
        let pivoted = HGSSMoveScript.TaskEvent(frame:0,id:4,arguments:[65535,68265,10,1,0,64],duration:23)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[pivoted],at:2).actorPivot == CGPoint(x:0,y:128))
    }
    @Test func extrasensoryHidesOnlyThePictureCopiedToBackground() {
        let task = HGSSMoveScript.TaskEvent(frame:0,id:37,arguments:[],duration:56)
        let hidden = HGSSMoveTaskVisuals.frame(tasks:[task],at:54,targetPoint:CGPoint(x:384,y:96),targetShadowHeightDS:16)
        #expect(hidden.targetOpacity == 0 && hidden.actorOpacity == 1)
        let restored = HGSSMoveTaskVisuals.frame(tasks:[task],at:55,targetPoint:CGPoint(x:384,y:96),targetShadowHeightDS:16)
        #expect(restored.targetOpacity == 1)
        let alias = HGSSMoveTaskVisuals.frame(tasks:[task],at:1,targetIsActor:true,actorPoint:CGPoint(x:128,y:224),actorShadowHeightDS:18)
        #expect(alias.actorOpacity == 0 && alias.targetOpacity == 1)
        #expect(HGSSMoveTaskVisuals.frame(tasks:[task],at:0).diagnostics.contains { $0.contains("Extrasensory requires") })
    }

    @Test func backgroundShakeTargetsOriginalBgRegisterWithoutMovingTheOtherLayer() {
        let bg2 = HGSSMoveScript.TaskEvent(frame:0,id:68,arguments:[4,2,1,1,0,1],duration:5)
        let sample = HGSSMoveTaskVisuals.frame(tasks:[bg2],at:0)
        #expect(sample.bg2Offset == CGPoint(x:8,y:4) && sample.backgroundOffset == .zero)
        let bg3 = HGSSMoveScript.TaskEvent(frame:0,id:36,arguments:[4,2,1,1,1024],duration:7)
        let selected = HGSSMoveTaskVisuals.frame(tasks:[bg3],at:1)
        #expect(selected.backgroundOffset == CGPoint(x:8,y:0) && selected.bg2Offset == .zero)
    }

}
