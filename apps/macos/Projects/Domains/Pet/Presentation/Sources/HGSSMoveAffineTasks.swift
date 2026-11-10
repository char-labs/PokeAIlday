import Foundation

/// Original overlay07 native task19/40/42, replayed without touching combat state.
/// Scale calculations preserve the source fx8 output and fx12 interpolation clocks.
enum HGSSMoveAffineTasks {
    struct Sample: Equatable {
        var scale = CGSize(width: 1, height: 1)
        var xOffset = 0.0
        var yOffset = 0.0 // Original DS pixels, before the scene's ×2 scale.
        var hidden: Bool?
        var selector = 2
        var anchorsFeet = true
        var footAnchorScale: Double? = nil
        var tintRGB555: Int?
        var tintAmount = 0.0
    }

    static func duration(id: Int, args: [Int]) -> Int? {
        if id == 40 { return args.count >= 2 ? 0 : nil }
        return timeline(id: id, args: args)?.count
    }

    static func sample(id: Int, args: [Int], at tick: Int) -> Sample? {
        guard tick >= 0 else { return nil }
        if id == 40 {
            guard args.count >= 2 else { return nil }
            return Sample(hidden: args[1] != 0, selector: args[0])
        }
        guard let frames = timeline(id: id, args: args) else { return nil }
        let startsOnCallback = [5, 6, 19, 31, 53].contains(id)
        if startsOnCallback, tick == 0 { return Sample() }
        let poseTick = startsOnCallback ? tick - 1 : tick
        if frames.indices.contains(poseTick) { return frames[poseTick] }
        return id == 53 || id == 5 ? frames.last : nil
    }

    static func chainedPose(tasks: [HGSSMoveScript.TaskEvent], at frame: Int, shadowHeight: Int) -> Sample? {
        typealias Track = (start: Int, originY: Double, frames: [Sample])
        var previous: Track?
        func pose(_ track: Track, at tick: Int) -> Sample {
            let index = min(max(0, tick - track.start), track.frames.count - 1)
            var sample = track.frames[index]
            let scale = track.frames[...index].last { $0.footAnchorScale != nil }?.footAnchorScale ?? 1
            let correction = Int(floor(2 * Double(24 - shadowHeight) * (1 - scale) + 0.5)) / 2
            sample.yOffset = track.originY + Double(correction)
            sample.anchorsFeet = false
            return sample
        }
        for task in tasks where task.frame <= frame {
            guard let samples = affine(task.arguments), !samples.isEmpty else { continue }
            // A new constructor snapshots the preceding display pose. An older
            // queued callback can still publish its final sample on this tick.
            if let previous, frame == task.frame, frame - previous.start < previous.frames.count {
                return pose(previous, at: frame)
            }
            let originY = previous.map { pose($0, at: task.frame - 1).yOffset } ?? 0
            previous = (task.frame, originY, samples)
        }
        return previous.map { pose($0, at: frame) }
    }

    private struct Interpolation {
        var x: Int
        var y: Int
        var incrementX: Int
        var incrementY: Int
        var remaining: Int
        init(x0: Int, x1: Int, y0: Int, y1: Int, count: Int) {
            x = x0 << 12; y = y0 << 12
            incrementX = HGSSMoveFixedMath.increment(delta:x1 - x0,count:count)
            incrementY = HGSSMoveFixedMath.increment(delta:y1 - y0,count:count)
            remaining = count
        }
        mutating func step(sharedIncrement: Bool = false) -> Bool {
            guard remaining > 0 else { return false }
            x += incrementX; y += sharedIncrement ? incrementX : incrementY
            remaining -= 1
            return true
        }
        var scale: CGSize { CGSize(width: Double(x >> 12) / 256, height: Double(y >> 12) / 256) }
        var pixelY: Double { Double(y >> 12) }
        /// The foot correction reads the interpolator's fx accumulator, not the truncated scale.
        var exactScaleY: Double { Double(y) / 4096 / 256 }
    }

