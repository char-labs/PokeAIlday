import Foundation

/// Source brightness.c, main.c123 and overlay07 D2F4/D330/D374/ED94/DF1C.
/// Plane selection is part of the effect: opcode85 does not brighten3D Pokémon/BG0.
struct HGSSMoveScreenTracks {
    struct BrightnessSample: Equatable {
        let value: Int
        let planeMask: Int
        let screenMask: Int
        let completed: Bool
        var whiteAmount: Double { Double(max(0, value)) / 16 }
        func affects(plane: Int) -> Bool { planeMask & plane != 0 }
    }
    struct BackgroundConfiguration: Equatable {
        let resourceID: Int
        let transitionType: Int
        let flags: Int
        let initialAlphaA: Int
        let initialAlphaB: Int
        let goalAlphaA: Int
        let goalAlphaB: Int
        let fadeInSpeed: Int
        let fadeOutSpeed: Int
    }
    private struct Brightness {
        var current = 0
        var target = 16
        var count: Int
        var integer: Int
        var fraction: Int
        var fractionalCount = 0
        var direction = 1
        var active: Bool
        init(count: Int) {
            self.count = count
            integer = count == 0 ? 0 : 16 / count
            fraction = count == 0 ? 0 : 16 % count
            active = count != 0
        }
        mutating func reverse() {
            guard count != 0 else { return } // StartBrightnessTransition(0) performs no write.
            current = 16; target = 0; direction = -1; fractionalCount = 0
            active = count != 0
        }
        mutating func step() {
            guard active else { return }
            var finished = false
            if target != current + direction * integer && current != target {
                current += direction * integer
                fractionalCount += fraction
                if fractionalCount >= count {
                    current += direction
                    if current != target { fractionalCount -= count }
                    else { finished = true }
                }
            } else { current = target; finished = true }
            if finished { active = false }
        }
    }

    /// Includes the creation frame and the callback which restores blend registers.
    /// New4097-priority tasks are skipped during the creation queue pass; the
    /// global VBlank brightness step still runs on that frame (sys_task.c).
    static func duration85(argument: Int) -> Int {
        brightnessFrames(argument: argument).count
    }

    /// `lateStepFrame` is the frame whose second VBlank step reaches the display one frame late.
    static func brightness85(argument: Int, at frame: Int, lateStepFrame: Int? = nil) -> BrightnessSample? {
        guard frame >= 0 else { return nil }
        let frames = brightnessFrames(argument: argument, lateStepFrame: lateStepFrame)
        return frames.indices.contains(frame) ? frames[frame] : nil
    }

    private static func brightnessFrames(argument: Int, lateStepFrame: Int? = nil) -> [BrightnessSample] {
        let count = Int(UInt8(truncatingIfNeeded: argument))
        var brightness = Brightness(count: count), returning = false
        var frames: [BrightnessSample] = []
        // Measured on the reference capture (count 6: 5, 10, 16, 11, 6, 0): every frame,
        // including the creation frame, advances two steps, and the peak is displayed
        // before the transition reverses.
        for index in 0..<520 {
            let steps = index == lateStepFrame ? 1 : lateStepFrame.map { index == $0 + 1 } == true ? 3 : 2
            for _ in 0..<steps { brightness.step() }
            let completed = !brightness.active && returning
            frames.append(BrightnessSample(value: brightness.current, planeMask: 0x3c, screenMask: 1, completed: completed))
            if completed { break }
            if !brightness.active { brightness.reverse(); returning = true }
        }
        return frames
    }

    /// Opcode86 extends opcode16 with packed signed palette-fade speed deltas.
    /// Offsets0xE/0xF are speeds; alpha coefficients remain offsets9/0xA.
    static func background86(args: [Int], variables: [Int: Int] = [:]) -> BackgroundConfiguration? {
        guard args.count == 3 else { return nil }
        let type = args[1] & 65535
        guard (0...2).contains(type) else { return nil }
        let selector = Int(Int16(truncatingIfNeeded: args[2]))
        let magnitude = Int(Int16(truncatingIfNeeded: args[2] >> 16))
        guard (0...6).contains(selector) else { return nil }
        let preset = variables[5, default: 0]
        let a = preset == 2 ? 7 : 0, b = preset == 2 ? 15 : 31
        var fadeIn = 0, fadeOut = 0
        switch selector {
        case 1: fadeIn += magnitude
        case 2: fadeIn -= magnitude
        case 3: fadeOut += magnitude
        case 4: fadeOut -= magnitude
        case 5: fadeIn += magnitude; fadeOut += magnitude
        case 6: fadeIn -= magnitude; fadeOut -= magnitude
        default: break
        }
        return BackgroundConfiguration(resourceID: args[0], transitionType: type,
            flags: Int(UInt16(truncatingIfNeeded: args[1] >> 16)),
            initialAlphaA: Int(Int8(truncatingIfNeeded: a)), initialAlphaB: Int(Int8(truncatingIfNeeded: b)),
            goalAlphaA: preset == 1 ? 15 : 29, goalAlphaB: preset == 1 ? 7 : 2,
            fadeInSpeed: Int(Int8(truncatingIfNeeded: fadeIn)), fadeOutSpeed: Int(Int8(truncatingIfNeeded: fadeOut)))
    }
    struct AlphaSample: Equatable {
        let foreground: Int
        let underlay: Int
        let complete: Bool
    }

