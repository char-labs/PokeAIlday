import Foundation

/// Source sprite-task choreography (overlay_07 dispatch table0223649C).
/// Coordinates are native 2× DS pixels. Unported tasks intentionally return no invented trajectory.
enum HGSSMoveSpriteTracks {
    struct Sample {
        var position: CGPoint
        var sequence = 0
        var tick = 0
        var scaleX = 1.0
        var scaleY = 1.0
        var rotation = 0.0
        var opacity = 1.0
        var pivot = CGPoint.zero
        var behindActor = false
        var tintRGB555: Int?
        var tintAmount = 0.0
        var blendAlphaA: Int?
        var blendAlphaB: Int?
    }

    static func duration(for task: HGSSMoveScript.TaskEvent, animationDuration: Int,
                         sequenceDuration: ((Int) -> Int)? = nil, seed: UInt32 = 0) -> Int? {
        guard task.sprite else { return nil }
        switch task.id {
        case -2, -1: return 0
        case 1: return 117
        case 2: return kinesisFrames(actor: .zero, attackerIsPlayer: true, animationDuration: animationDuration).count
        case 3: return 120
        case 4: return 49
        case 5: return 59
        case 6: return 41
        case 7: return 44
        case 8: return HGSSMoveForesightTracks.duration
        case 9: return 83
        case 13:
            guard let sequenceDuration else { return nil }
            return batonOpeningTicks(sequenceDuration(0)) + max(1, sequenceDuration(1)) + 20
        case 15: return 53
        case 10: return 24
        case 11: return meanLookFadeOut(animationDuration: animationDuration) + 12
        case 12:
            let frames = max(0, (animationDuration - 55 + 1) / 2)
            return 6 * (max(9, frames) + 1) + 22 + frames + 2
        case 17: return task.arguments.count >= 4 ? max(1, task.arguments[2]) : nil
        case 18: return fakeOutFadeOut(animationDuration: animationDuration) + 11
        case 19: return 61
        case 20: return 57
        case 21: return assistFrames(seed: seed).count
        case 22: return 40
        case 23: return 124
        case 24: return 156
        case 26: return swallowFrames.count
        case 25: return max(1, animationDuration) + 1
        default: return nil
        }
    }

    /// The game LCG state both move 275 captures hold when the root task starts; it gives the root
    /// counters 8, 12 and 15 (the same state as the player-side Dark Void capture).
    static let capturedIngrainSeed: UInt32 = 0x02B32A14

