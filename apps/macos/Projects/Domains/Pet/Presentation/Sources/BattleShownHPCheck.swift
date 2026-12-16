import Foundation
import PetDomain

/// Spec 2026-12-16-battle-hp-display-mismatch-analytics: the player's HP the battle HUD last drew, so a hit page that
/// starts from another HP (the HUD jumping when the hit lands) can be reported once per opponent.
struct BattleShownHPCheck {
    enum Source: String { case entrance, idle, page }
    struct Shown: Equatable { var pokemonID: UUID; var hp: Int; var source: Source }
    struct Mismatch: Equatable { var shownHP: Int; var startHP: Int; var maxHP: Int; var source: Source }

    private var latest: (step: UUID?, shown: Shown)?
    /// What the HUD showed before the page in `latest` appeared; that page draws its own start HP.
    private var beforeLatestStep: Shown?
    private var reportedOpponents: Set<UUID> = []

    mutating func note(_ frame: BattleAnimationFrame, step: UUID?, source: Source) {
        guard frame.playerHUDX == 0 else { return }
        let pet = frame.playerHUDPokemon ?? frame.player
        let shown = Shown(pokemonID: pet.id, hp: pet.hp, source: source)
        if let latest, latest.step != step { beforeLatestStep = latest.shown }
        latest = (step, shown)
    }

    /// A mismatch at the hit page `step`, at most once per opponent.
    mutating func takeMismatch(at step: LocalBattleStep) -> Mismatch? {
        let page = step.hitSteps.first ?? step
        guard let start = page.initialPlayerHP, step.experienceAward == nil, step.defeatStage == nil,
              !reportedOpponents.contains(page.opponent.id) else { return nil }
        let shown = latest?.step == step.id ? beforeLatestStep : latest?.shown
        guard let shown, shown.pokemonID == page.player.id, shown.hp != start else { return nil }
        reportedOpponents.insert(page.opponent.id)
        return Mismatch(shownHP: shown.hp, startHP: start, maxHP: page.player.maxHP, source: shown.source)
    }
}
