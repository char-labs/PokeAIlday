import Foundation

/// What the local battle screen is playing for the first dialogue page. `PetView` keeps one; the page's
/// timeline draws `frame`, and `isBusy` holds commands and dialogue advance until it ends.
struct LocalBattlePlayback {
    var frame: BattleAnimationFrame?
    var isBusy = false
    /// The page the frames belong to, and the page whose playback finished.
    private(set) var stepID: UUID?
    private(set) var completedStepID: UUID?

    /// Drops what is on screen; the page ids stay so a finished page keeps its text.
    mutating func clear() { frame = nil; isBusy = false }

    mutating func begin(_ id: UUID) { completedStepID = nil; stepID = id }

    mutating func complete(_ id: UUID) { completedStepID = id }

    /// The frame, only while it belongs to page `id`: an earlier page's last frame never shows over a new one.
    func frame(for id: UUID?) -> BattleAnimationFrame? { stepID == id ? frame : nil }
}
