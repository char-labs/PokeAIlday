import Observation
import PetDomain
import SwiftUI

/// Battle frames that change every tick (30-60 Hz). They live outside `PetView`'s state: a new frame redraws only
/// the `BattleFrameReader`s, and the whole game view re-evaluates only when a frame starts or ends. Re-evaluating
/// the generic `PetView` each tick cost about half of the main thread during move playback (2026-12-15 profile).
@MainActor @Observable final class BattleFrameFeed {
    /// Which frames exist. Changes only when one starts or ends, so `PetView` may read it.
    struct Live: Equatable {
        var entrance = false, remote = false, gymLeader = false
    }
    typealias GymCutIn = (frame: HGSSGymCutInTimeline.Frame, gymId: String, leaderName: String)

    /// Bumped by every frame change; only `BattleFrameReader` reads it.
    private(set) var revision = 0
    private(set) var live = Live()

    @ObservationIgnored var local: BattleAnimationFrame? { didSet { changed() } }
    @ObservationIgnored var entrance: BattleAnimationFrame? { didSet { changed() } }
    @ObservationIgnored var remote: BattleAnimationFrame? { didSet { changed() } }
    @ObservationIgnored var gymLeader: GymLeaderFrame? { didSet { changed() } }
    @ObservationIgnored var gymCutIn: GymCutIn? { didSet { changed() } }
    /// The player's HP the HUD last drew; noted while drawing, so it never redraws anything.
    @ObservationIgnored var shownHP = BattleShownHPCheck()

    private func changed() {
        revision &+= 1
        let now = Live(entrance: entrance != nil, remote: remote != nil, gymLeader: gymLeader != nil)
        if now != live { live = now }
    }
}

/// Redraws only its content when a battle frame changes, not the view that built it.
/// Keep the content to concrete views (the scene, an overlay colour) so a tick resolves no generic view types.
struct BattleFrameReader<Content: View>: View {
    let feed: BattleFrameFeed
    @ViewBuilder let content: () -> Content

    var body: some View {
        let _ = feed.revision
        content()
    }
}
