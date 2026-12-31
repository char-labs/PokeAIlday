/// The pages a local battle command adds after its turn steps: the result lines (one per line of the game message,
/// or the whole message after a capture), then the page that fades the battle out.
public enum LocalBattleResultPages {
    /// `steps` plus the result pages for the change from `before` to `after`. Nothing is added while the battle
    /// goes on against the same opponent, or when a defeat stage already ends the queue. `ranFromOffer` is a run
    /// from a wild Pokémon not fought yet: it ends like a run in battle, with the escape line and the fade.
    public static func appending(to steps: [LocalBattleStep], before: TrainerGame, after: TrainerGame,
                                 publishesResultPages: Bool, capturing: Bool, ranFromOffer: Bool) -> [LocalBattleStep] {
        var steps = steps
        if let player = after.active, let oldOpponent = before.battle?.wild,
           (after.battle == nil || after.battle?.wild.id != oldOpponent.id),
           publishesResultPages, !steps.contains(where: { $0.defeatStage != nil }) {
            let opponent = steps.last?.opponent ?? oldOpponent
            let resultPlayer = steps.last?.player ?? player
            // The message can be the whole turn log, whose two-line pages arrive here as separate lines.
            let shown = Set(steps.flatMap { [$0.message] + $0.message.split(separator: "\n").map(String.init) })
            for page in (capturing ? [after.message] : after.message.split(separator: "\n").map(String.init)) where !shown.contains(page) {
                steps.append(.init(player: resultPlayer, opponent: opponent,
                                   message: String(page), gymID: before.battle?.gym?.gymId))
            }
        }
        if before.battle != nil || ranFromOffer, after.battle == nil,
           !steps.contains(where: { $0.defeatStage != nil }),
           let player = steps.last?.player ?? before.active,
           let opponent = steps.last?.opponent ?? before.battle?.wild ?? before.pendingEncounter?.pokemon {
            if steps.isEmpty {
                steps.append(.init(player: player, opponent: opponent, message: after.message, gymID: before.battle?.gym?.gymId))
            }
            steps.append(.init(player: player, opponent: opponent, message: steps.last?.message ?? after.message,
                               gymID: before.battle?.gym?.gymId,
                               opponentCaptured: steps.contains { $0.capture?.result.success == true }, fadesBattleOut: true,
                               trainerAppearance: steps.last?.trainerAppearance.map { $0 == .fieldDialogue ? .fieldDialogue : .standing }))
        }
        return steps
    }
}
