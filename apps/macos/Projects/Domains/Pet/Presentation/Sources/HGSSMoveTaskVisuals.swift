import Foundation

/// Presentation-only transforms from original battle animation task arguments.
/// Coordinate deltas are DS pixels; the app displays the DS canvas at 2×.
struct HGSSMoveTaskVisuals {
    struct Tint: Equatable {
        let rgb555: Int
        let amount: Double
    }
    struct Frame: Equatable {
        var diagnostics: [String] = []
        var actorOffset = CGPoint.zero
        var targetOffset = CGPoint.zero
        var backgroundOffset = CGPoint.zero // Native BG3 scroll registers, 2×DS units.
        var bg2Offset = CGPoint.zero // Native BG2 scroll registers, 2×DS units.
        var actorTint: Tint?
        var targetTint: Tint?
        var backgroundTint: Tint?
        var backgroundPaletteFades: [HGSSMovePaletteTracks.Sample] = []
        var backgroundPaletteGrayscale = false
        var actorZ: Int?
        var targetZ: Int?
        var actorCrop: CGRect?
        var targetCrop: CGRect?
        var actorScale = CGSize(width: 1, height: 1)
        var targetScale = CGSize(width: 1, height: 1)
        var ghosts: [HGSSMoveGhostTracks.Ghost] = []
        var screenBrightness = 0.0 // Original hardware coefficient, -16...16.
        var screenBrightnessPlanes = 0
        var actorRotation = 0.0
        var targetRotation = 0.0
        var actorPivot = CGPoint.zero
        var targetPivot = CGPoint.zero
        var actorOpacity = 1.0
        var targetOpacity = 1.0
        var actorAnchorsFeet = true
        var targetAnchorsFeet = true
    }

    static func duration(taskID: Int, args: [Int]) -> Int? {
        if let duration = HGSSMoveLungeTracks.duration(taskID:taskID) { return duration }
        switch taskID {
        case 8: return 16
        case 71: return args.first == 2 ? HGSSMoveSnatchTracks.duration : nil
        case 79: return HGSSMoveNightmareTracks.duration(taskID:79)
        case 9: return 58
        case 4:
            guard args.count >= 3, args[2] > 0 else { return nil }
            return args[2] * 2 + 3
        case 10:
            guard args.count >= 3, args[0] > 0, args[1] > 0 else { return nil }
            return args[0] * args[1] + 1
        case 11: return 14
        case 12: return HGSSMoveAcidArmorTracks.duration
        case 43: return 10
        case 55: return HGSSMoveHyperVoiceTracks.duration(taskID:55)
        case 56: return HGSSMoveSuperpowerTracks.duration
        case 59: return HGSSMoveTailGlowTracks.duration
        case 70: return HGSSMoveRolePlayTracks.duration
        case 77: return HGSSMoveBatonPassTracks.duration(args:args)
        case 15: return 27
        case 18: return 36
        case 23: return 85
        case 26: return args.isEmpty ? nil : 22
        case 24: return 180
        case 28: return 44
        case 29: return 33
        case 30: return 90
        case 25: return 34
        case 27:
            if (args.first ?? 0) == 0 { return flailAngles.count }
            guard args.count >= 5 else { return nil }
            let actions = max(0,args[4]) * 4
            return actions == 0 ? 3 : (actions - 1) * max(1,args[3]) + 4
        case 36:
            guard args.count >= 5 else { return nil }
            let actions = max(0,args[3]) * 4
            return actions == 0 ? 3 : (actions - 1) * max(1,args[2]) + 4
        case 52,57:
            guard args.count >= (taskID == 52 ? 3 : 4) else { return nil }
            return max(1,args[0] & 65535) + 2
        case 50:
            guard args.count >= 2 else { return nil }
            return (max(0,args[0]) * 2 + 1) * (max(0,args[1]) + 1)
        case 51:
            guard args.count >= 3 else { return nil }
            return max(1,args[0] & 65535) + 3
        case 61:
            guard args.count >= 2 else { return nil }
            return max(1,args[1] & 65535) + 2
        case 62: return args.isEmpty ? nil : 0
        default: return nil
        }
    }

