import Foundation

/// The HGSS evolution scene as a pure function of its frame (30 Hz main loop), following
/// pret/pokeheartgold asm/unk_020755E8.s `sub_02075E14`, which matches pokeplatinum's
/// `Evolution_Main` state machine constant for constant.
struct HGSSEvolutionTimeline: Equatable {
    enum Message: Equatable { case evolving, congratulations, stopped }

    struct Frame: Equatable {
        /// BG window rows (top inclusive, bottom exclusive). Only the message box shows outside them.
        var windowTop = 0
        var windowBottom = HGSSEvolutionTimeline.windowHeight
        /// Affine scales, 0x100 = 1.0.
        var sourceScale = HGSSEvolutionTimeline.fullScale
        var targetScale = 0
        /// Pokepic palette blend towards white, 0...16.
        var spriteWhite = 0
        /// BG palette blend towards white (every palette but the message box's 10 and 11), 0...16.
        var backgroundWhite = 0
        /// Whole-screen palette blend towards black, 0...16.
        var black = 0
        var message: Message?
        /// Frames since `message` started printing.
        var messageElapsed = 0
        /// Tick of the front animation the source or evolved Pokémon is playing.
        var sourceAnimationTick: Int?
        var targetAnimationTick: Int?
        /// Frame of the particle simulation, whose origin is `whitenFrame`.
        var particleFrame: Int?
    }

    static let framesPerSecond = 30
    static let fullScale = 0x100
    /// Both Pokepics sit at (128, 80) on the main screen.
    static let spriteCentre = (x: 128, y: 80)
    /// WIN0 spans rows 0..<160 and clamps to 40..<120, two rows a frame.
    static let windowHeight = 160
    static let windowClamp = 40
    static let fadeLevels = 16

    /// Frames the opening message and the source Pokémon's animation take.
    let introLength: Int
    /// Frames from the alternation's start until no emitter is active.
    let swirlLength: Int
    /// Frames emitter 12 stays active after the flash.
    let finaleLength: Int
    /// Frames the evolved (or, on cancel, the source) Pokémon's animation takes.
    let revealLength: Int
    /// Reduced motion keeps the messages and swaps the Pokémon without flashes, bars or particles.
    var reduced = false

    /// The opening fade from black: wait 1, 16 → 0.
    static let messageFrame = paletteFadeLength(wait: 1)
    var introEndFrame: Int { Self.messageFrame + introLength }
    func playbackTick(proposed: Int, openingConfirmed: Bool) -> Int {
        openingConfirmed ? proposed : min(proposed, introEndFrame)
    }

    /// Emitter 0 starts and both Pokepics begin turning white (delay 20 after the BGM starts).
    var whitenFrame: Int { introEndFrame + 20 }
    /// The window finished clamping; emitters 1, 2, 7, 8, 9, 11 start and the Pokémon alternate (delay 40).
    var alternateFrame: Int { reduced ? whitenFrame : whitenFrame + 40 }
    /// No emitter is left: emitters 3, 4, 5, 6, 10 start and the screen fades to white (wait 2).
    var flashFrame: Int { reduced ? alternateFrame : alternateFrame + swirlLength }
    /// Emitter 12 starts and the screen (wait 4) and Pokepics (delay 3) fade back from white.
    var restoreFrame: Int { reduced ? flashFrame : flashFrame + Self.paletteFadeLength(wait: 2) + 8 }
    /// The evolved Pokémon animates once the fade and emitter 12 are over.
    var revealFrame: Int { reduced ? restoreFrame : restoreFrame + max(Self.paletteFadeLength(wait: 4), finaleLength) }
    /// The species changes and the congratulations message prints.
    var commitFrame: Int { revealFrame + revealLength }
    /// The message's delay 40 is over; the scene waits for the player.
    var endFrame: Int { commitFrame + 40 }

    /// B only works while the Pokémon alternate, so an earlier request waits for that state.
    func cancelFrame(requestedAt frame: Int) -> Int? {
        frame < flashFrame ? max(frame, alternateFrame) : nil
    }
    /// The cancel flash (wait 0) fades to white, then back with the source Pokémon restored.
    func cancelRestoreFrame(_ cancel: Int) -> Int { reduced ? cancel : cancel + Self.paletteFadeLength(wait: 0) }
    func cancelMessageFrame(_ cancel: Int) -> Int {
        cancelRestoreFrame(cancel) + (reduced ? 0 : Self.fadeLevels) + revealLength
    }
    /// The stopped message prints, then delay 20 and a fade to black (wait 1).
    func cancelEndFrame(_ cancel: Int) -> Int { cancelMessageFrame(cancel) + 60 + Self.paletteFadeLength(wait: 1) }
    /// The closing fade to black after the player confirms.
    static let closeLength = paletteFadeLength(wait: 1)