    private static func timeline(id: Int, args: [Int]) -> [Sample]? {
        switch id {
        case 19: return splash()
        case 31: return swagger()
        case 42: return affine(args)
        case 53: return stockpile(args)
        case 5: return strength(args)
        case 6: return bulkUp()
        default: return nil
        }
    }

    private static func bulkUp() -> [Sample] {
        var frames: [Sample] = []
        let rows = [[100,150,100,50,10],[150,50,50,150,10],[50,100,150,100,5],
            [100,150,100,150,5],[150,100,150,100,5]]
        for (index,row) in rows.enumerated() {
            var scale = Interpolation(x0:row[0] * 256 / 100,x1:row[1] * 256 / 100,
                y0:row[2] * 256 / 100,y1:row[3] * 256 / 100,count:row[4])
            while scale.step() { frames.append(Sample(scale:scale.scale)) }
            frames.append(index == rows.count - 1 ? Sample() : Sample(scale:scale.scale))
        }
        frames.append(Sample()) // Cleanup callback after resetting scale and Y.
        return frames
    }

    private static func swagger() -> [Sample] {
        (0..<42).map { age in
            let scale: Double
            if age < 8 { scale = Double(256 + 16 * (age + 1)) / 256 }
            else if age < 14 { scale = 1.5 }
            else if age < 22 { scale = Double(384 - 16 * (age - 13)) / 256 }
            else { scale = 1 }
            return Sample(scale:CGSize(width:scale,height:scale))
        }
    }

    private static func strength(_ args: [Int]) -> [Sample]? {
        guard args.count >= 4, args[2] > 0, args[3] > 0 else { return nil }
        let low = args[0] * 256 / 100, high = args[1] * 256 / 100
        var scale = Interpolation(x0:256,x1:low,y0:256,y1:low,count:args[2])
        var state = 0, shake = 0, cycles = 0, palette: (cur:Int,end:Int)?
        var result: [Sample] = [], visible = Sample()
        while result.count < 4096 {
            switch state {
            case 0:
                if scale.step() {
                    visible.scale = scale.scale
                    if shake < 40 { visible.xOffset += [2.0,0,-2,0][shake % 4]; shake += 1 }
                } else { state = 1 }
            case 1:
                palette = (0,10); state = 2
            case 2:
                if palette == nil { palette = (10,0); state = 3 }
            case 3:
                if palette == nil {
                    cycles += 1
                    if cycles < 3 { state = 1 }
                    else {
                        scale = Interpolation(x0:low,x1:high,y0:low,y1:high,count:args[3]); state = 4
                    }
                }
            case 4:
                if scale.step() { visible.scale = scale.scale }
                else { state = 5 }
            case 5:
                if scale.step() { visible.scale = scale.scale }
                else { visible.scale = CGSize(width:1,height:1); state = 6 }
            default:
                result.append(visible); return result
            }
            // PokepicManager buffers the current palette amount after the main callback.
            if let fade = palette {
                visible.tintRGB555 = 31; visible.tintAmount = Double(fade.cur) / 16
                if fade.cur == fade.end { palette = nil }
                else { palette = (fade.cur + (fade.end > fade.cur ? 1 : -1),fade.end) }
            }
            result.append(visible)
        }
        return nil
    }

    private static func stockpile(_ args: [Int]) -> [Sample]? {
        guard args.count >= 5, args[2] > 0, args[3] > 0 else { return nil }
        let low = args[0] * 256 / 100, high = args[1] * 256 / 100
        var scale = Interpolation(x0:256,x1:low,y0:256,y1:low,count:args[2])
        var state = 0, wait = 0, shake = 0, result: [Sample] = [], visible = Sample()
        while result.count < 4096 {
            switch state {
            case 0:
                if scale.step() {
                    visible.scale = scale.scale
                    if shake < 40 { visible.xOffset += [2.0,0,-2,0][shake % 4]; shake += 1 }
                } else { state = 1 }
            case 1:
                wait += 1
                if wait > (args[4] & 255) {
                    scale = Interpolation(x0:low,x1:high,y0:low,y1:high,count:args[3]); state = 2
                }
            case 2:
                if scale.step() { visible.scale = scale.scale }
                else { state = 3 }
            case 3:
                if scale.step() { visible.scale = scale.scale }
                else { visible.scale = CGSize(width:1,height:1); state = 4 }
            default:
                result.append(visible); return result
            }
            result.append(visible)
        }
        return nil
    }

