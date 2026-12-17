import SwiftUI

/// The 펫 page stage's pet (spec 2026-12-17-pet-menu-discoverability item 4). Pinned, it stands still in the middle;
/// unpinned, it walks the stage back and forth and now and then hops, with the desktop walk's numbers scaled to the
/// stage: 30 pt a second (`PetRoam.speed`), a hop every 8–20 s (`FloatingPetPanel.hopInterval`) 28 pt high taking
/// 0.08 s to crouch and 0.4 s in the air (`DockJump`). Those live in the window module, so they are repeated here.
struct PetStageWalk: View {
    let walks: Bool
    /// Stage points per desktop point.
    let fit: CGFloat
    /// The free width the figure can move across, in stage points.
    let range: CGFloat
    let figure: (Bool?, PetJump?) -> AnyView

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var jump: PetJump?

    static let speed: CGFloat = 30
    static let hopInterval: ClosedRange<Double> = 8...20
    static let hopHeight: CGFloat = 28
    static let crouch: TimeInterval = 0.08
    static let air: TimeInterval = 0.4

    var body: some View {
        let moving = walks && !reduceMotion && range > 0
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { context in
            let step = moving ? Self.position(at: context.date.timeIntervalSince(start), range: range, speed: Self.speed * fit)
                : (x: 0, right: nil)
            figure(step.right, jump)
                .offset(x: step.x, y: -Self.lift(jump, at: context.date) * fit)
        }
        .task(id: moving) {
            jump = nil
            start = Date()
            while moving, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: Self.hopInterval)))
                guard !Task.isCancelled else { return }
                jump = PetJump(start: Date(), crouch: Self.crouch, air: Self.air)
            }
        }
    }

    /// Back and forth across `range`, centred on the stage: right first from the middle, turning at each end.
    static func position(at elapsed: TimeInterval, range: CGFloat, speed: CGFloat) -> (x: CGFloat, right: Bool?) {
        guard range > 0, speed > 0 else { return (0, nil) }
        let leg = Double(range / speed)
        let phase = (elapsed + leg / 2).truncatingRemainder(dividingBy: 2 * leg)
        let right = phase < leg
        let travelled = CGFloat(right ? phase : 2 * leg - phase) * speed
        return (travelled - range / 2, right)
    }

    /// Height above the floor through a hop: a parabola over the air time after the crouch.
    static func lift(_ jump: PetJump?, at date: Date) -> CGFloat {
        guard let jump else { return 0 }
        let t = (date.timeIntervalSince(jump.start) - jump.crouch) / jump.air
        guard t > 0, t < 1 else { return 0 }
        return hopHeight * 4 * CGFloat(t * (1 - t))
    }
}