    static func samples(for task: HGSSMoveScript.TaskEvent, at frame: Int,
                        actor: CGPoint, target: CGPoint, attackerIsPlayer: Bool = true,
                        animationDuration: Int, sequenceDuration: ((Int) -> Int)? = nil, seed: UInt32 = 0, reversed: Bool = false,
                        siblings: [HGSSMoveScript.TaskEvent] = []) -> [Sample] {
        let age = frame - task.frame
        // Every icicle callback redraws all icicle actors, so a newer icicle shows once more at
        // its previous pose while an older icicle task is still running (move 333 capture).
        let olderIcicleDraws = task.id == 17 && siblings.contains { other in
            guard other.sprite, other.id == 17, other.frame < task.frame, other.arguments.count >= 4 else { return false }
            let otherAge = frame - other.frame
            return otherAge >= 0 && otherAge <= max(1, other.arguments[2]) - 2
        }
        guard task.sprite, age >= (olderIcicleDraws ? -1 : 0), task.stopFrame.map({ frame < $0 }) ?? true else { return [] }
        if task.id == -1 {
            return [Sample(position: target, tick: age)]
        }
        guard let lifetime = duration(for: task, animationDuration: animationDuration, sequenceDuration: sequenceDuration, seed: seed), age < lifetime else { return [] }
        let side = attackerIsPlayer ? 1.0 : -1.0
        switch task.id {
        case 1:
            let starts = [8, 13, 18], periods = [2, 1, 3]
            let counter = age + 1
            let scaleStep = min(10,max(0,age - 45))
            let scaleX = Double((256 * 4096 + HGSSMoveFixedMath.increment(delta:153 - 256,count:10) * scaleStep) >> 12) / 256
            let alpha = age < 100 ? 15.0 / 16 : max(0, Double(114 - age) / 16)
            return (0..<3).compactMap { index in
                let visible = age >= 44 || (counter >= starts[index] && ((counter - starts[index] + 1) / periods[index]) % 2 == 1)
                guard visible else { return nil }
                return Sample(position: .init(x: target.x, y: target.y + Double(32 - 4 * index) * 2),
                              tick: age, scaleX: scaleX, opacity: alpha,
                              blendAlphaA: Int(alpha * 16), blendAlphaB: 15 - Int(alpha * 16))
            }
        case 2:
            return kinesisFrames(actor: actor, attackerIsPlayer: attackerIsPlayer, animationDuration: animationDuration)[age]
        case 3:
            return (reversed ? reversedTrickFrames : trickFrames)[age]
        case 4:
            guard age < 48 else { return [] }
            let fixedScale: Int
            if age < 8 { fixedScale = (25 * 4096 + (231 * 4096 / 8) * (age + 1)) >> 12 }
            else if age < 39 { fixedScale = 256 }
            else { fixedScale = (256 * 4096 - (231 * 4096 / 8) * min(8,age - 38)) >> 12 }
            let scale = Double(fixedScale) / 256
            let start = attackerIsPlayer ? -184 : 0, peak = attackerIsPlayer ? -7284 : 7280
            var angle = 0 // No rotation is written before the first swing.
            if age >= 9 {
                let phase = min(29,age - 9), leg = phase / 5, step = min(4,phase % 5 + 1)
                let from = leg % 2 == 0 ? start : peak, to = leg % 2 == 0 ? peak : start
                angle = from + ((to - from) / 4) * step
            }
            return [Sample(position: .init(x: actor.x + 80 * side, y: actor.y), sequence: attackerIsPlayer ? 0 : 1,
                           scaleX: scale, scaleY: scale, rotation: Double(angle) * 360 / 65536,
                           pivot: .init(x: -24 * side, y: 24))]
        case 5:
            guard age < 58 else { return [] }
            let phaseAge = age - 22
            var scale = 1.0
            if phaseAge >= 0 {
                let phase = min(3, phaseAge / 9), step = min(8, phaseAge % 9 + 1)
                let from = phase % 2 == 0 ? 256 : 204, to = phase % 2 == 0 ? 204 : 256
                scale = Double((from * 4096 + HGSSMoveFixedMath.increment(delta: to - from, count: 8) * step) >> 12) / 256
            }
            return (0..<4).compactMap { index in
                guard age >= (index + 1) * 4 else { return nil }
                return Sample(position: .init(x: target.x, y: target.y + Double(16 - index * 10) * 2),
                    tick: max(0, age - (index + 1) * 4), scaleX: scale * (index % 2 == 1 ? -1 : 1))
            }
        case 6:
            guard (8..<29).contains(age) else { return [] }
            let returning = age >= 19
            let step = returning ? age - 18 : min(10, age - 7)
            let start = returning ? target : actor, end = returning ? actor : target
            func coordinate(_ a: Double, _ b: Double) -> Double {
                let from = Int(a / 2), to = Int(b / 2)
                return Double((from * 4096 + HGSSMoveFixedMath.increment(delta:to - from,count:10) * step) >> 12) * 2
            }
            let angle = (0x3fff + ((0xbfff - 0x3fff) / 10) * step) & 65535
            // The FX cosine table holds −4096 at the turning point, where the float cosine falls just short (move 155 tick 28).
            let arc = floor(HGSSParticleSimulation.cosine(angle) * (returning ? -32 : 32) / 4096) * 2
            return [Sample(position: .init(x: coordinate(start.x, end.x), y: coordinate(start.y, end.y) + arc), tick: (age - 8) * 2)]
        case 7:
            guard age < 41 else { return [] }
            let step = min(32, age + 1)
            // Source converts .5→1.2 into fx8 before the 32-update interpolation.
            let from = 128, to = 307
            let scale = Double((from * 4096 + HGSSMoveFixedMath.increment(delta:to - from,count:32) * step) >> 12) / 256
            let rise = attackerIsPlayer ? -24 : 8
            let dy = (HGSSMoveFixedMath.increment(delta:rise,count:32) * step) >> 12
            // The fade-out shows one frame ahead of the callback count on the reference capture.
            let fade = age - 31
            let alpha = fade <= 0 ? 1 : max(0, 1 - Double(fade) / 8)
            return [Sample(position: .init(x: actor.x + side * 64, y: actor.y + Double(dy) * 2),
                tick: age * 2, scaleX: scale, scaleY: scale, opacity: alpha,
                blendAlphaA: fade <= 0 ? 31 : max(0, 16 - fade * 2),
                blendAlphaB: fade <= 0 ? 26 : min(16, 14 + fade / 4))]
        case 8:
            guard let frame = HGSSMoveForesightTracks.frame(at: age), frame.spriteVisible else { return [] }
            return [Sample(position: CGPoint(x: target.x + frame.offset.x, y: target.y + frame.offset.y),
                opacity: frame.alphaA.map { Double($0) / 16 } ?? 1,
                blendAlphaA: frame.alphaA, blendAlphaB: frame.alphaB)]
        case 9:
            // Blink phase and the locked-on sequence start are measured on the reference capture.
            guard age < 83 else { return [] }
            if age >= 63, age < 83, ((age - 63) / 5) % 2 == 0 { return [] }
            let starts = [18,25,32,39]
            let deltas = [(80,80),(0,-80),(-80,80),(40,-40)]
            var x = -40, y = -40
            for index in 0..<4 {
                let step = min(4, max(0, age - starts[index] + 1))
                x += deltas[index].0 * step / 4; y += deltas[index].1 * step / 4
            }
            return [Sample(position: .init(x: target.x + Double(x) * 2, y: target.y + Double(y) * 2),
                sequence: age >= 43 ? 1 : 0, tick: max(0, age - 43) * 2, blendAlphaA: 31, blendAlphaB: 26)]
        case 11:
            let fadeOut = meanLookFadeOut(animationDuration: animationDuration)
            guard age < fadeOut + 10 else { return [] }
            let scale = age < 51 ? meanLookIntro[age].scale : 1
            let alpha: Double
            if age < 51 { alpha = meanLookIntro[age].alpha }
            else if age < 56 { alpha = Double(min(4, age - 50)) / 4 }
            else if age < fadeOut { alpha = 1 }
            // The fade-out register leads the cell by one callback (move 212 ticks 126–133).
            else { alpha = max(0, 1 - Double(age - fadeOut + 1) / 8) }
            return [Sample(position: target, tick: age < 51 ? 62 : (age - 51) * 2,
                scaleX: scale, scaleY: scale, opacity: alpha,
                blendAlphaA: Int(alpha * 16),
                blendAlphaB: age < 51 ? meanLookIntro[age].beta : 16 - Int(alpha * 16))]
        case 12:
            let starts = tormentStarts(animationDuration: animationDuration)
            let phase = max(9, max(0, (animationDuration - 55 + 1) / 2))
            let allStart = 6 * (phase + 1) + 22
            guard age < lifetime - 1 else { return [] }
            return (0..<6).compactMap { index in
                guard age >= starts[index] else { return nil }
                let angle = (index / 2) * 0x1555
                let dx = floor(HGSSParticleSimulation.cosine(angle) * 48 / 4096) * 2
                let dy = floor(HGSSParticleSimulation.sine(angle) * 48 / 4096) * 2
                let sequence: Int, tick: Int
                if age >= allStart { sequence = 0; tick = 55 + (age - allStart) * 2 }
                else if age >= starts[index] + phase { sequence = 1; tick = (age - starts[index] - phase) * 2 }
                else { sequence = 0; tick = 55 + (age - starts[index]) * 2 }
                return Sample(position: .init(x: actor.x + (index % 2 == 0 ? dx : -dx), y: actor.y - dy),
                    sequence: sequence, tick: tick, scaleX: index % 2 == 0 ? -1 : 1)
            }
        case 13:
            guard let sequenceDuration else { return [] }
            let first = batonOpeningTicks(sequenceDuration(0)), second = max(1, sequenceDuration(1))
            // The capture changes sequence, departs and disappears one tick before the callback count.
            guard age < first + second + 19 else { return [] }
            let change = first + 9, departure = change + second
            let sequence = age >= change ? 1 : 0
            let tick = sequence == 0 ? min(age * 2, max(0, sequenceDuration(0) - 1)) : min(age - change, second - 1)
            var y = actor.y
            if age > departure {
                let step = min(8, age - departure)
                let from = Int(actor.y / 2)
                y = Double((from * 4096 + HGSSMoveFixedMath.increment(delta:-from,count:8) * step) >> 12) * 2
            }
            return [Sample(position: .init(x: actor.x, y: y), sequence: sequence, tick: tick)]
        case 15:
            guard age < 52 else { return [] }
            let alpha: Double
            // The blend registers run one callback ahead of the orbit pose (move 288 capture).
            let fade = age + 1
            if fade <= 11 { alpha = Double(min(16, 1 + 15 * fade / 10)) / 16 }
            else if fade < 41 { alpha = 1 }
            else {
                let fixedAlpha = 16 * 4096 - (15 * 4096 / 10) * (fade - 40)
                alpha = Double(max(1, fixedAlpha >> 12)) / 16
            }
            // ov07_0222FBEC/0222FC44: the side sign scales the angular speed and the y amplitude,
            // so the opponent's flames keep the index*0x2AAA phases and orbit backwards.
            let speed = (0x7fff / 48) * Int(side)
            return (0..<6).map { index in
                let angle = (index * 0x2aaa + speed * min(48, age + 1)) & 65535
                let x = floor(HGSSParticleSimulation.sine(angle) * 50 / 4096) * 2
                let y = floor(HGSSParticleSimulation.sine(angle * 5) * 10 * side / 4096) * 2
                return Sample(position: .init(x: actor.x + x, y: actor.y + y), tick: age * 2, opacity: alpha, behindActor: !(0x3fff...0xbf49).contains(angle),
                    blendAlphaA: Int(alpha * 16),
                    blendAlphaB: fade <= 11 ? max(0,(15 * 4096 - 6144 * min(10,fade)) >> 12)
                        : fade < 41 ? 0 : min(15,(6144 * (fade - 40)) >> 12))
            }
        case 10:
            // Angry mark: two pop cycles around the defender, 4-frame expansion + 2-frame settling.
            let second = age >= 13
            let local = second ? age - 13 : age
            guard local >= 0, local < 8 else { return [] }
            // 8.8 interpolation in ov07_02222508.
            // The second pop moves the OBJ before its affine is rewritten, so its first frame still
            // carries the first pop's last scale (moves 207, 259 and 269 captures).
            let scale = Double(second && local == 0 ? 307 : [256, 281, 307, 332, 358, 358, 332, 307][local]) / 256
            return [Sample(position: .init(x: target.x + (second ? -48 : 48) * side,
                                          y: target.y - (second ? 48 : 32)),
                           tick: 0, scaleX: scale, scaleY: scale)]
        case 17:
            // The OBJ shows each callback's pose one display frame ahead of the callback count.
            let args = task.arguments, count = max(1, args[2])
            func pose(_ callbackAge: Int) -> Sample {
                let age = callbackAge + 1
                let step = min(count, age + 1)
                func linear(_ a: Double, _ b: Double) -> Double {
                    let from = Int(a / 2), to = Int(b / 2)
                    let delta = HGSSMoveFixedMath.increment(delta:to - from,count:count)
                    return floor(Double(from * 4096 + delta * step) / 4096) * 2
                }
                let angle = (0x3fff + ((0xbfff - 0x3fff) / count) * step) & 65535
                let radians = Double(angle >> 4) * 2 * .pi / 4096
                let arc = floor(cos(radians) * Double(args[3])) * 2
                let rotationStart = attackerIsPlayer ? 0x0e38 : -0x3fff
                let rotationEnd = attackerIsPlayer ? 0x5c71 : -0x5c71
                let rotationIndex = rotationStart + (HGSSMoveFixedMath.increment(delta:rotationEnd - rotationStart,count:10) >> 12) * min(10, age)
                return Sample(position: .init(x: linear(actor.x, target.x + Double(args[0]) * 2 * side),
                                              y: linear(actor.y, target.y + Double(args[1]) * 2 * side) + arc),
                              tick: age + 1, rotation: Double(rotationIndex) * 360 / 65536)
            }
            var result: [Sample] = []
            // The final callback removes the actor without drawing it.
            if age >= 0, age < count - 1 { result.append(pose(age)) }
            if olderIcicleDraws { result.append(pose(max(-1, age - 1))) }
            return result
        case 18:
            let outStart = fakeOutFadeOut(animationDuration: animationDuration)
            let alpha: Double
            // Measured on the reference capture: both ramps lead the callback count by two frames.
            if age < 8 { alpha = min(1, Double(age + 1) / 8) }
            else if age < outStart - 2 { alpha = 1 }
            else { alpha = max(0, 1 - Double(age + 2 - outStart) / 8) }
            return [Sample(position: target, tick: age * 2, opacity: alpha)]
        case 19:
            // The fade-out's first step lands one callback before the peak hold ends (move 269, tick 49).
            let alpha = age <= 43 ? Double(min(15, age + 2)) / 16 : max(0, Double(58 - age) / 16)
            return [Sample(position: .init(x: 256, y: 160), sequence: attackerIsPlayer ? 0 : 1,
                           tick: age + 1, opacity: alpha, blendAlphaA: Int(alpha * 16), blendAlphaB: 15 - Int(alpha * 16))]
        case 20:
            guard age < 56, ![21,28,35].contains(age) else { return [] }
            let originals = [CGPoint(x:80,y:50),CGPoint(x:180,y:50),CGPoint(x:80,y:100),
                CGPoint(x:180,y:100),CGPoint(x:80,y:75),CGPoint(x:180,y:75)]
            let phase = age < 22 ? 0 : age < 29 ? 1 : age < 36 ? 2 : 3
            let starts = [15,22,29,36], counts = [5,5,5,3]
            let indices = [[0,3],[1,2],[4,5],[4,5]][phase]
            let destinations = phase == 3 ? [CGPoint(x:88,y:80),CGPoint(x:168,y:80)]
                : [CGPoint(x:120,y:80),CGPoint(x:136,y:80)]
            let step = min(counts[phase], max(0, age - starts[phase]))
            let alpha = age < 15 ? Double(min(15, age + 2)) / 16 : Double(max(0, 15 - max(0, age - 39))) / 16
            let tick = age < 40 ? 2 * age + 1 : age + 40
            return indices.enumerated().map { hand, index in
                let to = destinations[hand], count = counts[phase]
                // The last pair keeps the fixed-point position the third pair ended on: 180 -> 120 in
                // five steps lands on 135.999, so the right hand starts one pixel left (move 270, tick 37).
                let from = phase == 3 ? CGPoint(x: hand == 0 ? 120 : 136, y:80) : originals[index]
                func coordinate(_ a: Double, _ b: Double, _ source: Double) -> Double {
                    let origin = phase == 3
                        ? Int(source) * 4096 + HGSSMoveFixedMath.increment(delta: Int(a - source), count: 5) * 5
                        : Int(a) * 4096
                    let value = origin + HGSSMoveFixedMath.increment(delta:Int(b - a),count:count) * step
                    return Double(value >> 12) * 2
                }
                let source = originals[phase == 3 ? 4 + hand : index]
                return Sample(position: .init(x: coordinate(from.x,to.x,source.x), y: coordinate(from.y,to.y,source.y)),
                    sequence: [0,0,1,1,2,3][index], tick: tick + (age < 40 ? 8 : 0),
                    scaleX: index == 0 || index == 3 ? -1 : 1, opacity: alpha,
                    blendAlphaA: Int(alpha * 16), blendAlphaB: 15 - Int(alpha * 16))
            }
        case 21:
            return assistFrames(seed: seed)[age]
        case 22:
            let offsets = [CGPoint(x: -64, y: 0), CGPoint(x: -64, y: 64), CGPoint(x: 64, y: 0), CGPoint(x: 64, y: 64)]
            return offsets.enumerated().map { index, offset in
                Sample(position: .init(x: target.x + offset.x, y: target.y + offset.y),
                       tick: index < 2 ? age + 1 : max(0, age - 9), scaleX: index < 2 ? -1 : 1)
            }
        case 23:
            guard age < 123 else { return [] }
            var random = seed
            var counters = [0]
            for index in 1..<4 {
                random = random &* 1_103_515_245 &+ 24_691
                counters.append(index * 5 + Int((random >> 16) & 3))
            }
            let tint: Double
            if (50..<108).contains(age) {
                let phase = min(5, (age - 50) / 10), step = min(7, (age - 50) % 10)
                tint = Double(phase % 2 == 0 ? step * 2 : 14 - step * 2) / 16
            } else { tint = 0 }
            let offsets = [CGPoint(x:-32,y:0),CGPoint(x:40,y:4),CGPoint(x:32,y:0),CGPoint(x:-40,y:4)]
            let baseY = attackerIsPlayer ? 140.0 : 84.0
            // The first fade step is already EVA 13 and the last drawn frame (age 122) uses
            // EVA 0 / EVB 15 (move 275 capture, ticks 114–127).
            let fade = max(0, 122 - age)
            let alpha = age < 109 ? 1 : Double(fade) / 16
            return (0..<4).map { index in
                Sample(position: .init(x: actor.x + offsets[index].x * 2, y: (baseY + offsets[index].y) * 2),
                    tick: max(0, counters[index] + age - 18), scaleX: index == 1 || index == 2 ? -1 : 1,
                    opacity: alpha, tintRGB555: 32767, tintAmount: tint,
                    blendAlphaA: age >= 109 ? fade : nil,
                    blendAlphaB: age >= 109 ? 15 - fade : nil)
            }
        case 24:
            // Frenzy Plant: constructor samples the actor→defender line every second
            // fixed-point step (20 total); the callback advances cells in a stagger.
            func coordinate(_ from: Double, _ to: Double, step: Int) -> Double {
                let start = Int(from / 2), end = Int(to / 2)
                let increment = HGSSMoveFixedMath.increment(delta:end - start,count:20)
                return Double((start * 4096 + increment * step) >> 12) * 2
            }
            return (0..<8).compactMap { index in
                let initialCounter = (8 - index) * 4
                let counter = initialCounter + age + 1
                guard counter < 160 else { return nil }
                let step = (index + (attackerIsPlayer ? 1 : 2)) * 2
                let x = coordinate(actor.x, target.x, step: step), y = coordinate(actor.y, target.y, step: step)
                // The reference capture draws the roots on the player's half behind the back picture.
                return Sample(position: .init(x: x, y: y),
                    tick: max(0, min(counter - 31, age + 1)), scaleX: index % 2 == 1 ? -1 : 1, behindActor: y >= 160 && x < 256)
            }
        case 26:
            let pose = swallowFrames[age]
            // The capture draws the leftward pass behind the picture.
            return [Sample(position: .init(x: target.x + pose.x * 2, y: target.y + 24),
                sequence: attackerIsPlayer ? 0 : 1, tick: age + 1,
                rotation: pose.angle * 360 / 65536, pivot: .init(x: -16, y: 32), behindActor: (10...30).contains(age))]
        case 25:
            guard task.arguments.count >= 2 else { return [] }
            return [Sample(position: .init(x: target.x + Double(task.arguments[0]) * 2,
                                          y: target.y + Double(task.arguments[1]) * 2), tick: age + 1)]
        default: return []
        }
    }
    private static func kinesisFrames(actor: CGPoint, attackerIsPlayer: Bool, animationDuration: Int) -> [[Sample]] {
        struct Orbit {
            var status = 0, active = false, visible = false
            var xAngle = 0x3fff, yAngle = 0x3fff
            var speed = 1820, yIncrement = 1724, remaining = 19
            var driftAngle = 0, driftIncrement = 65535 / 19, driftRemaining = 19
            var position: CGPoint
            mutating func step(actor: CGPoint, side: Int) -> Bool {
                guard active else { return true }
                guard status < 2 else { return false }
                if remaining > 0 {
                    xAngle = (xAngle + speed) & 65535; yAngle = (yAngle + yIncrement) & 65535
                    remaining -= 1
                    let x = floor(HGSSParticleSimulation.sine(xAngle) * Double(-32 * side) / 4096)
                    let y = floor(HGSSParticleSimulation.cosine(yAngle) * -8 / 4096)
                    if driftRemaining > 0 {
                        driftAngle = (driftAngle + driftIncrement) & 65535; driftRemaining -= 1
                    }
                    // C214 intentionally rewrites the angular speed from the stored1820
                    // baseline, including during the second, initially reversed ellipse.
                    speed = 1820 + Int(floor(-HGSSParticleSimulation.cosine(driftAngle) / 4096))
                    position = CGPoint(x:actor.x + x * 2,y:actor.y + y * 2)
                } else {
                    if status == 0 {
                        let difference = 0x7fff - xAngle
                        speed = difference < 0 ? -1820 : 1820
                        remaining = max(1, (abs(difference) + 1819) / 1820)
                        yAngle = xAngle; yIncrement = difference / remaining
                        driftAngle = 0; driftIncrement = 65535 / remaining; driftRemaining = remaining
                    }
                    status += 1
                }
                return true
            }
        }
        var orbits = [Orbit(active:true,visible:true,position:actor),Orbit(position:actor),Orbit(position:actor)]
        var stage = 0, alpha = 0, spawnWait = 8, spawned = 0, tick = 0
        var rootBlend = true, registerA = 0, registerB = 31
        var frames: [(orbits: [Orbit], tick: Int, rootBlend: Bool, a: Int, b: Int)] = []
        // The blend registers show one callback ahead of the OBJ positions (move 134 fades).
        func samples() -> [[Sample]] {
            frames.indices.map { index in
                let frame = frames[index], blend = frames[min(index + 1, frames.count - 1)]
                return frame.orbits.enumerated().compactMap { orbitIndex, orbit in
                    guard orbit.visible else { return nil }
                    let blended = orbitIndex != 0 || frame.rootBlend
                    return Sample(position:orbit.position,tick:orbitIndex == 0 ? frame.tick : 0,
                        opacity:blended ? Double(min(16,blend.a)) / 16 : 1,
                        blendAlphaA:blended ? blend.a : nil,blendAlphaB:blended ? blend.b : nil)
                }
            }
        }
        for _ in 0..<512 {
            switch stage {
            case 0:
                _ = orbits[0].step(actor:actor,side:attackerIsPlayer ? 1 : -1); stage = 1
            case 1:
                alpha += 1; registerA = alpha; registerB = 31 - alpha
                if alpha >= 31 { rootBlend = false; stage = 2 }
            case 2: registerA = 31; registerB = 31; stage = 3
            case 3:
                if spawnWait <= 0 {
                    orbits[spawned + 1].active = true; orbits[spawned + 1].visible = true
                    spawned += 1; spawnWait = 8
                }
                if spawned < 2 { spawnWait -= 1 }
                var active = orbits[0].step(actor:actor,side:attackerIsPlayer ? 1 : -1)
                for index in 1...2 {
                    let running = orbits[index].step(actor:actor,side:attackerIsPlayer ? 1 : -1)
                    if !running { orbits[index].visible = false }
                    active = active || running
                }
                if !active { stage = 4 }
            case 4:
                tick += 1
                if tick >= max(1,animationDuration) { rootBlend = true; stage = 5 }
            case 5:
                alpha -= 1; registerA = alpha; registerB = 31 - alpha
                if alpha <= 0 { stage = 6 }
            default:
                return samples() + [[]]
            }
            frames.append((orbits, tick, rootBlend, registerA, registerB))
        }
        return samples()
    }

