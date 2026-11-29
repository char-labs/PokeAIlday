import Foundation
import Testing
@testable import PetDomain

/// The accepter's app runs the same canonical battle (requester = player side) but reads it from its own side.
struct LinkBattleViewpointTests {
    private let context = LinkBattleContext(battleID: UUID(), requester: UUID(), accepter: UUID(), rule: .single, size: .three)
    private let tackle = 33, splash = 150

    private func pet(_ species: String, moves: [Int], level: Int = 30, hp: Int? = nil) throws -> GamePokemon {
        var pet = GamePokemon(species: species, level: level)
        var random = LocalBattleRandom(state: 1)
        pet.refreshLocalStats(random: &random)
        pet.ability = nil
        pet.moves = try moves.map { id in try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id }) }
        if let hp { pet.hp = hp }
        return pet
    }

    private func engine(_ requester: [GamePokemon], _ accepter: [GamePokemon], viewer: LinkBattleSide) -> LinkBattleEngine {
        LinkBattleEngine(context: context, requesterParty: requester, accepterParty: accepter, seed: 0xC0FFEE, viewer: viewer)
    }

    private func messages(_ steps: [LocalBattleStep]) -> [String] {
        steps.flatMap { [$0.message] + $0.hitSteps.map(\.message) }
    }

    /// Both apps run one turn; each names the other trainer's Pokémon "상대 …".
    private func oneTurn(viewer: LinkBattleSide, requester: [GamePokemon], accepter: [GamePokemon]) -> (LinkBattleEngine, [LocalBattleStep]) {
        var link = engine(requester, accepter, viewer: viewer)
        _ = link.apply(.move(slot: 0), from: .requester)
        return (link, link.apply(.move(slot: 0), from: .accepter) ?? [])
    }

    @Test func theAccepterReadsTheRequestersPokemonAsTheFoe() throws {
        try L10n.with(.korean) {
            let requester = [try pet("Bulbasaur", moves: [tackle]), try pet("Pikachu", moves: [tackle])]
            let accepter = [try pet("Charmander", moves: [tackle]), try pet("Squirtle", moves: [tackle])]
            let requesterLead = PokemonDisplayName.name(of: requester[0]), accepterLead = PokemonDisplayName.name(of: accepter[0])
            let mine = messages(oneTurn(viewer: .requester, requester: requester, accepter: accepter).1)
            let theirs = messages(oneTurn(viewer: .accepter, requester: requester, accepter: accepter).1)
            #expect(mine.contains { $0.contains("상대 \(accepterLead)의") })
            #expect(!mine.contains { $0.contains("상대 \(requesterLead)") })
            #expect(theirs.contains { $0.contains("상대 \(requesterLead)의") })
            #expect(!theirs.contains { $0.contains("상대 \(accepterLead)") })
            #expect(theirs.contains { $0.hasPrefix("\(accepterLead)의") })
        }
    }

    @Test func mirroringDoesNotChangeTheDigest() throws {
        let requester = [try pet("Bulbasaur", moves: [tackle]), try pet("Pikachu", moves: [tackle])]
        let accepter = [try pet("Charmander", moves: [tackle]), try pet("Squirtle", moves: [tackle])]
        var mine = engine(requester, accepter, viewer: .requester)
        var theirs = engine(requester, accepter, viewer: .accepter)
        #expect(mine.digest == theirs.digest)
        for turn in 0..<4 {
            let accepterAction: BattleLinkAction = turn == 1 ? .switchTo(accepter[1].id) : .move(slot: 0)
            for side in [LinkBattleSide.requester, .accepter] {
                let action = side == .requester ? BattleLinkAction.move(slot: 0) : accepterAction
                _ = mine.apply(action, from: side)
                _ = theirs.apply(action, from: side)
            }
            #expect(mine.digest == theirs.digest)
            #expect(mine.game.battle?.localRandomState == theirs.game.battle?.localRandomState)
        }
    }

    @Test func mirroredTwiceIsTheOriginalStep() throws {
        let player = try pet("Bulbasaur", moves: [tackle]), opponent = try pet("Charmander", moves: [tackle])
        let hit = LocalBattleStep(player: player, opponent: opponent, message: "", initialPlayerHP: 3, initialOpponentHP: 9, playerActs: false)
        let step = LocalBattleStep(
            player: player, opponent: opponent, message: "page", initialPlayerHP: 5, initialOpponentHP: 7, playerActs: true,
            statChange: .init(isPlayer: true, stat: "attack", amount: 1), faintedSideIsPlayer: false,
            initialPlayerSubstitute: true, initialOpponentSubstitute: false,
            pokemonTransition: .init(kind: .sendOut, isPlayer: true), hitSteps: [hit],
            confusion: .init(isPlayer: false, phase: .inflicted), weather: .init(kind: "hail", phase: .damage(isPlayer: true)),
            residual: .init(battleAnimationID: 33, isPlayer: false, order: .messageFirst))
        let mirrored = step.mirrored()
        #expect(mirrored.mirrored() == step)
        #expect(mirrored.id == step.id && mirrored.message == step.message)
        #expect(mirrored.player == opponent && mirrored.opponent == player)
        #expect(mirrored.initialPlayerHP == 7 && mirrored.initialOpponentHP == 5)
        #expect(mirrored.initialPlayerSubstitute == false && mirrored.initialOpponentSubstitute == true)
        #expect(!mirrored.playerActs && mirrored.faintedSideIsPlayer == true)
        #expect(mirrored.statChange?.isPlayer == false && mirrored.pokemonTransition?.isPlayer == false)
        #expect(mirrored.confusion?.isPlayer == true && mirrored.residual?.isPlayer == true)
        #expect(mirrored.weather?.phase == LocalBattleWeatherFeedback.Phase.damage(isPlayer: false))
        #expect(mirrored.hitSteps.first?.playerActs == true && mirrored.hitSteps.first?.initialPlayerHP == 9)
    }

    @Test func theAccepterSeesItsOwnPartyInOrder() throws {
        let requester = [try pet("Machamp", moves: [tackle], level: 60), try pet("Pikachu", moves: [tackle]), try pet("Geodude", moves: [tackle])]
        let accepter = [try pet("Pidgey", moves: [splash], level: 5, hp: 1), try pet("Rattata", moves: [splash]), try pet("Squirtle", moves: [splash])]
        var link = engine(requester, accepter, viewer: .accepter)
        #expect(engine(requester, accepter, viewer: .requester).viewerGame.pokemon.map(\.id) == requester.map(\.id))
        var shown = link.viewerGame
        #expect(shown.pokemon.map(\.id) == accepter.map(\.id) && shown.activeID == accepter[0].id)
        #expect(shown.battle?.wild.id == requester[0].id)
        #expect(shown.battle?.gym?.remainingOpponents.map(\.id) == [requester[1].id, requester[2].id])
        let digest = link.digest

        // The accepter's lead faints and it chooses its last Pokémon; its party keeps the original order.
        _ = link.apply(.move(slot: 0), from: .requester)
        let resolved = link.apply(.move(slot: 0), from: .accepter)
        let steps = try #require(resolved)
        #expect(steps.contains { $0.faintedSideIsPlayer == true && $0.player.id == accepter[0].id })
        shown = link.viewerGame
        #expect(shown.battle?.awaitsPlayerSwitch == true && shown.battle?.pendingOpponentSwitch == nil)
        let sendOut = L10n.with(.korean) { link.apply(.replacement(accepter[2].id), from: .accepter) } ?? []
        let squirtle = L10n.with(.korean) { PokemonDisplayName.name(of: accepter[2]) }
        #expect(sendOut.contains { $0.message == "\(squirtle), 나와라!" && $0.pokemonTransition?.isPlayer == true })
        shown = link.viewerGame
        #expect(shown.pokemon.map(\.id) == accepter.map(\.id) && shown.activeID == accepter[2].id)
        #expect(shown.pokemon.first?.hp == 0)
        #expect(link.digest != digest && link.game.pokemon.map(\.id) == requester.map(\.id))
    }

    /// msg_0197 990 "{name} withdrew {pokemon}!": each app names the other trainer when that trainer recalls,
    /// and keeps its own recall line for itself.
    @Test func theOtherTrainerWithdrawsByName() throws {
        try L10n.with(.korean) {
            let requester = [try pet("Bulbasaur", moves: [tackle]), try pet("Pikachu", moves: [tackle])]
            let accepter = [try pet("Charmander", moves: [tackle]), try pet("Squirtle", moves: [tackle])]
            let bulbasaur = PokemonDisplayName.name(of: requester[0]), charmander = PokemonDisplayName.name(of: accepter[0])
            func recalls(viewer: LinkBattleSide, opponentName: String) -> [String] {
                var link = LinkBattleEngine(context: context, requesterParty: requester, accepterParty: accepter,
                                            seed: 0xC0FFEE, viewer: viewer, opponentName: opponentName)
                _ = link.apply(.switchTo(requester[1].id), from: .requester)
                let steps = link.apply(.switchTo(accepter[1].id), from: .accepter) ?? []
                return steps.filter { $0.pokemonTransition?.kind == .recall }.map(\.message)
            }
            let gold = recalls(viewer: .requester, opponentName: "Lyra")
            #expect(gold.contains("Lyra은(는) \(charmander)를 불러들였다!"))
            #expect(gold.contains("잘했어! \(bulbasaur), 돌아와!"))
            let lyra = recalls(viewer: .accepter, opponentName: "Gold")
            #expect(lyra.contains("Gold은(는) \(bulbasaur)를 불러들였다!"))
            #expect(lyra.contains("잘했어! \(charmander), 돌아와!"))
        }
        #expect(L10n.t("{name|은/는} {pokemon|을/를} 불러들였다!", in: .english, ["name": "Lyra", "pokemon": "Charmander"])
                == "Lyra withdrew\nCharmander!")
    }

    /// msg_0197 974 "{name} sent out {pokemon}!": the other trainer's send-out names them after a switch (990, then 974)
    /// and after a faint, on both apps; this side's own send-out stays "{pokemon}, 나와라!".
    @Test func theOtherTrainerSendsOutByName() throws {
        try L10n.with(.korean) {
            let requester = [try pet("Bulbasaur", moves: [tackle]), try pet("Pikachu", moves: [tackle])]
            let accepter = [try pet("Charmander", moves: [tackle]), try pet("Squirtle", moves: [tackle])]
            let pikachu = PokemonDisplayName.name(of: requester[1]), squirtle = PokemonDisplayName.name(of: accepter[1])
            func sendOuts(_ link: inout LinkBattleEngine, _ requesterAction: BattleLinkAction, _ accepterAction: BattleLinkAction) -> [String] {
                _ = link.apply(requesterAction, from: .requester)
                let steps = link.apply(accepterAction, from: .accepter) ?? []
                return steps.filter { $0.pokemonTransition?.kind == .sendOut }.map(\.message)
            }
            // Both switch at the start of a turn.
            for (viewer, foe, mine, theirs) in [(LinkBattleSide.requester, "Lyra", pikachu, squirtle), (.accepter, "Gold", squirtle, pikachu)] {
                var link = LinkBattleEngine(context: context, requesterParty: requester, accepterParty: accepter,
                                            seed: 0xC0FFEE, viewer: viewer, opponentName: foe)
                let lines = sendOuts(&link, .switchTo(requester[1].id), .switchTo(accepter[1].id))
                #expect(lines.contains("\(foe)이(가) \(theirs)를 내보냈다!"))
                #expect(lines.contains("\(mine), 나와라!"))
            }
            // The foe's lead faints and it sends out its last Pokémon.
            let strong = [try pet("Mewtwo", moves: [tackle], level: 100)]
            let weak = [try pet("Caterpie", moves: [splash], level: 2, hp: 1), try pet("Weedle", moves: [splash], level: 2)]
            let weedle = PokemonDisplayName.name(of: weak[1])
            var gold = LinkBattleEngine(context: context, requesterParty: strong, accepterParty: weak,
                                        seed: 0xC0FFEE, viewer: .requester, opponentName: "Lyra")
            _ = sendOuts(&gold, .move(slot: 0), .move(slot: 0))
            #expect(gold.awaiting == [.accepter])
            #expect(L10n.with(.korean) { gold.apply(.replacement(weak[1].id), from: .accepter) }?.map(\.message).contains("Lyra이(가) \(weedle)를 내보냈다!") == true)
            // On the accepter's app the requester's replacement names Gold.
            var lyra = LinkBattleEngine(context: context, requesterParty: weak, accepterParty: strong,
                                        seed: 0xC0FFEE, viewer: .accepter, opponentName: "Gold")
            _ = sendOuts(&lyra, .move(slot: 0), .move(slot: 0))
            #expect(lyra.awaiting == [.requester])
            #expect(L10n.with(.korean) { lyra.apply(.replacement(weak[1].id), from: .requester) }?.map(\.message).contains("Gold이(가) \(weedle)를 내보냈다!") == true)
        }
    }
}