    private static func splash() -> [Sample] {
        // Tables ov07_022366F5 and ov07_022366D8. Each row is a5-update
        // phase, and the callback executes all3phases3times.
        let scales = [[100, 120, 100, 80], [120, 100, 80, 120], [100, 100, 120, 100]]
        let positions = [[0, 16], [16, 0], [0, 0]]
        var state = 0, phase = 0, cycles = 0
        var scale = Interpolation(x0: 256, x1: 256, y0: 256, y1: 256, count: 1)
        var position = Interpolation(x0: 0, x1: 0, y0: 0, y1: 0, count: 1)
        var result: [Sample] = [], visible = Sample()
        while result.count < 66 {
            switch state {
            case 0:
                let s = scales[phase], y = positions[phase]
                scale = Interpolation(x0: (s[0] << 8) / 100, x1: (s[1] << 8) / 100,
                    y0: (s[2] << 8) / 100, y1: (s[3] << 8) / 100, count: 5)
                position = Interpolation(x0: 0, x1: 0, y0: y[0], y1: y[1], count: 5)
                phase += 1; state = 1
            case 1:
                let scaling = scale.step(), moving = position.step()
                if !scaling && !moving {
                    if phase >= 3 {
                        cycles += 1; phase = 0
                        if cycles >= 3 { state = 2 }
                    } else { state = 0 }
                }
                visible.scale = scale.scale; visible.yOffset = position.pixelY
            default:
                result.append(Sample())
                return result
            }
            result.append(visible)
        }
        return result
    }

    private static func affine(_ args: [Int]) -> [Sample]? {
        guard args.count >= 8, args[5] != 0 else { return nil }
        let packed = UInt32(truncatingIfNeeded: args[7]), repeats = args[6] & 65535
        let outward = Int(packed >> 16), backward = Int(packed & 65535)
        let hold = args[6] >> 16
        guard outward > 0, backward > 0, repeats <= 256,
              outward <= 600, backward <= 600, hold >= 0, hold <= 600 else { return nil }
        func converted(_ index: Int) -> Int { Int(Int16(truncatingIfNeeded: (args[index] << 8) / args[5])) }
        func interpolation(reverse: Bool) -> Interpolation {
            Interpolation(x0: converted(reverse ? 2 : 1), x1: converted(reverse ? 1 : 2),
                y0: converted(reverse ? 4 : 3), y1: converted(reverse ? 3 : 4), count: reverse ? backward : outward)
        }
        var result: [Sample] = [], visible = Sample(selector: args[0], footAnchorScale: 1)
        var state = 0, remaining = repeats, wait = hold
        var scale = interpolation(reverse: false)
        while result.count < 4096 {
            switch state {
            case 0:
                scale = interpolation(reverse: false)
                // The source's immediate initial update calls22558, which uses
                // the x increment for BOTH axes. Later updates use separate axes.
                _ = scale.step(sharedIncrement: true)
                visible.scale = scale.scale; visible.anchorsFeet = false
                state = 1
            case 1:
                if scale.step() {
                    visible.scale = scale.scale
                    visible.anchorsFeet = true
                    visible.footAnchorScale = scale.exactScaleY
                }
                else { state = 2 }
            case 2:
                if wait > 0 { wait -= 1 }
                else {
                    scale = interpolation(reverse: true)
                    _ = scale.step()
                    visible.scale = scale.scale; visible.anchorsFeet = false
                    state = 4
                }
            case 4:
                if scale.step() {
                    visible.scale = scale.scale
                    visible.anchorsFeet = true
                    visible.footAnchorScale = scale.exactScaleY
                }
                else {
                    remaining -= 1
                    if remaining > 0 { state = 0; wait = hold }
                    else { state = 5 }
                }
            default:
                result.append(Sample(selector: args[0]))
                return result
            }
            result.append(visible)
        }
        return nil
    }
}
