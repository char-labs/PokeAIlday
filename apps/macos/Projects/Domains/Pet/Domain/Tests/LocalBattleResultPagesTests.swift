import Foundation
import Testing
@testable import PetDomain

struct LocalBattleResultPagesTests {
    private let player = GamePokemon(species: "Bulbasaur", level: 10)
    private let wild = GamePokemon(species: "Pidgey", level: 4)

    private func games(message: String, battleContinues: Bool = false) -> (TrainerGame, TrainerGame) {
        var before = TrainerGame()
        before.pokemon = [player]
        before.activeID = player.id
        before.battle = BattleState(wild: wild, log: "")
        var after = before
        if !battleContinues { after.battle = nil }
        after.message = message
        return (before, after)
    }

    private func turn(_ message: String) -> LocalBattleStep { .init(player: player, opponent: wild, message: message) }

    @Test func victoryAddsEachLineThenTheFadeOut() {
        let (before, after) = games(message: "A\nB")
        let steps = LocalBattleResultPages.appending(to: [turn("hit")], before: before, after: after,
                                                     publishesResultPages: true, capturing: false, ranFromOffer: false)
        #expect(steps.map(\.message) == ["hit", "A", "B", "B"])
        #expect(steps.map(\.fadesBattleOut) == [false, false, false, true])
    }

    @Test func aLineAlreadyShownIsNotRepeated() {
        let (before, after) = games(message: "A\nB")
        let steps = LocalBattleResultPages.appending(to: [turn("A")], before: before, after: after,
                                                     publishesResultPages: true, capturing: false, ranFromOffer: false)
        #expect(steps.map(\.message) == ["A", "B", "B"])
    }

    /// A trainer who switches keeps the whole turn log as the message while the opponent changes.
    @Test func aTwoLinePageIsNotRepeatedAfterTheOpponentSwitches() {
        var (before, after) = games(message: "earthquake\nname\nno effect", battleContinues: true)
        before.battle?.wild = GamePokemon(species: "Geodude", level: 4)
        after.battle?.wild = wild
        let steps = LocalBattleResultPages.appending(to: [turn("earthquake"), turn("name\nno effect")], before: before, after: after,
                                                     publishesResultPages: true, capturing: false, ranFromOffer: false)
        #expect(steps.map(\.message) == ["earthquake", "name\nno effect"])
    }

    @Test func captureKeepsTheWholeMessageOnOnePage() {
        let (before, after) = games(message: "A\nB")
        let steps = LocalBattleResultPages.appending(to: [turn("throw")], before: before, after: after,
                                                     publishesResultPages: true, capturing: true, ranFromOffer: false)
        #expect(steps.map(\.message) == ["throw", "A\nB", "A\nB"])
    }

    @Test func aDefeatStageAddsNothing() {
        let (before, after) = games(message: "A")
        let defeat = LocalBattleStep(player: player, opponent: wild, message: "lost", defeatStage: .blackout)
        let steps = LocalBattleResultPages.appending(to: [defeat], before: before, after: after,
                                                     publishesResultPages: true, capturing: false, ranFromOffer: false)
        #expect(steps.map(\.message) == ["lost"])
    }

    @Test func aContinuingBattleAddsNothing() {
        let (before, after) = games(message: "A", battleContinues: true)
        let steps = LocalBattleResultPages.appending(to: [turn("hit")], before: before, after: after,
                                                     publishesResultPages: true, capturing: false, ranFromOffer: false)
        #expect(steps.map(\.message) == ["hit"])
    }

    @Test func runningFromAnOfferEndsWithTheEscapeLineAndTheFade() {
        var before = TrainerGame()
        before.pokemon = [player]
        before.activeID = player.id
        before.pendingEncounter = WildEncounter(pokemon: wild, createdAt: Date())
        var after = before
        after.pendingEncounter = nil
        after.message = "run"
        let steps = LocalBattleResultPages.appending(to: [], before: before, after: after,
                                                     publishesResultPages: true, capturing: false, ranFromOffer: true)
        #expect(steps.map(\.message) == ["run", "run"])
        #expect(steps.map(\.opponent.id) == [wild.id, wild.id])
        #expect(steps.last?.fadesBattleOut == true)
    }
}
