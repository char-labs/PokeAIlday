import SwiftUI

/// HGSS's trainer-battle transition (pret/pokeheartgold e1d5a46, encounter effect 6 by day and 7 at night: `ov01_021F0D20`
/// adds 6 for a trainer; `ov119_0225F37C` and `ov119_0225F020` play them). Both open with the wild transition's two flashes
/// (`ov01_021EFCF8(1, ±16, −16, …, 2)`); the effect task sees them end two frames later, as the wild one does.
/// - Day: two 64 × 64 Poké Balls roll across, the upper one right to left at y 64 and the lower one left to right at y 128
///   (`ov01_021EFE80`: −192 → 192 in eight steps, two turns by `ov01_021EFE44`). Then window 0 closes the upper half
///   towards the top-left corner and window 1 the lower half towards the bottom-right (`ov01_021F02C4`, `ov01_021F0360`:
///   0 → 255 across and 0 → 96 down, eased from 1 px a frame over eight frames by `ov01_021EFEC8`/`ov01_021EFF28`).
/// - Night: a 128 × 128 Poké Ball grows at the centre from 41/4096 to full size in ten frames, turning once, then its
///   halves and the field's halves slide apart (`ov01_021F0050`: BG scroll by line in `ov01_021F01D0`, windows in
///   `ov01_021F010C`; 0 → 255 eased from 10 px a frame over six frames).
/// During the windows the camera moves 500 units in from the field distance (eased from 10 a frame). The app's field is
/// flat, so the camera becomes a zoom around the screen centre (app choice). Outside the windows the screen is black.
struct HGSSTrainerEncounterTransition: Equatable {
    typealias Frame = HGSSWildEncounterTransition.Frame

    let night: Bool

    private static let flashEnd = HGSSWildEncounterTransition.flash.count
    /// Case 3 sets the balls up two frames after the flash; case 4 moves them from the next frame.
    private static let ballsStart = flashEnd + 3
    private static let rollSteps = 8, growSteps = 10
    /// Day case 5 starts the windows after the last roll step; they and the camera step from the frame after.
    private static let dayWindowsStart = ballsStart + rollSteps + 2, dayWindowSteps = 8
    /// Night case 5 splits the ball after the last growth step; the halves move from the frame after.
    private static let splitStart = ballsStart + growSteps + 1, nightWindowSteps = 6
    /// Field camera type 0 distance (`ov01_02206478`, 0x29AEC1).
    private static let cameraDistance = 0x29AEC1

    /// Both take their last window step on the same frame; on the next the window task clears its windows and the
    /// screen is black (`ov01_021F03F8`, `ov01_021F0174`).
    static let totalFrames = dayWindowsStart + dayWindowSteps + 1

    /// `ov01_021EFEC8` set-up and `ov01_021EFF28` step in fx32: start + v·t + a·t²/2 with a = 2(end − start − v·n)/n².
    static func eased(from start: Int, to end: Int, velocity: Int, steps: Int, at step: Int) -> Int {
        let t = min(max(0, step), steps)
        let acceleration = (end - start - velocity * steps) * 2 / (steps * steps)
        return start + velocity * t + acceleration * t * t / 2
    }

    private static func fx(_ value: Int) -> CGFloat { CGFloat(value) / 4096 }
    /// DS rotation units (65536 a turn, counter-clockwise on screen) as clockwise degrees.
    private static func degrees(_ units: Int) -> Double { -Double(units) * 360 / 65536 }

    private static func zoom(steps: Int, at step: Int) -> CGFloat {
        let distance = eased(from: cameraDistance, to: cameraDistance - 500 << 12, velocity: -10 << 12, steps: steps, at: step)
        return CGFloat(cameraDistance) / CGFloat(distance)
    }

    func frame(at tick: Int) -> Frame {
        let flash = HGSSWildEncounterTransition.flash
        var frame = Frame(brightness: tick < flash.count ? flash[max(0, tick)] * (night ? -1 : 1) : 0, bars: [])
        guard tick < Self.totalFrames else {
            frame.halves = .init(top: .zero, bottom: .zero)
            return frame
        }
        night ? nightFrame(at: tick, into: &frame) : dayFrame(at: tick, into: &frame)
        return frame
    }

    private func dayFrame(at tick: Int, into frame: inout Frame) {
        let roll = tick - Self.ballsStart
        if (0...Self.rollSteps).contains(roll) {
            let position = -192 + 384 * roll / Self.rollSteps, turn = 0x1FFFE * roll / Self.rollSteps
            frame.balls = [.init(night: false, cell: 0, x: CGFloat(128 - position), y: 64, degrees: Self.degrees(turn)),
                           .init(night: false, cell: 0, x: CGFloat(128 + position), y: 128, degrees: Self.degrees(-turn))]
        }
        let step = tick - Self.dayWindowsStart
        guard step >= 0 else { return }
        let across = Self.eased(from: 0, to: 255 << 12, velocity: 1 << 12, steps: Self.dayWindowSteps, at: step) >> 12
        let down = Self.eased(from: 0, to: 96 << 12, velocity: 1 << 12, steps: Self.dayWindowSteps, at: step) >> 12
        let width = CGFloat(255 - across), height = CGFloat(96 - down)
        frame.halves = .init(top: CGRect(x: 0, y: 0, width: width, height: height),
                             bottom: CGRect(x: CGFloat(across), y: CGFloat(96 + down), width: width, height: height))
        frame.zoom = Self.zoom(steps: Self.dayWindowSteps, at: step)
    }

    private func nightFrame(at tick: Int, into frame: inout Frame) {
        // Case 3 shows both balls unturned at the first scale; case 4 steps scale and turn, the back ball 0x100 behind.
        let grow = tick - Self.ballsStart
        if (-1...Self.growSteps).contains(grow) {
            let scale = Self.fx(Self.eased(from: 0x29, to: 1 << 12, velocity: 2, steps: Self.growSteps, at: grow))
            let turn = 0xFFFF * max(0, grow) / Self.growSteps, back = grow < 0 ? 0 : turn - 0x100
            frame.balls = [.init(night: true, cell: 0, x: 128, y: 96, scale: scale, degrees: Self.degrees(back)),
                           .init(night: true, cell: 0, x: 128, y: 96, scale: scale, degrees: Self.degrees(turn))]
        }
        let step = tick - Self.splitStart - 1
        guard step >= -1 else { return }
        let apart = Self.eased(from: 0, to: 255 << 12, velocity: 10 << 12, steps: Self.nightWindowSteps, at: step) >> 12
        frame.balls = [.init(night: true, cell: 2, x: CGFloat(128 + apart), y: 96), .init(night: true, cell: 1, x: CGFloat(128 - apart), y: 96)]
        frame.halves = .init(top: CGRect(x: 0, y: 0, width: 255 - apart, height: 96),
                             bottom: CGRect(x: apart + 1, y: 96, width: 255 - apart, height: 96), shift: CGFloat(apart))
        frame.zoom = step < 0 ? 1 : Self.zoom(steps: Self.nightWindowSteps, at: step)
    }
}