    static func frame(tasks: [HGSSMoveScript.TaskEvent], at frame: Int, reducedMotion: Bool = false, attackerIsPlayer: Bool = true, targetIsActor: Bool = false, spriteSequenceDuration: ((HGSSMoveScript.TaskEvent, Int) -> Int?)? = nil, actorPoint: CGPoint? = nil, targetPoint: CGPoint? = nil, actorFootDistanceDS: Double? = nil, targetFootDistanceDS: Double? = nil, movePower: Int? = nil, actorShadowHeightDS: Int? = nil, targetShadowHeightDS: Int? = nil, actorStartsHidden: Bool = false) -> Frame {
        guard !reducedMotion else { return Frame() }
        var result = Frame()
        result.actorOpacity = actorStartsHidden ? 0 : 1
        var nonTargetTint: Tint?
        for (taskIndex, task) in tasks.enumerated() where task.frame <= frame {
            let age = frame - task.frame
            let args = task.arguments
            if task.sprite {
                if task.id == 3 {
                    let phases = [(0,8,100,70),(10,3,70,120),(15,3,120,100)]
                    // The reference capture shows each step one frame after its
                    // callback and holds a finished phase until the next one starts.
                    let poseAge = age - 1
                    if let phase = phases.last(where: { $0.0 < poseAge }) {
                        let step = min(phase.1, poseAge - phase.0)
                        let from = phase.2 * 256 / 100, to = phase.3 * 256 / 100
                        let fixed = from * 4096 + HGSSMoveFixedMath.increment(delta:to - from,count:phase.1) * step
                        result.actorScale.height = Double(fixed >> 12) / 256
                    }
                }
                if task.id == 5, (18..<22).contains(age) {
                    result.targetOffset.x += [8.0, 0, -8, 0][age - 18]
                }
                if task.id == 6 {
                    let side = attackerIsPlayer ? 1.0 : -1.0
                    let displacement: Double
                    let poseAge = age - 1
                    switch poseAge {
                    case 0..<4: displacement = -16 * Double(poseAge + 1) / 4
                    case 4: displacement = -16
                    case 5..<7: displacement = -16 + 16 * Double(poseAge - 4) / 2
                    case 30..<34: displacement = -32 * Double(poseAge - 29) / 4
                    case 34: displacement = -32
                    case 35..<39: displacement = -32 + 32 * Double(poseAge - 34) / 4
                    default: displacement = 0
                    }
                    result.actorOffset.x += displacement * side * 2
                }
                if task.id == 9, (52..<58).contains(age) {
                    // Source BeginPaletteFade(-8) steps by10 and applies its start immediately.
                    let background = [0,0,10,16,16,6][age - 52]
                    result.backgroundTint = Tint(rgb555: 32767, amount: Double(background) / 16)
                    let battler = [0,14,15,16,2,1][age - 52]
                    let tint = Tint(rgb555: 32767, amount: Double(battler) / 16)
                    result.actorTint = tint; result.targetTint = tint
                }
                if task.id == 11, (83..<99).contains(age) {
                    result.screenBrightness = Double(age < 91 ? (age - 82) * 2 : max(0, 14 - (age - 91) * 2))
                    result.screenBrightnessPlanes = 0xD
                }
                if task.id == 12, let duration = spriteSequenceDuration?(task, 0) {
                    let starts = HGSSMoveSpriteTracks.tormentStarts(animationDuration: duration)
                    let poseAge = age - 1
                    if let start = starts.last(where: { $0 <= poseAge }), (1...8).contains(poseAge - start) {
                        let local = poseAge - start
                        let phase = min(2, (local - 1) / 3), step = min(2, (local - 1) % 3 + 1)
                        let values = [[10,9,10,8],[9,11,8,15],[11,10,15,10]][phase]
                        func scale(_ a: Int, _ b: Int) -> Double {
                            let from = a * 256 / 10, to = b * 256 / 10
                            return Double((from * 4096 + HGSSMoveFixedMath.increment(delta:to - from,count:2) * step) >> 12) / 256
                        }
                        result.actorScale = CGSize(width: scale(values[0],values[1]), height: scale(values[2],values[3]))
                    }
                }
                if task.id == 13, let first = spriteSequenceDuration?(task, 0), first > 0 {
                    let shrink = age - HGSSMoveSpriteTracks.batonOpeningTicks(first) - 1
                    if shrink > 0, shrink < 9 {
                        let value = (256 * 4096 - (256 * 4096 / 8) * shrink) >> 12
                        result.actorScale = CGSize(width: Double(value) / 256, height: Double(value) / 256)
                        result.actorAnchorsFeet = false
                        if let actorPoint {
                            let ball = attackerIsPlayer ? CGPoint(x: 128, y: 224) : CGPoint(x: 384, y: 96)
                            func movement(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
                                let delta = Int((to - from) / 2)
                                return CGFloat((HGSSMoveFixedMath.increment(delta: delta, count: 8) * shrink) >> 12) * 2
                            }
                            result.actorOffset.x += movement(actorPoint.x, ball.x)
                            result.actorOffset.y += movement(actorPoint.y, ball.y)
                        }
                    } else if shrink >= 9 {
                        result.actorOpacity = 0
                    }
                }
                if task.id == 8, let foresight = HGSSMoveForesightTracks.frame(at: age), foresight.targetWhite > 0 {
                    let tint = Tint(rgb555: 32767, amount: Double(foresight.targetWhite) / 16)
                    if targetIsActor { result.actorTint = tint } else { result.targetTint = tint }
                }
                if task.id == 7, (1...25).contains(age) {
                    // Sprite task2DBD8 stretches only the actor's affine-height attribute.
                    let tick = age <= 13 ? age : age - 13
                    let start = age <= 13 ? 256 : 384, end = age <= 13 ? 384 : 256
                    let value = (start * 4096 + HGSSMoveFixedMath.increment(delta:end - start,count:12) * min(12, tick)) >> 12
                    result.actorScale.height = Double(value) / 256
                    result.actorAnchorsFeet = false
                }
                continue
            }
            if let ghosts = HGSSMoveGhostTracks.frame(taskID: task.id, at: age, actorIsPlayer: attackerIsPlayer) {
                result.ghosts += ghosts.ghosts
                if ghosts.actorHidden { result.actorOpacity = 0 }
                continue
            }
            if let lunge = HGSSMoveLungeTracks.frame(taskID:task.id,at:age,attackerIsPlayer:attackerIsPlayer) {
                if lunge.actor {
                    result.actorOffset.x += lunge.offset.x; result.actorOffset.y += lunge.offset.y
                } else {
                    result.targetOffset.x += lunge.offset.x; result.targetOffset.y += lunge.offset.y
                }
                continue
            }
            if task.id == 67 {
                let distance = (args.first ?? 0) == 2 ? actorFootDistanceDS : targetFootDistanceDS
                if let crop = HGSSMoveCropTracks.sample(taskID:67,args:args,at:age,sourceFootDistanceDS:distance) {
                    if crop.selector == 2 {
                        result.actorCrop = crop.sourceRectDS; result.actorOffset.y += Double(crop.bodyYOffsetDS) * 2
                        result.actorScale = CGSize(width:1,height:1); result.actorAnchorsFeet = false
                    } else {
                        result.targetCrop = crop.sourceRectDS; result.targetOffset.y += Double(crop.bodyYOffsetDS) * 2
                        result.targetScale = CGSize(width:1,height:1); result.targetAnchorsFeet = false
                    }
                } else { result.diagnostics.append("Dig crop requires source FAA0 metadata") }
                continue
            }
            if task.id == 37 {
                let point = targetIsActor ? actorPoint : targetPoint
                let shadow = targetIsActor ? actorShadowHeightDS : targetShadowHeightDS
                guard let point, let shadow else {
                    result.diagnostics.append("Extrasensory requires raw Pokepic centre and source shadow-height metadata")
                    continue
                }
                if let sample = HGSSMoveExtrasensoryTracks.sample(taskID:37,at:age,
                    targetCenterDS:CGPoint(x:point.x / 2,y:point.y / 2 - Double(shadow))) {
                    if targetIsActor { result.actorOpacity = sample.targetHidden ? 0 : 1 }
                    else { result.targetOpacity = sample.targetHidden ? 0 : 1 }
                }
                continue
            }
            if task.id == 12 {
                guard let actorPoint, let actorShadowHeightDS else {
                    result.diagnostics.append("Acid Armor requires raw Pokepic centre and source shadow-height metadata")
                    continue
                }
                if let sample = HGSSMoveAcidArmorTracks.frame(at:age,actorPicturePoint:actorPoint,
                    shadowHeightDS:actorShadowHeightDS,attackerIsPlayer:attackerIsPlayer) {
                    result.actorOpacity = sample.hidesActor ? 0 : 1
                }
                continue
            }
            if task.id == 79 {
                let point = targetIsActor ? actorPoint : targetPoint
                let shadow = targetIsActor ? actorShadowHeightDS : targetShadowHeightDS
                guard let point, let shadow else {
                    result.diagnostics.append("Nightmare requires raw Pokepic centre and source shadow-height metadata")
                    continue
                }
                let centre = CGPoint(x:point.x / 2,y:point.y / 2 - Double(shadow))
                if let sample = HGSSMoveNightmareTracks.sample(taskID:79,at:age,targetCenterDS:centre) {
                    if targetIsActor {
                        result.actorCrop = sample.sourceRectDS
                        result.actorOpacity = Double(sample.targetAlpha ?? 31) / 31
                        result.actorScale = CGSize(width:1,height:1); result.actorAnchorsFeet = false
                    } else {
                        result.targetCrop = sample.sourceRectDS
                        result.targetOpacity = Double(sample.targetAlpha ?? 31) / 31
                        result.targetScale = CGSize(width:1,height:1); result.targetAnchorsFeet = false
                    }
                }
                continue
            }
            if task.id == 71, let snatch = HGSSMoveSnatchTracks.frame(args:args,at:min(age,HGSSMoveSnatchTracks.duration - 1),
                actorIsPlayer:attackerIsPlayer,targetIsActor:targetIsActor,actorPoint:actorPoint,originalZ:result.actorZ) {
                result.actorOffset.x += snatch.actorOffset.x; result.actorOffset.y += snatch.actorOffset.y
                result.actorZ = snatch.actorZ
                continue
            }
            // A task-42 cleanup callback that runs on the frame a newer task 42 is created writes the
            // rest pose after the constructor's first step (move 379 capture).
            if task.id == 42, age == 0, tasks.prefix(taskIndex).contains(where: { other in
                !other.sprite && other.id == 42 && other.arguments.first == args.first
                    && HGSSMoveAffineTasks.duration(id: 42, args: other.arguments).map { other.frame + $0 - 1 == frame } == true
            }) { continue }
            if let affine = HGSSMoveAffineTasks.sample(id: task.id, args: args, at: age) {
                if affine.selector & 2 != 0 {
                    result.actorScale = affine.scale; result.actorOffset.x += affine.xOffset * 2; result.actorOffset.y += affine.yOffset * 2
                    result.actorAnchorsFeet = affine.anchorsFeet
                    if let scale = affine.footAnchorScale {
                        // Task 42 anchors to the native shadow height plus 16.
                        result.actorOffset.y += Self.footCorrection(distance: Double(24 - (actorShadowHeightDS ?? 0)), scale: scale) * 2
                        result.actorAnchorsFeet = false
                    }
                    if let color = affine.tintRGB555 { result.actorTint = Tint(rgb555:color,amount:affine.tintAmount) }
                    if let hidden = affine.hidden { result.actorOpacity = hidden ? 0 : 1 }
                }
                if affine.selector & 8 != 0 {
                    result.targetScale = affine.scale; result.targetOffset.x += affine.xOffset * 2; result.targetOffset.y += affine.yOffset * 2
                    result.targetAnchorsFeet = affine.anchorsFeet
                    if let scale = affine.footAnchorScale {
                        result.targetOffset.y += Self.footCorrection(distance: Double(24 - (targetShadowHeightDS ?? 0)), scale: scale) * 2
                        result.targetAnchorsFeet = false
                    }
                    if let color = affine.tintRGB555 { result.targetTint = Tint(rgb555:color,amount:affine.tintAmount) }
                    if let hidden = affine.hidden { result.targetOpacity = hidden ? 0 : 1 }
                }
                continue
            }
            switch task.id {
            case 4:
                guard args.count >= 3, args[2] > 0 else { continue }
                let selector = args.count > 3 ? args[3] : 0, actorSelected = selector != 0 && selector != 2
                let selectedPlayer = actorSelected ? attackerIsPlayer : !attackerIsPlayer
                let side = selectedPlayer ? 1 : -1, count = args[2]
                let firstIncrement = Int(floor(Double(args[1] - args[0]) / Double(count))) * side
                let peak = args[0] + firstIncrement * count
                let poseAge = age - 1
                var angle = 0
                if (0..<count).contains(poseAge) { angle = args[0] + firstIncrement * (poseAge + 1) }
                else if poseAge == count { angle = peak }
                else if poseAge > count, poseAge <= count * 2 + 1 {
                    let increment = Int(floor(Double(args[0] - peak) / Double(count)))
                    angle = peak + increment * min(count,poseAge - count)
                }
                var pivot = CGPoint.zero
                if age < count * 2 + 3 {
                    // D0E8 zeroes the shared registers past the given arguments, so a selector-1
                    // rotation without pivot arguments turns about (0, 0) (move 130 variant 1).
                    if selector == 1 {
                        pivot = CGPoint(x:(args.count > 4 ? args[4] : 0) * 2,y:(args.count > 5 ? args[5] : 0) * 2)
                    }
                    else { pivot = CGPoint(x:40 * side * (selector == 2 ? -1 : 1) * 2,y:80) }
                }
                let degrees = Double(Int16(truncatingIfNeeded:angle)) * 360 / 65536
                if actorSelected { result.actorRotation = degrees; result.actorPivot = pivot }
                else { result.targetRotation = degrees; result.targetPivot = pivot }
            case 8:
                // The picture is back at its base on the last callback tick (move 27, 97, 98 and 332 captures).
                if (1...14).contains(age) {
                    let angle = ((65535 / 8) * min(8, age)) & 65535
                    let side = attackerIsPlayer ? 1.0 : -1.0
                    result.actorOffset.x += floor(HGSSParticleSimulation.sine(angle) * 32 * side / 4096) * 2
                    result.actorOffset.y += (8 + floor(HGSSParticleSimulation.cosine(angle) * -8 / 4096)) * 2
                }
            case 9:
                let poseAge = age - 1
                guard poseAge >= 0 else { continue }
                let side = attackerIsPlayer ? 1 : -1
                let outwardIncrement = HGSSMoveFixedMath.increment(delta:-32,count:3) * side
                let peakX = (outwardIncrement * 3) >> 12
                var x = peakX
                if poseAge < 3 { x = (outwardIncrement * (poseAge + 1)) >> 12 }
                else if poseAge >= 16 {
                    x = (peakX * 4096 + HGSSMoveFixedMath.increment(delta:-peakX,count:2) * min(2,poseAge - 15)) >> 12
                }
                let angle: Int
                if poseAge < 4 { angle = 0 }
                else if poseAge < 12 { angle = 455 * side * (poseAge - 3) }
                else if poseAge < 52 { angle = 3640 * side }
                else { angle = 3640 * side - 910 * side * min(4,poseAge - 51) }
                result.actorOffset.x += Double(x) * 2
                result.actorRotation = Double(angle) * 360 / 65536
                result.actorPivot = CGPoint(x:-80 * side,y:80)
            case 10:
                guard args.count >= 3, args[0] > 0, args[1] > 0 else { continue }
                let count = args[0] * args[1]
                if (1...count).contains(age) {
                    let angle = ((65535 / args[1]) * age) & 65535
                    let amplitude: Double = args[2] & (2 | 4) != 0 ? -32 : 32
                    let x = floor(HGSSParticleSimulation.sine(angle) * amplitude / 4096)
                    let y = 8 + floor(HGSSParticleSimulation.cosine(angle) * -8 / 4096)
                    addOffset(x:x * 2,y:y * 2,selector:args[2],to:&result)
                } else if age > count {
                    if args[2] & 2 != 0 { result.actorRotation = 0 }
                    if args[2] & 8 != 0 { result.targetRotation = 0 }
                }
            case 11:
                if (1...12).contains(age) { result.targetOffset.x += [4.0,0,-4,0][(age - 1) % 4] }
            case 55:
                if let sample = HGSSMoveHyperVoiceTracks.sample(taskID:55,at:age) {
                    result.actorOpacity = sample.actorHidden ? 0 : 1
                }
            case 59:
                // The picture and its OBJ copies both show each callback's position one frame late.
                if let sample = HGSSMoveTailGlowTracks.frame(at:min(age - 1,HGSSMoveTailGlowTracks.duration - 1)) {
                    result.actorOffset.x += sample.actorOffset.x; result.actorOffset.y += sample.actorOffset.y
                }
            case 77:
                guard args.count >= 3 else { continue }
                // Missing singles partner selectors resolve to physical battler0
                //in sourceD3CC, so both4/16 select the player's picture.
                let actorSelected = args[1] == 2 || ((args[1] == 4 || args[1] == 16) && attackerIsPlayer)
                let effectiveActor = actorSelected || (args[1] == 8 && targetIsActor)
                let point = effectiveActor ? actorPoint : targetPoint
                guard let point, let duration = HGSSMoveBatonPassTracks.duration(args:args) else {
                    result.diagnostics.append("Baton Pass movement requires raw Pokepic centre")
                    continue
                }
                let before = Self.frame(tasks:Array(tasks.prefix(taskIndex)),at:task.frame,
                    attackerIsPlayer:attackerIsPlayer,targetIsActor:targetIsActor,
                    spriteSequenceDuration:spriteSequenceDuration,actorPoint:actorPoint,targetPoint:targetPoint,
                    actorFootDistanceDS:actorFootDistanceDS,targetFootDistanceDS:targetFootDistanceDS,movePower:movePower,
                    actorShadowHeightDS:actorShadowHeightDS,targetShadowHeightDS:targetShadowHeightDS)
                let prior = effectiveActor ? before.actorOffset : before.targetOffset
                let snapshot = CGPoint(x:point.x + prior.x,y:point.y + prior.y)
                if let sample = HGSSMoveBatonPassTracks.frame(args:args,at:min(age,duration - 1),
                    selectedIsPlayer:effectiveActor ? attackerIsPlayer : !attackerIsPlayer,selectedPoint:snapshot) {
                    if actorSelected { result.actorOffset.x += sample.offset.x }
                    else { result.targetOffset.x += sample.offset.x }
                }
            case 43:
                // The 3D Pokepic shows each callback's squash one frame later.
                let age = age - 1
                guard age >= 0, age < 9 else { continue }
                let outward = age < 5
                let count = outward ? 4 : 3
                let steps = outward ? min(4,age + 1) : min(3,age - 4)
                let fromX = outward ? 256 : 179, toX = outward ? 179 : 256
                let fromY = outward ? 256 : 768, toY = outward ? 768 : 256
                let xFixed = fromX * 4096 + HGSSMoveFixedMath.increment(delta:toX - fromX,count:count) * steps
                let yFixed = fromY * 4096 + HGSSMoveFixedMath.increment(delta:toY - fromY,count:count) * steps
                let distance = (targetIsActor ? actorFootDistanceDS : targetFootDistanceDS) ?? 40
                if (targetIsActor ? actorFootDistanceDS : targetFootDistanceDS) == nil {
                    result.diagnostics.append("Fake Out uses source default foot offset; species FAA0 unavailable")
                }
                let scale = CGSize(width:Double(xFixed >> 12) / 256,height:Double(yFixed >> 12) / 256)
                let correction = Int(floor(2 * distance * (1 - Double(yFixed) / 4096 / 256) + 0.5)) / 2
                let shake = age < 8 ? [4.0,0,-4,0][age % 4] : 0
                if targetIsActor {
                    result.actorScale = scale; result.actorOffset.x += shake; result.actorOffset.y += Double(correction) * 2
                    result.actorAnchorsFeet = false
                } else {
                    result.targetScale = scale; result.targetOffset.x += shake; result.targetOffset.y += Double(correction) * 2
                    result.targetAnchorsFeet = false
                }
            case 30:
                //EBB0: 64-update actor loop, actor/target two-update shove,
                //then independent eight-update returns. Completion callbacks
                //initialize the next interpolation without advancing it.
                let side = attackerIsPlayer ? 1.0 : -1.0
                let poseAge = age - 1
                if (1...64).contains(poseAge) {
                    let angle = (1023 * poseAge) & 65535
                    let x = floor((HGSSParticleSimulation.sine(angle) * 131072 * side + 2048) / 4096 / 4096)
                    let y = floor((HGSSParticleSimulation.cosine(angle) * -32768 + 2048) / 4096 / 4096)
                    result.actorOffset = CGPoint(x:x * 2,y:(y + 8) * 2)
                } else if poseAge >= 65 && poseAge < 79 {
                    let x = poseAge < 71 ? Double(min(2,poseAge - 64) * 16) : Double(32 - (poseAge - 70) * 4)
                    result.actorOffset.x += x * side * 2
                }
                if poseAge >= 68 && poseAge < 88 {
                    let x = poseAge < 80 ? Double(min(2,poseAge - 67) * 16) : Double(32 - (poseAge - 79) * 4)
                    result.targetOffset.x += x * side * 2
                }
            case 23:
                // The player-side picture comes back one frame later than the foe's (move 185 tick 99).
                result.actorOpacity = (1..<(attackerIsPlayer ? 83 : 82)).contains(age) ? 0 : 1
            case 18:
                //CEC0/CCBC: constructor starts the Pokepic black fade. Palette
                //buffering samples both endpoints after each main callback.
                // Measured on the reference capture: the shake starts one frame after
                // the constructor, its rest frames sit one DS pixel off-centre toward the
                // attacker's facing, and the last one is held until the fade restores.
                let side = attackerIsPlayer ? 2.0 : -2.0
                if (1...33).contains(age) { result.targetOffset.x += age <= 16 ? [8.0,side,-8,-side][(age - 1) % 4] : -side }
                let amount = age <= 16 ? age : max(0,33 - age)
                result.targetTint = Tint(rgb555:0,amount:Double(min(16,amount)) / 16)
            case 13:
                guard (1...32).contains(age) else { continue }
                let expanding = (age - 1) / 8 % 2 == 0
                let step = min(6, (age - 1) % 8)
                let up = HGSSMoveFixedMath.increment(delta: 38, count: 6)
                let down = HGSSMoveFixedMath.increment(delta: -38, count: 6)
                // Setup starts the palette fade but leaves the previous scale in place.
                let fixedScale = expanding || step == 0
                    ? (256 * 4096 + up * (expanding ? step : 6)) >> 12
                    : (294 * 4096 + down * step) >> 12
                let scale = Double(fixedScale) / 256
                result.actorScale = CGSize(width: scale, height: scale)
                result.actorAnchorsFeet = false
                result.actorTint = Tint(rgb555: 32767, amount: Double(expanding ? step : 6 - step) / 16)
            case 14:
                guard (1...30).contains(age) else { continue }
                let phase = (age - 1) / 10
                let step = min(8, (age - 1) % 10)
                let values = [[256, 384, 256, 128], [384, 128, 128, 384], [128, 256, 384, 256]][phase]
                func scale(_ from: Int, _ to: Int) -> Double {
                    let increment = HGSSMoveFixedMath.increment(delta: to - from, count: 8)
                    return Double((from * 4096 + increment * step) >> 12) / 256
                }
                result.actorScale = CGSize(width: scale(values[0], values[1]), height: scale(values[2], values[3]))
            case 15:
                let distance = actorFootDistanceDS ?? 40
                if actorFootDistanceDS == nil { result.diagnostics.append("Teleport uses source default foot offset; species FAA0 unavailable") }
                let origin = actorPoint?.y ?? (attackerIsPlayer ? 224 : 96)
                if actorPoint == nil { result.diagnostics.append("Teleport uses canonical source battler Y; presentation anchor unavailable") }
                result.actorAnchorsFeet = false
                // Pokepic attribute writes are drawn by the next 3D frame.
                let age = age - 1
                if age >= 26 {
                    result.actorOpacity = 0; result.actorScale = CGSize(width:1,height:1)
                } else {
                    let step = min(10,max(0,age))
                    let xScale = Double((256 * 4096 + HGSSMoveFixedMath.increment(delta:25 - 256,count:10) * step) >> 12) / 256
                    let heightFX = 256 * 4096 + HGSSMoveFixedMath.increment(delta:460 - 256,count:10) * step
                    let initialHeight = Double(heightFX >> 12) / 256
                    // ov07_02222674 reads the interpolator's fx accumulator, not the truncated scale.
                    let exactHeight = Double(heightFX) / 4096 / 256
                    let finalHeight = Double(256 * 4096 + HGSSMoveFixedMath.increment(delta:460 - 256,count:10) * 10) / 4096 / 256
                    result.actorScale = CGSize(width:xScale,height:initialHeight)
                    if age <= 11 {
                        result.actorOffset.y += Self.footCorrection(distance:distance,scale:exactHeight) * 2
                    } else if age < 20 {
                        let from = Int(origin / 2 + Self.footCorrection(distance:distance,scale:finalHeight))
                        let count = min(5,max(0,age - 12))
                        let y = (from * 4096 + HGSSMoveFixedMath.increment(delta:-from,count:5) * count) >> 12
                        result.actorOffset.y = Double(y) * 2 - origin
                    } else {
                        let count = min(5,age - 19)
                        let height = Double((460 * 4096 + HGSSMoveFixedMath.increment(delta:-460,count:5) * count) >> 12) / 256
                        result.actorScale = CGSize(width:25.0 / 256,height:height)
                        let sourceYOffset = 40 - distance
                        let departure = Int(origin / 2 + Self.footCorrection(distance:distance,scale:finalHeight))
                        let arrival = (departure * 4096 + HGSSMoveFixedMath.increment(delta:-departure,count:5) * 5) >> 12
                        let y = Double(arrival) - sourceYOffset - Self.footCorrection(distance:distance,scale:height)
                        result.actorOffset.y = y * 2 - origin
                    }
                }
            case 16:
                // The constructor tick leaves both palettes untouched in the reference capture.
                let fadeAge = age - 1
                guard fadeAge >= 0, age < 44 else { continue }
                let black: Int, white: Int
                if fadeAge < 17 { black = min(16, fadeAge); white = min(16, fadeAge * 4) }
                else if fadeAge < 24 { black = 16; white = 16 }
                else { black = max(0, 16 - (fadeAge - 24)); white = max(0, 16 - (fadeAge - 24) * 4) }
                result.actorTint = Tint(rgb555: 0, amount: Double(black) / 16)
                result.backgroundTint = Tint(rgb555: 32767, amount: Double(white) / 16)
            case 60:
                guard args.count >= 3, args[1] > 0, args[2] > 0,
                      age > 0, age <= args[1] * args[2] else { continue }
                let angle = ((65535 / args[2]) * age) & 65535
                let x = floor(HGSSParticleSimulation.sine(angle) * 16 / 4096)
                let y = 8 + floor(-HGSSParticleSimulation.cosine(angle) * 4 / 4096)
                addOffset(x: x * 2, y: y * 2, selector: args[0], to: &result)
            case 24:
                func shakeX(at phaseAge: Int) -> Double {
                    guard (0..<168).contains(phaseAge), phaseAge % 21 < 20 else { return 0 }
                    let amplitude = [12, 10, 8, 6, 4, 2, 1, 0][phaseAge / 21]
                    return Double(amplitude * [1, 0, -1, 0][(phaseAge % 21) % 4] * 2)
                }
                // The BG scroll register is visible one tick before the Pokepic pose.
                result.backgroundOffset.x = shakeX(at: age - 10)
                let pictureX = shakeX(at: age - 11)
                result.actorOffset.x += pictureX
                result.targetOffset.x += pictureX
                let phaseAge = max(0, age - 10)
                let amount = age < 11 ? min(10, (age / 2) * 2)
                    : phaseAge < 168 && (1...2).contains(phaseAge % 21) ? 10 : 0
                if amount > 0 {
                    let color = (phaseAge / 21) % 2 == 0 ? 0 : 32767
                    result.backgroundPaletteFades.append(.init(bankMask: 0xff, rgb555: color, amount: amount, completed: false))
                }
            case 25:
                let poseAge = age - 1
                guard poseAge >= 0 else { continue }
                let actorSelected = (args.first ?? 0) == 0
                let cycle = min(3,poseAge / 8), local = poseAge % 8
                let sign = (attackerIsPlayer ? 1.0 : -1.0) * (cycle % 2 == 0 ? 1 : -1)
                let angle = poseAge < 32 ? Double([910,1820,2730,2730,1820,910,0,0][local]) * sign * 360 / 65536 : 0
                let bob = poseAge < 32 ? Double([0,1,2,2,1,0,0,0][local]) * 2 : 0
                let pivot = CGPoint(x:-sign * 32,y:100)
                if actorSelected {
                    result.actorRotation = angle; result.actorPivot = pivot; result.actorOffset.y += bob
                } else {
                    result.targetRotation = angle; result.targetPivot = pivot; result.targetOffset.y += bob
                }
            case 27:
                result.actorPivot.y = 200
                if (args.first ?? 0) == 0 {
                    result.actorRotation = Double(Self.flailAngles[min(age,Self.flailAngles.count - 1)]) * 360 / 65536
                } else if args.count >= 5 {
                    let poseAge = age - 1
                    let interval = max(1,args[3]), actions = max(0,args[4]) * 4
                    let last = actions > 0 ? 1 + (actions - 1) * interval : 0
                    var x = 0, y = 0
                    if min(poseAge,last) >= 1 {
                        for tick in 1...min(poseAge,last) {
                            let sign = [1,0,-1,0][((tick - 1) / interval) % 4]
                            x += args[1] * sign; y += args[2] * sign
                        }
                    }
                    result.targetOffset.x += Double(x) * 2; result.targetOffset.y += Double(y) * 2
                }
            case 28:
                let ranks = [30:1,50:2,70:3,90:4,110:5,150:6]
                let rank = ranks[movePower ?? 0] ?? 0
                if movePower == nil { result.diagnostics.append("Magnitude uses source default power; animation packet power unavailable") }
                if (2...41).contains(age) {
                    // The initial callback configures the shake without moving either plane.
                    let sign = [1.0,0,-1,0][(age - 2) % 4]
                    let x = Double(rank + 2) * sign * 2
                    result.actorOffset.x += x; result.targetOffset.x += x
                }
                if (1...40).contains(age) {
                    // The BG scroll reaches the display one frame before the Pokepic quads.
                    let sign = [1.0,0,-1,0][(age - 1) % 4]
                    result.backgroundOffset = CGPoint(x:Double(rank + 2) * sign * 2,y:Double(rank) * sign * 2)
                }
            case 29:
                let poseAge = age - 1
                if (0..<32).contains(poseAge) {
                    let phase = poseAge / 8, local = poseAge % 8
                    let from = phase % 2 == 0 ? 0 : 32, to = phase % 2 == 0 ? 32 : 0
                    let pixel: Int
                    if local == 0 { pixel = phase % 2 == 0 ? 0 : 31 }
                    else { pixel = (from * 4096 + HGSSMoveFixedMath.increment(delta:to - from,count:6) * min(6,local)) >> 12 }
                    result.actorOffset.y += Double(pixel) * 2
                }
            case 50:
                guard args.count >= 2, let duration = duration(taskID: 50, args: args) else { continue }
                if age >= duration {
                    result.actorOpacity = 1
                } else {
                    let toggles = min(max(0, args[0]) * 2, age / (max(0, args[1]) + 1))
                    if toggles % 2 != 0 { result.actorOpacity = 1 - result.actorOpacity }
                }
            case 51:
                guard args.count >= 3 else { continue }
                let count = max(1,args[0] & 65535), step = min(count,max(0,age - 1)) // First move shows a frame after creation.
                let actorSelected = args[2] & 2 != 0
                let sign = (actorSelected ? attackerIsPlayer : !attackerIsPlayer) ? 1 : -1
                let delta = Int(Int16(truncatingIfNeeded: args[1])) * sign
                let pixel = (HGSSMoveFixedMath.increment(delta:delta,count:count) * step) >> 12
                addOffset(x:Double(pixel) * 2,y:0,selector:args[2],to:&result)
            case 61:
                guard args.count >= 2 else { continue }
                let before = Self.frame(tasks:Array(tasks.prefix(taskIndex)),at:task.frame,
                    attackerIsPlayer:attackerIsPlayer,targetIsActor:targetIsActor,
                    spriteSequenceDuration:spriteSequenceDuration,actorPoint:actorPoint,targetPoint:targetPoint,
                    actorFootDistanceDS:actorFootDistanceDS,targetFootDistanceDS:targetFootDistanceDS,movePower:movePower,actorShadowHeightDS:actorShadowHeightDS,targetShadowHeightDS:targetShadowHeightDS)
                let actorSelected = args[0] & 2 != 0
                guard let origin = actorSelected ? actorPoint : targetPoint else { continue }
                let prior = actorSelected ? before.actorOffset.x : before.targetOffset.x
                let player = actorSelected ? attackerIsPlayer : !attackerIsPlayer
                let from = Int((origin.x + prior) / 2), to = player ? -80 : 336
                // Pokepic attribute writes are drawn by the next 3D frame.
                let count = max(1,args[1] & 65535), step = min(count,age)
                let pixel = (from * 4096 + HGSSMoveFixedMath.increment(delta:to - from,count:count) * step) >> 12
                if actorSelected { result.actorOffset.x = Double(pixel) * 2 - origin.x }
                else if args[0] & 8 != 0 { result.targetOffset.x = Double(pixel) * 2 - origin.x }
            case 62:
                guard !args.isEmpty else { continue }
                if args[0] & 2 != 0, actorPoint != nil { result.actorOffset = .zero }
                if args[0] & 8 != 0, targetPoint != nil { result.targetOffset = .zero }
            case 52, 57:
                guard let move = LinearMove(task: task, attackerIsPlayer: attackerIsPlayer, targetIsActor: targetIsActor) else { continue }
                for actorPicture in move.pictures {
                    // Only the picture's last writer in this tick contributes its absolute position.
                    guard let written = LinearMove.position(tasks: tasks, before: tasks.count, actorPicture: actorPicture, at: frame,
                              attackerIsPlayer: attackerIsPlayer, targetIsActor: targetIsActor),
                          written.index == taskIndex else { continue }
                    let offset = CGPoint(x: Double(written.position.x) * 2, y: Double(written.position.y) * 2)
                    if actorPicture { result.actorOffset.x += offset.x; result.actorOffset.y += offset.y }
                    else { result.targetOffset.x += offset.x; result.targetOffset.y += offset.y }
                }
            case 68:
                guard args.count >= 4 else { continue }
                let interval = max(1, args[2]), cycles = max(0, args[3])
                let repeats = args.count > 4 ? max(0, args[4]) + 1 : 1
                let cycle = 4 * interval * cycles + 1
                guard age < cycle * repeats else { continue }
                let local = age % cycle
                // The original skips writes for zero steps, holding the prior offset.
                let sign = local < cycle - 1 ? [1.0, 1, -1, -1][local / interval % 4] : 0
                // The steps run +, 0, −, 0 and only the non-zero ones and the final reset write the
                // scroll, so among overlapping shakes the most recent write stays on screen (move 317).
                func lastWrite(_ other: HGSSMoveScript.TaskEvent) -> Int? {
                    let a = other.arguments
                    guard !other.sprite, other.id == 68, a.count >= 4, other.frame <= frame,
                          (a.count > 5 && a[5] != 0) == (args.count > 5 && args[5] != 0) else { return nil }
                    let interval = max(1, a[2]), cycle = 4 * interval * max(0, a[3]) + 1
                    let total = cycle * (a.count > 4 ? max(0, a[4]) + 1 : 1), age = frame - other.frame
                    guard age < total else { return other.frame + total - 1 }
                    let local = age % cycle
                    return local < cycle - 1 && local / interval % 2 == 1 ? frame - local % interval - 1 : frame
                }
                let written = lastWrite(task) ?? frame
                let overwritten = tasks.enumerated().contains { index, other in
                    guard index != taskIndex, let otherWrite = lastWrite(other) else { return false }
                    return otherWrite > written || (otherWrite == written && index > taskIndex)
                }
                if overwritten { continue }
                let offset = CGPoint(x:Double(args[0]) * sign * 2,y:Double(args[1]) * sign * 2)
                if args.count > 5 && args[5] != 0 { result.bg2Offset = offset }
                else { result.backgroundOffset = offset }
            case 36:
                guard args.count >= 5 else { continue }
                let interval = max(1,args[2]), actions = max(0,args[3]) * 4
                let last = actions > 0 ? 1 + (actions - 1) * interval : 0
                // Shakes of the same pictures each write their base plus their own offset in creation
                // order, so while a later one is writing, its value replaces this one (moves 49, 85).
                let overwritten = tasks.contains { other in
                    guard !other.sprite, other.id == 36, other.frame > task.frame, other.arguments.count >= 5,
                          other.arguments[4] == args[4] else { return false }
                    let otherActions = max(0,other.arguments[3]) * 4
                    let otherLast = otherActions > 0 ? 1 + (otherActions - 1) * max(1,other.arguments[2]) : 0
                    return frame - other.frame >= 2 && frame - other.frame <= otherLast + 1
                }
                if args[4] & 256 != 0, age >= 2, age <= last + 1, !overwritten {
                    let sign = [1.0, 0, -1, 0][((age - 2) / interval) % 4]
                    addOffset(x:Double(args[0]) * sign * 2,y:Double(args[1]) * sign * 2,
                        selector:args[4],to:&result)
                }
                // The constructor reads the picture position as its base. If an earlier shake of
                // the same pictures is still displaced then, that displacement stays in the base
                // and is what this task restores when it ends. An earlier shake that outlives this
                // one writes its own base again once this one stops, so nothing remains (move 85).
                if args[4] & 256 != 0, age >= 2, !overwritten {
                    for other in tasks where !other.sprite && other.id == 36 && other.frame < task.frame
                        && other.arguments.count >= 5 && other.arguments[4] == args[4] {
                        let otherInterval = max(1,other.arguments[2]), otherActions = max(0,other.arguments[3]) * 4
                        let otherLast = otherActions > 0 ? 1 + (otherActions - 1) * otherInterval : 0
                        let otherAge = task.frame - 1 - other.frame
                        guard otherAge >= 2, otherAge <= otherLast + 1, other.frame + otherLast <= task.frame + last || age <= last + 1 else { continue }
                        let sign = [1.0, 0, -1, 0][((otherAge - 2) / otherInterval) % 4]
                        addOffset(x:Double(other.arguments[0]) * sign * 2,y:Double(other.arguments[1]) * sign * 2,
                            selector:args[4],to:&result)
                    }
                }
                if args[4] & 1024 != 0, age >= 1, age <= last {
                    let sign = [1.0, 0, -1, 0][((age - 1) / interval) % 4]
                    result.backgroundOffset.x += Double(args[0]) * sign * 2
                }
            case 74:
                // Native74 edits mainBG colours0...127; the paired zero restores originals.
                if let mode = args.first { result.backgroundPaletteGrayscale = mode != 0 }
            case 33:
                if let palette = HGSSMovePaletteTracks.sample33(args: args, at: age) {
                    result.backgroundPaletteFades.append(palette)
                }
            case 34:
                guard args.count >= 5 else { continue }
                let tintAge = age - 1
                guard tintAge >= 0 else { continue }
                // Source24008: framesPer precedes repeatCount. A zero delay is valid.
                let delay = max(0, args[1]) + 1, repeats = max(1, args[2])
                let peak = max(0, min(16, args[4]))
                let hold = args.count > 5 ? max(0, args[5]) : 0
                let cycle = peak * delay * 2 + 4
                guard tintAge < cycle * repeats + hold else { continue }
                // Source23FAA consumes the hold counter once; subsequent cycles have no hold.
                let firstCycle = cycle + hold
                let local = tintAge < firstCycle ? tintAge : (tintAge - firstCycle) % cycle
                let localHold = tintAge < firstCycle ? hold : 0
                // Pokepic clears the forward fade when it writes the peak.
                // Two task callbacks observe completion and start the reverse.
                let reverseStart = peak * delay + localHold + 2
                let amount = local < reverseStart ? min(peak, local / delay)
                    : max(0, peak - (local - reverseStart) / delay)
                let tint = Tint(rgb555: args[3], amount: Double(amount) / 16)
                switch args[0] {
                case 2: result.actorTint = tint
                case 8: result.targetTint = tint
                case 0x802, 0x804, 0x808, 0x810:
                    // Fixed roles in singles. Missing partner roles fall back to slot 0.
                    let selectsPlayer = args[0] != 0x808
                    if selectsPlayer == attackerIsPlayer { result.actorTint = tint }
                    else if targetIsActor { nonTargetTint = tint }
                    else { result.targetTint = tint }
                default: break
                }
            default: break
            }
        }
        if result.actorAnchorsFeet, result.actorScale.height != 1 {
            if actorFootDistanceDS == nil { result.diagnostics.append("Actor FAA0 unavailable; using source default foot offset") }
            result.actorOffset.y += Self.footCorrection(distance:actorFootDistanceDS ?? 40,scale:result.actorScale.height) * 2
            result.actorAnchorsFeet = false
        }
        if result.targetAnchorsFeet, result.targetScale.height != 1 {
            if targetFootDistanceDS == nil { result.diagnostics.append("Target FAA0 unavailable; using source default foot offset") }
            result.targetOffset.y += Self.footCorrection(distance:targetFootDistanceDS ?? 40,scale:result.targetScale.height) * 2
            result.targetAnchorsFeet = false
        }
        if targetIsActor {
            result.actorOffset.x += result.targetOffset.x; result.actorOffset.y += result.targetOffset.y
            result.targetOffset = .zero
            result.actorScale.width *= result.targetScale.width; result.actorScale.height *= result.targetScale.height
            result.targetScale = CGSize(width: 1, height: 1)
            result.actorOpacity *= result.targetOpacity; result.targetOpacity = 1
            result.actorRotation += result.targetRotation; result.targetRotation = 0
            result.actorCrop = result.targetCrop ?? result.actorCrop; result.targetCrop = nil
            result.actorZ = result.targetZ ?? result.actorZ; result.targetZ = nil
            if result.targetPivot != .zero { result.actorPivot = result.targetPivot; result.targetPivot = .zero }
            result.actorTint = result.targetTint ?? result.actorTint; result.targetTint = nil
        }
        if let nonTargetTint { result.targetTint = nonTargetTint }
        return result
    }

