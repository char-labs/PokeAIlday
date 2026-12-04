import CoreGraphics
@testable import PetPresentation
import Testing

/// HGSS's trainer-battle transitions (pret/pokeheartgold e1d5a46, `ov119_0225F37C` by day and `ov119_0225F020` at night),
/// frame by frame. Spec 2026-12-04-local-trainer-battles.
struct HGSSTrainerEncounterTransitionTests {
    private let day = HGSSTrainerEncounterTransition(night: false), night = HGSSTrainerEncounterTransition(night: true)

    @Test func bothFlashLikeTheWildTransitionFirst() {
        for night in [false, true] {
            let wild = HGSSWildEncounterTransition(night: night), trainer = HGSSTrainerEncounterTransition(night: night)
            #expect((0..<24).map { trainer.frame(at: $0).brightness } == (0..<24).map { wild.frame(at: $0).brightness })
            #expect((0..<23).allSatisfy { trainer.frame(at: $0).balls.isEmpty && trainer.frame(at: $0).halves == nil })
        }
    }

    /// `ov01_021EFE80` −192 → 192 in eight steps; the upper ball rolls left (counter-clockwise), the lower one right.
    @Test func byDayTwoBallsRollAcrossInOppositeDirections() {
        let enter = day.frame(at: 24).balls
        #expect(enter.map(\.x) == [320, -64] && enter.map(\.y) == [64, 128])
        let middle = day.frame(at: 28).balls
        #expect(middle.map(\.x) == [128, 128])
        #expect(middle[0].degrees < -359 && middle[1].degrees > 359)
        #expect(day.frame(at: 32).balls.map(\.x) == [-64, 320])
        #expect(day.frame(at: 33).balls.isEmpty)
    }

    /// `ov01_021F0360`: window 0 shrinks to the top-left corner and window 1 to the bottom-right, eased over eight frames.
    @Test func byDayTheHalvesCloseIntoOppositeCorners() throws {
        let first = try #require(day.frame(at: 34).halves)
        #expect(first.top == CGRect(x: 0, y: 0, width: 255, height: 96) && first.bottom == CGRect(x: 0, y: 96, width: 255, height: 96))
        // Eased from 1 px a frame: slow at first.
        let second = try #require(day.frame(at: 35).halves)
        #expect(second.top.width == 251 && second.top.height == 94 && second.bottom.minX == 4 && second.bottom.minY == 98)
        let last = try #require(day.frame(at: 42).halves)
        #expect(last.top.width == 0 && last.top.height == 0 && last.bottom.minX == 255 && last.bottom.minY == 192)
        // The camera moves 500 of its 666.7 units in: four times as close.
        #expect(day.frame(at: 34).zoom == 1 && abs(day.frame(at: 42).zoom - 4) < 0.01)
    }

    @Test func atNightTheBallGrowsTurningThenSplitsTheField() throws {
        // Case 3 shows it at 41/4096; case 4 grows it to full size in ten steps, turning once.
        #expect(night.frame(at: 23).balls.map(\.scale) == [0x29 / 4096, 0x29 / 4096])
        let grown = night.frame(at: 34).balls
        // The eased scale stops just short of 1 (fx32 truncation in `ov01_021EFEC8`).
        #expect(grown.allSatisfy { $0.cell == 0 && $0.scale > 0.99 && $0.x == 128 && $0.y == 96 })
        #expect(grown[1].degrees < -359)
        // Split: the lower half (behind) and the upper half slide apart with the field's halves.
        let split = night.frame(at: 39)
        let halves = try #require(split.halves)
        let apart = Int(split.balls[0].x) - 128
        #expect(split.balls.map(\.cell) == [2, 1] && split.balls[1].x == CGFloat(128 - apart) && apart > 60)
        #expect(halves.shift == CGFloat(apart) && halves.top.width == CGFloat(255 - apart) && halves.bottom.minX == CGFloat(apart + 1))
        let last = try #require(night.frame(at: 42).halves)
        #expect(last.top.width <= 1 && last.bottom.width <= 1)
    }

    @Test func bothEndBlackOnTheSameFrame() {
        // Flash (21) + hand-off (3) + 18 effect frames + the window clean-up frame, at the original 30 fps.
        #expect(HGSSTrainerEncounterTransition.totalFrames == 43)
        for transition in [day, night] {
            let black = transition.frame(at: HGSSTrainerEncounterTransition.totalFrames)
            #expect(black.balls.isEmpty && black.halves?.top == .zero && black.halves?.bottom == .zero)
        }
        #expect(HGSSTrainerEncounterTransition.eased(from: 0, to: 255 << 12, velocity: 1 << 12, steps: 8, at: 8) == 255 << 12)
    }
}