    private static let trickFrames = makeTrickFrames(reversed: false)
    private static let reversedTrickFrames = makeTrickFrames(reversed: true)
    private static func makeTrickFrames(reversed: Bool) -> [[Sample]] {
        var positions = [CGPoint(x:reversed ? 160 : 100,y:54),CGPoint(x:reversed ? 80 : 180,y:39)]
        var starts = positions, result: [[Sample]] = []
        let signs = [(1,-1),(-1,1),(1,-1),(1,-1),(1,-1)]
        for age in 0..<120 {
            if (21...46).contains(age) {
                positions[0].y += 2; positions[1].y += 2
            }
            if (50..<110).contains(age) {
                let cycle = (age - 50) / 12, local = (age - 50) % 12
                if local == 0 { starts = positions }
                else if local <= 10 {
                    let angle = (0x3fff + (0x8000 / 10) * local) & 65535
                    for index in 0..<2 {
                        let from = starts[index], to = starts[1 - index]
                        func linear(_ a: Double, _ b: Double) -> Double {
                            Double((Int(a) * 4096 + HGSSMoveFixedMath.increment(delta:Int(b - a),count:10) * local) >> 12)
                        }
                        let sign = index == 0 ? signs[cycle].0 : signs[cycle].1
                        let arc = floor(HGSSParticleSimulation.cosine(angle) * Double(sign * 40) / 4096)
                        positions[index] = .init(x: linear(from.x,to.x), y: linear(from.y,to.y) + arc)
                    }
                }
            }
            guard age < 117 else { result.append([]); continue }
            // The capture shows the items one tick before the first exchange wait ends and starts the
            // fade on the tick after the last arc; the task itself retires one tick later (moves 271, 415).
            let alpha = age < 47 ? 0 : age < 109 ? 1 : max(0, Double(116 - age) / 8)
            result.append(positions.map {
                Sample(position: .init(x:$0.x * 2,y:$0.y * 2), tick: max(0,age - 46), opacity: alpha,
                    behindActor: $0.y >= 80 && $0.x <= 128)
            })
        }
        return result
    }

