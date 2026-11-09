import PetDomain

struct LocalBattleExitTimeline {
    var reducedMotion = false
    var duration: Int { reducedMotion ? 1 : 24 }
    func frame(step: LocalBattleStep, at tick: Int) -> BattleAnimationFrame {
        var frame = LocalBattleIdlePresentation.frame(player: step.player, opponent: step.opponent)
        frame.message = step.message
        if step.opponentCaptured { frame.opponentOpacity = 0 }
        frame.battleExitOpacity = min(1, max(0, Double(tick) / Double(duration)))
        return frame
    }
}
