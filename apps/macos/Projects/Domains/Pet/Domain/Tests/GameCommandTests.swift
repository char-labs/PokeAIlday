import Foundation
import Testing
@testable import PetDomain

/// Analytics values, DEBUG logs and server requests keep the command strings the app sent before commands were typed.
struct GameCommandTests {
    @Test func namesMatchTheFormerCommandStrings() {
        let id = UUID()
        let expected: [(GameCommand, String)] = [
            (.startBattle, "startBattle"), (.startGym(.boulder), "startGym"), (.switchGym(to: id), "switchGym"),
            (.forfeitGym, "forfeitGym"), (.runAway, "runAway"), (.strike(slot: 0), "strike"),
            (.capture(ball: .pokeBall), "capture"), (.purchase(.potion, quantity: 2), "purchase"),
            (.useItem(.potion, on: nil, moveSlot: nil), "useItem"), (.rest, "rest"), (.resumeEntry, "resumeEntry"),
            (.resumeFainted, "resumeFainted"), (.refreshLearning, "refreshLearning"), (.encounter, "encounter"),
            (.claimEncounterNotification, "claimEncounterNotification"),
            (.learnMove(moveID: 33, pokemonID: id, slot: 1), "learnMove"), (.chooseActive(id), "chooseActive"),
            (.release(id), "release"), (.acceptEvolution, "acceptEvolution"), (.cancelEvolution, "cancelEvolution"),
            (.takeControl, "takeControl"),
        ]
        for (command, name) in expected { #expect(command.name == name) }
    }

    @Test func serverFieldsMatchTheFormerArguments() {
        let id = UUID()
        #expect(GameCommand.strike(slot: 2).item == "2")
        #expect(GameCommand.strike(slot: nil).item == nil)
        #expect(GameCommand.startGym(.boulder).item == "boulder")
        #expect(GameCommand.capture(ball: .greatBall).item == InventoryItem.greatBall.rawValue)
        #expect(GameCommand.purchase(.potion, quantity: 3).item == "potion")
        let use = GameCommand.useItem(.ether, on: id, moveSlot: 1)
        #expect(use.item == "ether" && use.pokemonID == id && use.moveSlot == 1)
        let learn = GameCommand.learnMove(moveID: 33, pokemonID: id, slot: 2)
        #expect(learn.item == "33" && learn.pokemonID == id && learn.moveSlot == 2)
        #expect(GameCommand.switchGym(to: id).pokemonID == id)
        #expect(GameCommand.release(id).pokemonID == id && GameCommand.chooseActive(id).pokemonID == id)
        #expect(GameCommand.rest.item == nil && GameCommand.rest.pokemonID == nil && GameCommand.rest.moveSlot == nil)
    }
}