    private static func footCorrection(distance: Double, scale: Double) -> Double {
        //22674 rounds the twice-foot-distance delta before signed division by2.
        Double(Int(floor(2 * distance * (1 - scale) + 0.5)) / 2)
    }

    private static let flailAngles: [Int] = {
        var result: [Int] = [0], last = 0
        for (amplitude,count) in [(3640,3),(2730,3),(1820,2),(910,2),(0,1)] {
            for reverse in [false,true] {
                // ov07_02228E70 initializes the leg and applies its first step in the same callback.
                let from = reverse ? amplitude : -amplitude, to = reverse ? -amplitude : amplitude
                let increment = Int(floor(Double(to - from) / Double(count)))
                for step in 1...count { last = from + increment * step; result.append(last) }
                result.append(last) // Separate interpolation completion callback.
            }
        }
        result.append(0) // Original cleanup restores rotZ.
        return result
    }()

    /// Native52/57 (24BAC/252F8). The constructor reads the selected picture's X/Y as its base
    /// (31FA0) and runs the first callback (2525C), which writes base + progress as the picture's
    /// absolute position on every step through the last one. Overlapping moves of one picture
    /// therefore do not add up: the last task to write in a tick wins, and the picture keeps its
    /// last written position afterwards (move 117 variant 1 capture).
    private struct LinearMove {
        let frame: Int
        let count: Int
        let delta: (x: Int, y: Int)
        let pictures: [Bool]