    static func batonOpeningTicks(_ duration: Int) -> Int {
        max(1, (duration + 1) / 2)
    }

    static func tormentStarts(animationDuration: Int) -> [Int] {
        let phase = max(9, max(0, (animationDuration - 55 + 1) / 2))
        var starts = [0]
        for index in 0..<5 { starts.append(starts[index] + phase + (index < 2 ? 10 : 2)) }
        return starts
    }

    private static func meanLookFadeOut(animationDuration: Int) -> Int {
        // The native managed sprite advances the NANR by two ticks per callback.
        max(52 + max(1, (animationDuration + 1) / 2), 98)
    }

    private static func fakeOutFadeOut(animationDuration: Int) -> Int {
        max((animationDuration + 1) / 2 + 1, 11)
    }

    private static let meanLookIntro: [(scale: Double, alpha: Double, beta: Int)] = {
        var time = 400, upper = 1500, lower = 1000
        var result: [(scale: Double, alpha: Double, beta: Int)] = []
        for _ in 0..<4 {
            let count = time / 100, a = ((upper / 100) * 256) / 10, b = ((lower / 100) * 256) / 10
            let start = result.count
            var last = Double(a) / 256
            func append(_ scale: Double, restart: Bool = false) {
                // The alpha subtask runs one callback ahead of the scale pulse and restarts on the pulse's last callback.
                let tick = restart ? 0 : min(count * 2, result.count - start + 1)
                let fixed = 16 * 4096 - (6 * 4096 / (count * 2)) * tick
                let beta = ((6 * 4096 / (count * 2)) * tick) >> 12
                result.append((scale, Double(fixed >> 12) / 16, beta))
            }
            for phase in 0..<4 {
                let from = phase % 2 == 0 ? a : b, to = phase % 2 == 0 ? b : a
                for step in 1...count {
                    last = Double((from * 4096 + HGSSMoveFixedMath.increment(delta:to - from,count:count) * step) >> 12) / 256
                    append(last)
                }
                append(last) // Scale interpolator's separate completion callback.
            }
            append(last, restart: true) // Subtask alpha completion observed by the outer pulse callback.
            time -= time / 3; upper -= upper / 3; lower -= lower / 3
        }
        return result
    }()

