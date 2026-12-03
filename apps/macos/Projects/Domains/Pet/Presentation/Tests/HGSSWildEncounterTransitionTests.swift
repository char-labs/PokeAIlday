import CoreGraphics
@testable import PetPresentation
import Testing

/// HGSS's tall-grass wild-battle transition (pret/pokeheartgold e1d5a46, `ov120_0225FA74`), frame by frame.
struct HGSSWildEncounterTransitionTests {
    @Test func flashesTwiceWhiteByDayAndBlackAtNight() {
        let day = HGSSWildEncounterTransition(night: false), night = HGSSWildEncounterTransition(night: true)
        let dayFlash = (0..<24).map { day.frame(at: $0).brightness }
        // 0 → 16 in three steps and back, twice (`ov01_021EFD3C`).
        #expect(dayFlash == [0, 0, 0, 5, 10, 16, 16, 16, 11, 6, 0, 0, 0, 5, 10, 16, 16, 16, 11, 6, 0, 0, 0, 0])
        #expect((0..<24).map { night.frame(at: $0).brightness } == dayFlash.map { -$0 })
        // No bars while the screen flashes.
        #expect((0..<24).allSatisfy { day.frame(at: $0).bars.isEmpty })
    }

    @Test func barsGrowFromTheCornerPairsUntilTheScreenIsBlack() throws {
        let day = HGSSWildEncounterTransition(night: false)
        // The first pair: cell 0 (top left) and its partner 47 (bottom right), 8 px wide one frame after they start.
        let first = day.frame(at: 25).bars
        #expect(first == [CGRect(x: 12, y: 0, width: 8, height: 32), CGRect(x: 236, y: 160, width: 8, height: 32)])
        // At night the order starts at cell 7 (top right).
        #expect(HGSSWildEncounterTransition(night: true).frame(at: 25).bars.first == CGRect(x: 236, y: 0, width: 8, height: 32))
        // A bar is full width after four frames.
        #expect(day.frame(at: 28).bars.first == CGRect(x: 0, y: 0, width: 32, height: 32))
        // The last frame covers all 48 cells of the 256 × 192 screen at full width; the frame before does not.
        let last = day.frame(at: HGSSWildEncounterTransition.totalFrames).bars
        #expect(last.count == 48 && last.allSatisfy { $0.width == 32 })
        #expect(Set(last.map { [Int($0.minX), Int($0.minY)] }).count == 48)
        #expect(day.frame(at: HGSSWildEncounterTransition.totalFrames - 1).bars.contains { $0.width < 32 })
        // Flash (21) + hand-off (3) + 24 pairs + 4 grow frames, at the original 30 fps: 1.7 seconds.
        #expect(HGSSWildEncounterTransition.totalFrames == 51)
        #expect(HGSSWildEncounterTransition.frameNanoseconds == 33_333_333)
    }

    @Test func nightFollowsTheHeartGoldClock() {
        #expect((0..<24).filter(HGSSWildEncounterTransition.isNight) == [0, 1, 2, 3, 20, 21, 22, 23])
    }
}