        init?(task: HGSSMoveScript.TaskEvent, attackerIsPlayer: Bool, targetIsActor: Bool) {
            guard !task.sprite, task.id == 52 || task.id == 57 else { return nil }
            let args = task.arguments, needed = task.id == 52 ? 3 : 4
            guard args.count >= needed else { return nil }
            let selector = args[needed - 1]
            //24BAC/252F8 resolve the selected battler before22004, not
            //the attacker. Missing singles partners260/272 do nothing.
            guard selector & 2 != 0 || selector & 8 != 0 else { return nil }
            let selectedActor = selector & 2 != 0 || targetIsActor
            let sign = (selectedActor ? attackerIsPlayer : !attackerIsPlayer) ? 1 : -1
            frame = task.frame
            count = max(1, args[0] & 65535)
            delta = (Int(Int16(truncatingIfNeeded: Int(Int16(truncatingIfNeeded: args[1])) * sign)),
                     task.id == 57 ? Int(Int16(truncatingIfNeeded: Int(Int16(truncatingIfNeeded: args[2])) * sign)) : 0)
            // The low selector bits are source battler masks; a self-targeted move's target is the actor.
            let actor = selector & (2 | 64) != 0, target = selector & (8 | 32 | 64) != 0
            if targetIsActor { pictures = [true] }
            else { pictures = (actor ? [true] : []) + (target ? [false] : []) }
        }