    /// DFB4/E0B4 use byte coefficients and a separate completion callback.
    static func alpha0(configuration: BackgroundConfiguration, at age: Int, returning: Bool) -> AlphaSample {
        var a = Int(UInt8(truncatingIfNeeded: configuration.initialAlphaA))
        var b = Int(UInt8(truncatingIfNeeded: configuration.initialAlphaB))
        var complete = false
        let updates = max(0, age - (returning ? 0 : 1))
        for _ in 0..<min(512, updates) {
            var done = 0
            if a < configuration.goalAlphaA { a = (a + 2) & 255 } else { done += 1 }
            if b > configuration.goalAlphaB { b = (b - 2) & 255 } else { done += 1 }
            if done == 2 {
                a = configuration.goalAlphaA + (returning ? 2 : 0)
                b = configuration.goalAlphaB - (returning ? 2 : 0)
                complete = true
                break
            }
        }
        // BLDALPHA uses five coefficient bits; hardware saturates values16..31.
        return AlphaSample(foreground: min(16, a & 31), underlay: min(16, b & 31), complete: complete)
    }

    static func alpha0Completion(configuration: BackgroundConfiguration, returning: Bool) -> Int {
        for age in 0..<520 where alpha0(configuration: configuration, at: age, returning: returning).complete {
            return age
        }
        return 520
    }

    /// DS alpha blending adds independently weighted5-bit channels, then clamps.
    /// Transparent tile index0 contributes no second target, so the visible plane
    /// retains its colour instead of being faded against an invented black pixel.
    static func blendRGB555(foreground: Int?, underlay: Int?, alpha: AlphaSample) -> Int? {
        guard let foreground else { return underlay.map { $0 & 32767 } }
        guard let underlay else { return foreground & 32767 }
        let a = max(0, min(16, alpha.foreground)), b = max(0, min(16, alpha.underlay))
        var result = 0
        for shift in [0, 5, 10] {
            let channel = min(31, (((foreground >> shift) & 31) * a + ((underlay >> shift) & 31) * b) >> 4)
            result |= channel << shift
        }
        return result
    }

    struct PaletteTransitionSample: Equatable {
        let amount: Int
        let swapped: Bool
        let completed: Bool
    }
    private static func palette1Parameters(speed: Int) -> (step: Int, interval: Int, updates: Int) {
        let signed = Int(Int8(truncatingIfNeeded: speed))
        let step = signed < 0 ? abs(signed) + 2 : 2
        return (step, max(0, signed) + 1, (16 + step - 1) / step)
    }
    static func palette1(speed: Int, returning: Bool, at age: Int) -> PaletteTransitionSample? {
        let duration = palette1Duration(speed: speed, returning: returning)
        guard (0..<duration).contains(age) else { return nil }
        let p = palette1Parameters(speed: speed)
        let swap = palette1SwapFrame(speed: speed, returning: returning)
        func progress(since start: Int) -> Int {
            let elapsed = age - start
            return elapsed < 1 ? 0 : min(16, (1 + (elapsed - 1) / p.interval) * p.step)
        }
        let amount = age < swap ? progress(since: 1) : 16 - progress(since: swap)
        return PaletteTransitionSample(amount: amount, swapped: age >= swap, completed: age == duration - 1)
    }
    static func palette1SwapFrame(speed: Int, returning: Bool) -> Int {
        let p = palette1Parameters(speed: speed)
        return 3 + (p.updates - 1) * p.interval
    }
    static func palette1Duration(speed: Int, returning: Bool) -> Int {
        let p = palette1Parameters(speed: speed)
        // Palette task priorityUInt32(-2) runs AFTER transition1100. ForceBegin
        // applies the start immediately; the next callback observes completion.
        return 6 + 2 * (p.updates - 1) * p.interval
    }
}