    /// The original Assist task has12 independent1099-priority callbacks and a1101-priority
    /// barrier controller. Its random delays and flight durations affect the script wait.
    private static func assistFrames(seed: UInt32) -> [[Sample]] {
        struct Paw {
            var state = 0, counter = 0, delay: Int, goal: Int
            var x: Int, y: Int
            var scale: Float = 1
            var visible = false, flag = 0, remaining = 0
            var fixedX = 0, fixedY = 0, dx = 0, dy = 0
        }
        var random = seed
        func next() -> Int {
            random = random &* 1_103_515_245 &+ 24_691
            return Int(random >> 16)
        }
        let regions = [(30,40),(30,93),(30,146),(80,40),(80,93),(80,146)]
        let goals = [(0,0),(128,0),(256,0),(0,170),(128,170),(256,170)]
        var paws: [Paw] = []
        for index in 0..<12 {
            let delay = next() % 10 + 10 + index, goal = next() % 6
            let region = regions[index % 6]
            let x = region.1 + next() % 53, y = region.0 + next() % 50
            paws.append(Paw(delay: delay, goal: goal, x: x, y: y))
        }
        var controller = 0, result: [[Sample]] = []
        for frame in 0..<256 {
            for index in paws.indices where paws[index].state < 8 {
                var paw = paws[index]
                switch paw.state {
                case 0:
                    paw.delay = (paw.delay - 1) & 255
                    if paw.delay <= 10 { paw.state = 1 }
                case 1:
                    paw.counter += 1
                    if paw.counter >= 3 { paw.visible = true; paw.counter = 0; paw.state = 2 }
                case 2:
                    paw.counter += 1
                    if paw.counter <= 3 { paw.scale += 0.1 }
                    else { paw.counter = 0; paw.state = 3 }
                case 3:
                    paw.counter += 1
                    if paw.counter <= 3 { paw.scale -= 0.1 }
                    else { paw.counter = 0; paw.state = 4 }
                case 4:
                    paw.delay = (paw.delay - 1) & 255
                    if paw.delay <= 10 { paw.flag = 1; paw.counter = 0; paw.state = 5 }
                case 5:
                    paw.counter += 1
                    if paw.counter > 30 { paw.counter = 0; paw.state = 6 }
                    else if paw.flag == 2 { paw.state = 6 }
                case 6:
                    let count = next() % 10 + 10, goal = goals[paw.goal]
                    paw.fixedX = paw.x * 4096; paw.fixedY = paw.y * 4096
                    paw.dx = HGSSMoveFixedMath.increment(delta:goal.0 - paw.x,count:count)
                    paw.dy = HGSSMoveFixedMath.increment(delta:goal.1 - paw.y,count:count)
                    paw.remaining = count; paw.state = 7
                case 7:
                    if paw.remaining > 0 {
                        paw.fixedX += paw.dx; paw.fixedY += paw.dy; paw.remaining -= 1
                        paw.x = paw.fixedX >> 12; paw.y = paw.fixedY >> 12
                    } else { paw.visible = false; paw.flag = 3; paw.state = 8 }
                default: break
                }
                paws[index] = paw
            }
            switch controller {
            case 0:
                if paws.allSatisfy({ $0.flag == 1 }) { controller = 1 }
            case 1:
                for index in paws.indices { paws[index].flag = 2 }
                controller = 2
            case 2:
                if paws.allSatisfy({ $0.flag == 3 }) { controller = 3 }
            case 3:
                result.append([]); controller = 4; continue
            default:
                // The move VM checks the task count before this controller releases it.
                result.append(contentsOf: [[], []]); return result
            }
            result.append(paws.filter(\.visible).map {
                Sample(position: .init(x: Double($0.x) * 2, y: Double($0.y) * 2),
                    tick: frame + 1, scaleX: Double($0.scale), scaleY: Double($0.scale))
            })
        }
        return result
    }