        /// The last step written by a frame; the completion callback rewrites the final step.
        func lastAge(at frame: Int) -> Int? { frame < self.frame ? nil : min(frame - self.frame, count) }

        func progress(age: Int) -> (x: Int, y: Int) {
            let step = min(count, age + 1)
            return ((HGSSMoveFixedMath.increment(delta: delta.x, count: count) * step) >> 12,
                    (HGSSMoveFixedMath.increment(delta: delta.y, count: count) * step) >> 12)
        }

        /// The picture's last written position among `tasks[..<end]` by `frame`, with its writer.
        static func position(tasks: [HGSSMoveScript.TaskEvent], before end: Int, actorPicture: Bool, at frame: Int,
                             attackerIsPlayer: Bool, targetIsActor: Bool) -> (index: Int, position: (x: Int, y: Int))? {
            var latest: (index: Int, writeFrame: Int, move: LinearMove, age: Int)?
            for index in 0..<end {
                guard let move = LinearMove(task: tasks[index], attackerIsPlayer: attackerIsPlayer, targetIsActor: targetIsActor),
                      move.pictures.contains(actorPicture), let age = move.lastAge(at: frame) else { continue }
                // Constructors and callbacks run in task order, so a later task wins a shared tick.
                if latest.map({ move.frame + age >= $0.writeFrame }) ?? true {
                    latest = (index, move.frame + age, move, age)
                }
            }
            guard let latest else { return nil }
            let base = position(tasks: tasks, before: latest.index, actorPicture: actorPicture, at: latest.move.frame,
                                attackerIsPlayer: attackerIsPlayer, targetIsActor: targetIsActor)?.position ?? (x: 0, y: 0)
            let step = latest.move.progress(age: latest.age)
            return (latest.index, (base.x + step.x, base.y + step.y))
        }
    }

    private static func addOffset(x: Double, y: Double, selector: Int, to frame: inout Frame) {
        // The low selector bits are source battler masks. High bits carry task options.
        if selector & (2 | 64) != 0 {
            frame.actorOffset.x += x
            frame.actorOffset.y += y
        }
        if selector & (8 | 32 | 64) != 0 {
            frame.targetOffset.x += x
            frame.targetOffset.y += y
        }
    }
}
