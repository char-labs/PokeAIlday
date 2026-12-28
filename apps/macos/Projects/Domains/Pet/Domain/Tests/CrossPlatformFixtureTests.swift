import Foundation
import Testing
@testable import PetDomain

/// The Windows app trades and battles with this app over the same wire (spec 2026-12-14-windows-trade-and-link-battle).
/// These fixtures are what this app writes and accepts; the Windows tests read the same files. A change here that
/// alters them breaks the Windows app too: run with `POKEAILDAY_WRITE_FIXTURES=1` to write them again, then make the
/// Windows tests pass.
struct CrossPlatformFixtureTests {
    private static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // Domain
        .deletingLastPathComponent() // Pet
        .deletingLastPathComponent() // Domains
        .deletingLastPathComponent() // Projects
        .deletingLastPathComponent() // macos
        .deletingLastPathComponent() // apps
        .appendingPathComponent("windows/data/fixtures")

    private func check(_ name: String, _ value: some Encodable) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        let url = Self.folder.appendingPathComponent(name)
        if ProcessInfo.processInfo.environment["POKEAILDAY_WRITE_FIXTURES"] != nil {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try data.write(to: url)
        }
        #expect(try Data(contentsOf: url) == data, "\(name) differs from what this app writes")
    }

    private static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))! }

    /// Pokémon as the game makes them: stats rolled from a seed, then a few things a save can carry.
    static func samples() -> [GamePokemon] {
        let rows: [(String, Int, UInt64)] = [("Bulbasaur", 5, 1), ("Pikachu", 22, 2), ("Gyarados", 41, 3),
                                             ("Kadabra", 30, 4), ("Mewtwo", 70, 5), ("Ditto", 12, 6)]
        return rows.enumerated().map { index, row in
            var pet = GamePokemon(species: row.0, level: row.1, id: id(index + 1))
            var random = LocalBattleRandom(state: row.2)
            pet.refreshLocalStats(random: &random)
            switch index {
            case 1: pet.nickname = "피카"; pet.heldItem = InventoryItem.oranBerry.heldID; pet.status = .paralysis
            case 2: pet.hp = max(1, pet.hp / 2); pet.captureBall = .ultraBall
            case 4: pet.captureBall = .masterBall
            default: break
            }
            return pet
        }
    }

    @Test func gamePokemon() throws {
        try check("game-pokemon.json", Self.samples())
    }

    /// What `PokemonLegality.verified` keeps of each sample (nil when refused).
    @Test func legality() throws {
        try check("legality.json", Self.samples().map { PokemonLegality.verified($0) })
    }

    private struct LegalityCase: Encodable {
        let name: String
        let pokemon: GamePokemon
        let verified: GamePokemon?
    }

    /// One sample with its JSON changed as a forger would, and what `PokemonLegality.verified` makes of it.
    private func edited(_ pet: GamePokemon, _ change: (inout [String: Any]) throws -> Void) throws -> GamePokemon {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(pet)) as? [String: Any])
        try change(&json)
        return try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func move(_ id: Int, ppUps: Int = 0) throws -> [String: Any] {
        var move = try #require(LocalMoveCatalog.data.moves.first { $0.moveId == id })
        move.applyLocalSupport()
        for _ in 0..<ppUps { _ = move.applyPPUp() }
        return try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(move)) as? [String: Any])
    }

    private func setMove(_ json: inout [String: Any], _ index: Int, _ value: [String: Any]) {
        var moves = json["moves"] as? [[String: Any]] ?? []
        if index < moves.count { moves[index] = value } else { moves.append(value) }
        json["moves"] = moves
    }

    /// Forged and unusual Pokémon: the Windows app must keep and refuse exactly what this app does.
    @Test func legalityCases() throws {
        let s = Self.samples()
        let (bulbasaur, pikachu, gyarados, mewtwo) = (s[0], s[1], s[2], s[4])
        var charmeleon = GamePokemon(species: "Charmeleon", level: 20, id: Self.id(11))
        var random = LocalBattleRandom(state: 11)
        charmeleon.refreshLocalStats(random: &random)
        let lineage = PokemonLegality.lineage(of: 5)
        let withEarlier = PokemonLegality.levelUpMoves(lineage: lineage, level: 20)
        let earlier = try #require(withEarlier.subtracting(PokemonLegality.levelUpMoves(lineage: [5], level: 20)).min())
        let later = try #require(PokemonLegality.levelUpMoves(lineage: [4, 5, 6], level: 100)
            .subtracting(withEarlier).subtracting(PokemonLegality.machineMoves(lineage: lineage)).min())
        let machine = try #require(PokemonLegality.machineMoves(lineage: lineage).subtracting(withEarlier).min())
        let everyMachine = Set(InventoryItem.allCases.filter { MachineLearning.move($0) != nil }.compactMap(\.technicalMachineMoveID))
        let incompatible = try #require(everyMachine.subtracting(PokemonLegality.machineMoves(lineage: lineage))
            .subtracting(PokemonLegality.levelUpMoves(lineage: lineage, level: 100)).min())

        let rows: [(String, GamePokemon)] = try [
            ("hp over the maximum", edited(pikachu) { $0["hp"] = 999 }),
            ("an IV of 32", edited(pikachu) { var st = $0["serverStats"] as! [String: Any]; st["ivs"] = [32, 0, 0, 0, 0, 0]; $0["serverStats"] = st }),
            ("claimed stats are recomputed", edited(gyarados) { var st = $0["serverStats"] as! [String: Any]; st["values"] = [999, 999, 999, 999, 999, 999]; st["captureRate"] = 255; $0["serverStats"] = st }),
            ("an unknown nature", edited(gyarados) { var st = $0["serverStats"] as! [String: Any]; st["nature"] = "grumpy"; $0["serverStats"] = st }),
            ("an ability of another species", edited(gyarados) { var a = $0["ability"] as! [String: Any]; a["abilityId"] = 9; a["displayName"] = "x"; $0["ability"] = a }),
            ("legal effort values change the stats", edited(mewtwo) { $0["effortValues"] = [252, 252, 4, 0, 0, 0] }),
            ("effort values over 510", edited(mewtwo) { $0["effortValues"] = [255, 255, 1, 0, 0, 0] }),
            ("an eleven-character nickname", edited(bulbasaur) { $0["nickname"] = "가나다라마바사아자차카" }),
            ("a ten-character nickname", edited(bulbasaur) { $0["nickname"] = "가나다라마바사아자차" }),
            ("an unknown held item", edited(bulbasaur) { $0["heldItem"] = "fake-item" }),
            ("four PP Ups", edited(pikachu) { var m = try move(86, ppUps: 3); m["ppUps"] = 4; setMove(&$0, 0, m) }),
            ("three PP Ups", edited(pikachu) { var m = try move(86, ppUps: 3); m["pp"] = 7; setMove(&$0, 0, m) }),
            ("PP over the maximum", edited(pikachu) { var m = try move(86); m["pp"] = 21; setMove(&$0, 0, m) }),
            ("a wrong maximum PP", edited(pikachu) { var m = try move(86); m["maxPP"] = 25; setMove(&$0, 0, m) }),
            ("a claimed move definition is rebuilt", edited(pikachu) { var m = try move(86); m["power"] = 250; m["type"] = "dragon"; m["displayName"] = "x"; setMove(&$0, 0, m) }),
            ("a move found by its name only", edited(pikachu) { var m = try move(98); m["moveId"] = nil; setMove(&$0, 1, m) }),
            ("the same move twice", edited(pikachu) { setMove(&$0, 1, try move(86)) }),
            ("no moves", edited(pikachu) { $0["moves"] = [[String: Any]]() }),
            ("five moves", edited(pikachu) { setMove(&$0, 4, try move(84)) }),
            ("Volt Tackle at Lv. 22", edited(pikachu) { setMove(&$0, 0, try move(344)) }),
            ("Volt Tackle on another species", edited(gyarados) { setMove(&$0, 0, try move(344)) }),
            ("an earlier stage's level-up move", edited(charmeleon) { setMove(&$0, 0, try move(earlier)) }),
            ("a later level-up move", edited(charmeleon) { setMove(&$0, 0, try move(later)) }),
            ("a compatible machine move", edited(charmeleon) { setMove(&$0, 0, try move(machine)) }),
            ("an incompatible machine move", edited(charmeleon) { setMove(&$0, 0, try move(incompatible)) }),
            ("a pending move with a PP Up", edited(charmeleon) { var l = $0["learning"] as! [String: Any]; l["pending"] = [try move(earlier, ppUps: 1)]; $0["learning"] = l }),
            ("a pending move of a later level", edited(charmeleon) { var l = $0["learning"] as! [String: Any]; l["pending"] = [try move(later)]; $0["learning"] = l }),
            ("learning for another species", edited(charmeleon) { var l = $0["learning"] as! [String: Any]; l["species"] = 25; $0["learning"] = l }),
            ("level 101", edited(pikachu) { var p = $0["progression"] as! [String: Any]; var f = p["profile"] as! [String: Any]; f["level"] = 101; f["experience"] = 10_100; p["profile"] = f; $0["progression"] = p }),
            ("a level above its experience", edited(pikachu) { var p = $0["progression"] as! [String: Any]; var f = p["profile"] as! [String: Any]; f["experience"] = 1_000; p["profile"] = f; $0["progression"] = p }),
            ("an unknown species", edited(pikachu) { var p = $0["progression"] as! [String: Any]; var f = p["profile"] as! [String: Any]; f["speciesName"] = "Pichu"; p["profile"] = f; $0["progression"] = p }),
            ("behind a substitute", edited(pikachu) { $0["battleSubstitute"] = true }),
            ("battle-only looks are dropped", edited(pikachu) { $0["battleTypes"] = ["dragon"]; $0["battleSpeciesName"] = "Dragonite" }),
            ("no stored stats: drawn from its ID", edited(bulbasaur) { $0["serverStats"] = nil; $0["ability"] = nil }),
            ("no stored stats and fainted", edited(bulbasaur) { $0["serverStats"] = nil; $0["ability"] = nil; $0["hp"] = 0 }),
            ("no stored stats and no learning", edited(bulbasaur) { $0["serverStats"] = nil; $0["learning"] = nil }),
            ("shiny with a ball and a status", edited(gyarados) { $0["shiny"] = true; $0["status"] = "burn" }),
        ]
        try check("legality-cases.json", rows.map { LegalityCase(name: $0.0, pokemon: $0.1, verified: PokemonLegality.verified($0.1)) })
    }

    @Test func tradeMessages() throws {
        let trainer = try JSONDecoder().decode(TradeTrainer.self, from: Data(
            #"{"id":"00000000-0000-4000-8000-000000000101","name":"Gold","appearance":"male"}"#.utf8))
        let pet = Self.samples()[1]
        let messages: [TradeMessage] = [
            .request(trainer, session: Self.id(201), previewsFocus: true, acceptsVoltTackle: true),
            .request(trainer, session: Self.id(202)),
            .accept(trainer, previewsFocus: true, acceptsVoltTackle: true),
            .decline,
            .focus(dexNumber: 25), .focus(dexNumber: nil),
            .offer(pet, revision: Self.id(203)),
            .confirmOffers(mine: Self.id(203), theirs: Self.id(204)),
            .committed, .unsettled(Self.id(201)), .outcome(Self.id(201), saved: true), .cancel, .offerRefused,
        ]
        try check("trade-messages.json", messages)
    }

    private struct LinkTurn: Encodable {
        let choices: [LinkChoice]
        let digest: String
        let snapshot: String
    }

    private struct LinkChoice: Encodable {
        let side: LinkBattleSide
        let action: BattleLinkAction
    }

    private struct LinkCase: Encodable {
        let name: String
        let seed: UInt64
        let context: LinkBattleContext
        let requester: [GamePokemon]
        let accepter: [GamePokemon]
        /// The parties as saved, before `LinkBattleParty.prepared` healed (and for flat, lowered) them.
        let requesterRaw: [GamePokemon]
        let accepterRaw: [GamePokemon]
        let start: LinkTurn
        let turns: [LinkTurn]
        let outcome: LinkBattleOutcome?
    }

    private static func linkParty(_ rows: [(String, Int)], seed: UInt64, rule: LinkBattleRule, first: Int) -> (raw: [GamePokemon], prepared: [GamePokemon]) {
        var random = LocalBattleRandom(state: seed)
        let raw = rows.enumerated().map { index, row -> GamePokemon in
            var pet = GamePokemon(species: row.0, level: row.1, id: id(first + index))
            pet.refreshLocalStats(random: &random)
            // A saved party is worn: half HP, a status and spent PP, so preparing has something to heal.
            pet.hp = max(1, pet.hp / 2)
            if index == 0 { pet.status = .poison }
            if !pet.moves.isEmpty { pet.moves[0].pp = 0 }
            return pet
        }
        return (raw, LinkBattleParty.prepared(raw, rule: rule) ?? [])
    }

    /// Plays a whole nearby battle with fixed choices: a replacement takes the first Pokémon that can fight,
    /// every fourth turn a side switches when it can, otherwise it uses the first usable move from a slot that
    /// moves on each turn.
    private func linkCase(_ name: String, seed: UInt64, rule: LinkBattleRule, size: LinkBattleSize,
                          _ requesterRows: [(String, Int)], _ accepterRows: [(String, Int)]) -> LinkCase {
        let context = LinkBattleContext(battleID: Self.id(401), requester: Self.id(402), accepter: Self.id(403), rule: rule, size: size)
        let (requesterRaw, requester) = Self.linkParty(requesterRows, seed: seed &+ 1, rule: rule, first: 501)
        let (accepterRaw, accepter) = Self.linkParty(accepterRows, seed: seed &+ 2, rule: rule, first: 601)
        var engine = LinkBattleEngine(context: context, requesterParty: requester, accepterParty: accepter,
                                      seed: seed, viewer: .requester, opponentName: "Lyra")
        func turn(_ choices: [LinkChoice]) -> LinkTurn {
            LinkTurn(choices: choices, digest: engine.digest,
                     snapshot: String(decoding: LinkBattleDigest.encoded(engine.game), as: UTF8.self))
        }
        let start = turn([])
        var turns: [LinkTurn] = []
        var choices: [LinkChoice] = []
        while engine.outcome == nil, turns.count < 80 {
            guard let side = [LinkBattleSide.requester, .accepter].first(where: engine.awaiting.contains),
                  let battle = engine.game.battle else { break }
            let player = side == .requester
            let active = player ? engine.game.active : battle.wild
            let bench = player ? engine.game.pokemon.filter { $0.id != engine.game.activeID && $0.hp > 0 }
                : (battle.gym?.remainingOpponents ?? []).filter { $0.hp > 0 }
            let midTurn = engine.step > 0 || battle.awaitsPlayerSwitch || battle.pendingOpponentSwitch != nil
            var candidates: [BattleLinkAction] = []
            if midTurn {
                candidates = bench.map { .replacement($0.id) }
            } else {
                if engine.turn % 4 == 0, let next = bench.first { candidates.append(.switchTo(next.id)) }
                let count = active?.moves.count ?? 0
                candidates += (0..<count).map { .move(slot: (engine.turn + $0 + (player ? 0 : 1)) % count) }
            }
            var accepted = false
            for action in candidates {
                let steps = engine.apply(action, from: side)
                if steps != nil || !engine.awaiting.contains(side) {
                    choices.append(LinkChoice(side: side, action: action))
                    accepted = true
                    if steps != nil { turns.append(turn(choices)); choices = [] }
                    break
                }
            }
            if !accepted { break }
        }
        return LinkCase(name: name, seed: seed, context: context, requester: requester, accepter: accepter,
                        requesterRaw: requesterRaw, accepterRaw: accepterRaw,
                        start: start, turns: turns, outcome: engine.outcome)
    }

    /// Nearby battles turn by turn: the Windows engine must reach the same digests from the same choices.
    /// On the main thread like the app: Debug battle frames overflow a test thread's smaller stack.
    @MainActor @Test func linkBattles() throws {
        let cases = L10n.with(.korean) {
            [
                linkCase("starters", seed: 0xC0FFEE, rule: .single, size: .three,
                         [("Bulbasaur", 30), ("Pikachu", 30), ("Geodude", 30)], [("Charmander", 30), ("Squirtle", 30), ("Pidgey", 30)]),
                linkCase("abilities", seed: 77, rule: .single, size: .three,
                         [("Gyarados", 45), ("Gengar", 45), ("Snorlax", 45)], [("Alakazam", 45), ("Machamp", 45), ("Ditto", 45)]),
                linkCase("flat", seed: 9_001, rule: .flat, size: .three,
                         [("Mewtwo", 70), ("Dragonite", 60), ("Lapras", 55)], [("Arcanine", 52), ("Starmie", 50), ("Jolteon", 40)]),
                linkCase("one each", seed: 5, rule: .single, size: .free, [("Pikachu", 25)], [("Onix", 25)]),
                linkCase("six", seed: 123_456, rule: .single, size: .six,
                         [("Venusaur", 50), ("Charizard", 50), ("Blastoise", 50), ("Butterfree", 50), ("Beedrill", 50), ("Pidgeot", 50)],
                         [("Nidoking", 50), ("Nidoqueen", 50), ("Clefable", 50), ("Ninetales", 50), ("Wigglytuff", 50), ("Vileplume", 50)]),
                linkCase("bugs and normals", seed: 31, rule: .single, size: .three,
                         [("Scyther", 40), ("Pinsir", 40), ("Tauros", 40)], [("Kangaskhan", 40), ("Electabuzz", 40), ("Magmar", 40)]),
                linkCase("ground and grass", seed: 4_242, rule: .single, size: .three,
                         [("Golem", 45), ("Rhydon", 45), ("Marowak", 45)], [("Exeggutor", 45), ("Victreebel", 45), ("Tentacruel", 45)]),
                linkCase("mixed", seed: 77_777, rule: .single, size: .free,
                         [("Arbok", 35), ("Raichu", 35), ("Sandslash", 35), ("Hypno", 35)], [("Persian", 35), ("Golduck", 35), ("Primeape", 35), ("Haunter", 35)]),
                linkCase("birds", seed: 2_026, rule: .flat, size: .three,
                         [("Articuno", 60), ("Zapdos", 60), ("Moltres", 60)], [("Aerodactyl", 60), ("Kabutops", 60), ("Omastar", 60)]),
            ]
        }
        for item in cases { #expect(!item.requester.isEmpty && !item.accepter.isEmpty && !item.turns.isEmpty, "\(item.name)") }
        try check("link-battles.json", cases)
    }

    @Test func battleMessages() throws {
        let trainer = try JSONDecoder().decode(TradeTrainer.self, from: Data(
            #"{"id":"00000000-0000-4000-8000-000000000102","name":"Lyra","appearance":"female"}"#.utf8))
        let messages: [BattleLinkMessage] = [
            .request(trainer, battleID: Self.id(301), rule: .flat, size: .three, appVersion: "0.3.11", seedHalf: 12_345_678_901),
            .accept(trainer, appVersion: "0.3.11", seedHalf: 42),
            .decline(.busy), .ready, .party(Array(Self.samples().prefix(2))),
            .action(turn: 1, step: 0, .move(slot: 2)), .action(turn: 2, step: 1, .switchTo(Self.id(2))),
            .action(turn: 3, step: 2, .replacement(Self.id(3))),
            .digest(turn: 1, "abc"), .forfeit, .recorded(Self.id(301)),
            .battleOutcome(Self.id(301), recorded: nil), .battleOutcome(Self.id(301), recorded: true), .cancel,
        ]
        try check("battle-messages.json", messages)
    }
}