    // Swallow task26880 uses a literal horizontal displacement table followed by
    // six fixed-point rotational legs. No invented projectile path or fade.
    private static let swallowFrames: [(x: Double, angle: Double)] = {
        let deltas = [5,5,5,5,4,4,4,3,3,3,0,-3,-3,-3,-4,-4,-4,-5,-5,-5,-5,
            -5,-5,-5,-5,-4,-4,-4,-3,-3,-3,0,3,3,3,4,4,4,5,5,5,5]
        var x = 0, result: [(x: Double, angle: Double)] = []
        for delta in deltas { x += delta; result.append((Double(x), 0)) }
        result.append((Double(x), 0)) // Sentinel initializes affine interpolation.
        let legs = [(0,3640,4),(3640,-3640,4),(-3640,3640,4),
            (3640,-3640,4),(-3640,3640,4),(3640,0,2)]
        for (from, to, count) in legs {
            let increment = HGSSMoveFixedMath.increment(delta:to - from,count:count)
            for step in 1...count {
                result.append((Double(x), Double((from * 4096 + increment * step) >> 12)))
            }
            result.append((Double(x), Double(to))) // Interpolator completion callback.
        }
        result.append((Double(x), 0)) // Source rotation counter6, then cleanup state.
        return result
    }()

}