    /// `PaletteData_BeginPaletteFade` applies its first level at once, then moves two levels every
    /// `wait + 1` frames; the fade ends on the frame that shows the last level.
    static func paletteFadeLength(wait: Int) -> Int { 1 + (fadeLevels / 2 - 1) * (wait + 1) }
    static func paletteFade(elapsed: Int, wait: Int, rising: Bool) -> Int {
        let steps = elapsed <= 0 ? 0 : 1 + (elapsed - 1) / (wait + 1)
        let level = min(fadeLevels, steps * 2)
        return rising ? level : fadeLevels - level
    }
    /// `Pokepic_StartPaletteFade` moves one level every `delay + 1` frames.
    static func spriteFade(elapsed: Int, delay: Int, rising: Bool) -> Int {
        let level = min(fadeLevels, max(0, elapsed) / (delay + 1))
        return rising ? level : fadeLevels - level
    }

    /// Scales after `elapsed` frames of the shrink-and-grow loop: the source shrinks while the
    /// evolved form grows, then back, and each full cycle doubles the step from 8 up to 64.
    static func alternation(elapsed: Int) -> (source: Int, target: Int) {
        var source = fullScale, target = 0, delta = 8, shrinking = true
        for _ in 0..<max(0, elapsed) {
            if shrinking {
                source -= delta; target += delta
                if source == 0 { shrinking = false }
            } else {
                source += delta; target -= delta
                if target == 0 {
                    shrinking = true
                    if delta < 64 { delta *= 2 }
                }
            }
        }
        return (source, target)
    }

    func frame(at tick: Int, cancelledAt cancel: Int? = nil, closedAt close: Int? = nil) -> Frame {
        var frame = Frame()
        frame.black = Self.paletteFade(elapsed: tick, wait: 1, rising: false)
        if tick >= Self.messageFrame {
            frame.message = .evolving
            frame.messageElapsed = tick - Self.messageFrame
            if tick < introEndFrame { frame.sourceAnimationTick = tick - Self.messageFrame }
        }
        if let cancel, tick >= cancel { return cancelled(frame, tick: tick, cancel: cancel) }
        if reduced {
            if tick >= flashFrame { frame.sourceScale = 0; frame.targetScale = Self.fullScale }
        } else if tick >= whitenFrame {
            frame.particleFrame = tick - whitenFrame
            frame.spriteWhite = Self.spriteFade(elapsed: tick - whitenFrame, delay: 4, rising: true)
            frame.windowTop = min(Self.windowClamp, 2 * (tick - whitenFrame))
            if tick >= alternateFrame {
                (frame.sourceScale, frame.targetScale) = Self.alternation(elapsed: tick - alternateFrame)
            }
            if tick >= flashFrame {
                frame.sourceScale = 0; frame.targetScale = Self.fullScale
                frame.windowTop = max(0, Self.windowClamp - 2 * (tick - flashFrame))
                frame.backgroundWhite = Self.paletteFade(elapsed: tick - flashFrame, wait: 2, rising: true)
            }
            if tick >= restoreFrame {
                frame.backgroundWhite = Self.paletteFade(elapsed: tick - restoreFrame, wait: 4, rising: false)
                frame.spriteWhite = Self.spriteFade(elapsed: tick - restoreFrame, delay: 3, rising: false)
            }
            frame.windowBottom = Self.windowHeight - frame.windowTop
        }
        if tick >= revealFrame, tick < commitFrame { frame.targetAnimationTick = tick - revealFrame }
        if tick >= commitFrame {
            frame.message = .congratulations
            frame.messageElapsed = tick - commitFrame
        }
        if let close, tick >= close { frame.black = Self.paletteFade(elapsed: tick - close, wait: 1, rising: true) }
        return frame
    }

    private func cancelled(_ current: Frame, tick: Int, cancel: Int) -> Frame {
        var frame = current
        let restore = cancelRestoreFrame(cancel), message = cancelMessageFrame(cancel)
        if tick < restore {
            let live = self.frame(at: tick)
            frame = live
            frame.backgroundWhite = Self.paletteFade(elapsed: tick - cancel, wait: 0, rising: true)
            return frame
        }
        if !reduced {
            frame.backgroundWhite = Self.paletteFade(elapsed: tick - restore, wait: 0, rising: false)
            frame.spriteWhite = Self.spriteFade(elapsed: tick - restore, delay: 0, rising: false)
        }
        let animation = tick - restore - (reduced ? 0 : Self.fadeLevels)
        if animation >= 0, tick < message { frame.sourceAnimationTick = animation }
        if tick >= message {
            frame.message = .stopped
            frame.messageElapsed = tick - message
            frame.black = Self.paletteFade(elapsed: tick - (message + 60), wait: 1, rising: true)
        }
        return frame
    }
}
