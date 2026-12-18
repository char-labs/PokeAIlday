import PetDomain
import Foundation

/// The Red reward screen (spec 2026-12-18-starter-briefcase-redesign "레드 보상"): pick one of the other region's
/// three balls, confirm, and read where it went. Presentation only; the domain's `claimRedReward` does the work.
struct RedRewardState: Equatable {
    enum Phase: Equatable {
        case choosing
        /// "Take {pokemon}?" with 예 (0) / 아니요 (1).
        case confirming(Int)
        case result(RedRewardResult)
    }

    let region: StarterRegion
    private(set) var index = 0
    private(set) var phase: Phase = .choosing

    var candidate: StarterSelectionState.Candidate { StarterSelectionState.candidates(for: region)[index] }

    mutating func move(to index: Int) {
        guard phase == .choosing else { return }
        self.index = min(2, max(0, index))
    }
    mutating func ask() {
        guard phase == .choosing else { return }
        phase = .confirming(0)
    }
    mutating func moveAnswer(to answer: Int) {
        guard case .confirming = phase else { return }
        phase = .confirming(min(1, max(0, answer)))
    }
    mutating func cancelQuestion() {
        guard case .confirming = phase else { return }
        phase = .choosing
    }
    mutating func show(_ result: RedRewardResult) { phase = .result(result) }
}

/// What the player reads after answering 예. `failed` is a save that did not write: nothing was received.
enum RedRewardResult: Equatable {
    case received(species: String, claim: RedRewardClaim, boxName: String?)
    case failed

    /// Received into the party or a box: the reward is no longer pending.
    var tookReward: Bool {
        guard case .received(_, let claim, _) = self else { return false }
        switch claim {
        case .party, .box: return true
        case .noRoom, .refused: return false
        }
    }

    var message: String {
        switch self {
        case .failed:
            return L10n.t("저장하지 못해서 받지 않았어요.\n선물은 그대로 기다리고 있어요.")
        case .received(let species, let claim, let boxName):
            let name = PokemonDisplayName.name(for: species)
            switch claim {
            case .party:
                return L10n.t("{pokemon|을/를} 받았다!", ["pokemon": name])
            case .box:
                return L10n.t("{pokemon|을/를} 받았다!\n{box|으로/로} 전송되었다!", ["pokemon": name, "box": boxName ?? ""])
            case .noRoom:
                return L10n.t("파티와 PC 박스가 모두 가득 찼어요.\n자리를 비우면 다음에 받을 수 있어요.")
            case .refused:
                return L10n.t("지금은 선물을 받을 수 없어요.")
            }
        }
    }
}

/// When the reward screen takes the panel: a reward is pending, nothing else owns the panel (a battle, evolution, a
/// notice or a question) and the player has not chosen "나중에 받기" since the panel last opened.
struct RedRewardSession: Equatable {
    private(set) var deferred = false
    /// The screen stays up on its result after the claim clears the pending reward.
    private(set) var showing: StarterRegion?

    func region(pending: StarterRegion?, blocked: Bool) -> StarterRegion? {
        blocked ? nil : showing ?? (deferred ? nil : pending)
    }
    mutating func claiming(_ region: StarterRegion) { showing = region }
    /// "나중에 받기", or closing a result that left the reward waiting (no room, refused, not saved).
    mutating func later() { deferred = true; showing = nil }
    mutating func panelOpened() { deferred = false }
    /// A closed panel drops the result on screen; a reward still pending is offered on the next opening.
    mutating func panelClosed() { showing = nil }
}
