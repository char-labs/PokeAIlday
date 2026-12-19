import Foundation

public struct GamePokemon: Codable, Equatable, Identifiable, Sendable {
    public struct TemporaryBattleForm: Codable, Equatable, Sendable {
        var stats: ServerStats?
        var moves: [GameMove]
        var ability: GameAbility?
        var types: [String]?
        var speciesName: String?
        var appearanceGender: PokemonGender?
        var restoresAllMovePP: Bool
    }
    public var battleSubstitute: Bool?
    /// Between the charge and the strike of Fly, Dig, Dive, Bounce or Shadow Force the picture is hidden
    /// (subscript_0013_ChargedTurnVanish `ToggleVanish TRUE`; the strike's animation shows it again).
    public var battleVanished: Bool?
    public var battleTypes: [String]?
    public var battleSpeciesName: String?
    public var battleGender: PokemonGender?
    public var temporaryBattleForm: TemporaryBattleForm?

    public struct ServerStats: Codable, Equatable, Sendable {
        public let catalogVersion: String
        public let dexNumber: Int
        public let ivs: [Int]
        public let nature: String
        public let values: [Int]
        public let captureRate: Int
    }
    public var serverStats: ServerStats?
    public var learning: MoveLearningState?
    public var ability: GameAbility?
    public var heldItem: String?
    /// Effort values (base points) in stat order HP, Atk, Def, SpA, SpD, Spe; nil means none yet.
    public var effortValues: [Int]?
    /// Set by Knock Off until the battle ends (HGSS battlerBitKnockedOffItem).
    var knockedOffItem: String?
    public var captureBall: InventoryItem?
    var shiny: Bool?
    /// Unown only (Johto stage 6): one of `UnownForm.all`; nil reads as A.
    public internal(set) var unownForm: String?
    public var isShiny: Bool { shiny == true }
    public var heldItemDisplayName: String? {
        heldItem.map { InventoryItem(heldID: $0)?.displayName ?? LocalBattleCatalog.abilityMetadata.itemNames[$0] ?? L10n.t("도구") }
    }
    public var gender: PokemonGender {
        let dex = KantoSpecies.species(named: name)?.dexNumber ?? 0
        let rate = LocalBattleCatalog.abilityMetadata.genderRates[String(dex)] ?? -1
        guard rate >= 0 else { return .genderless }
        let value = Int(id.uuid.15)
        return value < rate * 32 ? .female : .male
    }
    public let id: UUID
    /// Player-chosen name; nil shows the species name in the current language. Kept through evolution.
    public var nickname: String?
    public var progression: PetProgression
    public var hp: Int
    public var moves: [GameMove]
    public var status: BattleStatus?

    public var maxHP: Int { serverStats?.values.first ?? (20 + progression.profile.level * 2) }
    var needsHealing: Bool { hp < maxHP || status != nil || moves.contains { $0.pp < $0.maxPP } }

    mutating func restoreHealthAndPP() {
        hp = maxHP
        status = nil
        for slot in moves.indices { moves[slot].pp = moves[slot].maxPP }
    }

    public var name: String { progression.profile.speciesName }
    public var battleAppearanceName: String { battleSpeciesName ?? name }
    public var battlePreviousAppearanceName: String { temporaryBattleForm?.speciesName ?? name }
    public var battleAppearanceGender: PokemonGender { battleGender ?? gender }
    public var battlePreviousAppearanceGender: PokemonGender { temporaryBattleForm?.appearanceGender ?? gender }
    public var needsLearningRefresh: Bool {
        guard let learning else { return true }
        return learning.level < progression.profile.level || learning.species != KantoSpecies.species(named: name)?.dexNumber
    }
    public var baseCatchRate: Int {
        // HGSS uses the battle species even when resuming a transformed wild encounter.
        if let battleSpeciesName, let form = KantoSpecies.species(named: battleSpeciesName) { return form.captureRate }
        return serverStats?.captureRate ?? KantoSpecies.species(named: name)?.captureRate ?? 120
    }

    public init(species: String, level: Int = 5, id: UUID = UUID()) {
        self.id = id
        progression = PetProgression(profile: PetProfile(speciesName: species, level: level, experience: level * 100))
        progression.friendship = PetProgression.baseFriendship(of: species)
        hp = 20 + level * 2
        moves = [.init(name: "Tackle", power: 40, pp: 35, maxPP: 35)]
        status = nil
        serverStats = nil
        learning = nil
        ability = nil
        reconcileLocalMoves()
    }

    /// Capture once across nested Mimic/Transform/type/ability changes.
    public mutating func beginTemporaryBattleForm(copyAllMoves: Bool = false) {
        if temporaryBattleForm == nil {
            temporaryBattleForm = TemporaryBattleForm(stats: serverStats, moves: moves, ability: ability,
                types: battleTypes, speciesName: battleSpeciesName, appearanceGender: battleGender, restoresAllMovePP: copyAllMoves)
        } else if copyAllMoves {
            if var original = temporaryBattleForm {
                for index in original.moves.indices where moves.indices.contains(index) && moves[index].moveId == original.moves[index].moveId {
                    original.moves[index].pp = moves[index].pp
                }
                temporaryBattleForm = original
            }
            temporaryBattleForm?.restoresAllMovePP = true
        }
    }

    mutating func restoreKnockedOffItem() {
        guard let item = knockedOffItem else { return }
        heldItem = item
        knockedOffItem = nil
    }

    /// Switch/end cleanup changes battle-only presentation/combat fields, never
    /// currentHP, status, held item, identity or permanent growth/profileXP.
    public mutating func restoreTemporaryBattleForm() {
        battleSubstitute = nil
        battleVanished = nil
        guard let original = temporaryBattleForm else {
            battleTypes = nil; battleSpeciesName = nil; battleGender = nil; return
        }
        var restored = original.moves
        if !original.restoresAllMovePP {
            for index in restored.indices where moves.indices.contains(index) && moves[index].moveId == restored[index].moveId {
                restored[index].pp = moves[index].pp
            }
        }
        serverStats = original.stats; moves = restored; ability = original.ability
        battleTypes = original.types; battleSpeciesName = original.speciesName; battleGender = original.appearanceGender
        temporaryBattleForm = nil
    }

    /// The battle-only fields set aside while permanent growth (experience, evolution) is applied.
    struct SuspendedBattleForm {
        let form: TemporaryBattleForm
        let stats: ServerStats?
        let moves: [GameMove]
        let ability: GameAbility?
        let types: [String]?
        let species: String?
        let gender: PokemonGender?
    }

    /// Puts the permanent stats, moves and ability back in place during a Transform, Mimic or type change.
    mutating func suspendTemporaryBattleForm() -> SuspendedBattleForm? {
        guard let form = temporaryBattleForm else { return nil }
        let combat = SuspendedBattleForm(form: form, stats: serverStats, moves: moves, ability: ability,
            types: battleTypes, species: battleSpeciesName, gender: battleGender)
        serverStats = form.stats
        var originalMoves = form.moves
        if !form.restoresAllMovePP {
            for index in originalMoves.indices where combat.moves.indices.contains(index) && combat.moves[index].moveId == originalMoves[index].moveId {
                originalMoves[index].pp = combat.moves[index].pp
            }
        }
        moves = originalMoves; ability = form.ability
        battleTypes = form.types; battleSpeciesName = form.speciesName; battleGender = form.appearanceGender; temporaryBattleForm = nil
        return combat
    }

    /// Stores the grown permanent form and returns the battle-only fields to the field.
    mutating func resumeTemporaryBattleForm(_ combat: SuspendedBattleForm?) {
        guard let combat else { return }
        var form = combat.form
        let permanentMaximum = maxHP
        form.stats = serverStats; form.moves = moves; form.ability = ability
        if form.restoresAllMovePP {
            if let stats = combat.stats {
                var values = stats.values; values[0] = permanentMaximum
                serverStats = ServerStats(catalogVersion:stats.catalogVersion,dexNumber:stats.dexNumber,
                    ivs:stats.ivs,nature:stats.nature,values:values,captureRate:stats.captureRate)
            }
        }
        moves = combat.moves; ability = combat.ability
        battleTypes = combat.types; battleSpeciesName = combat.species; battleGender = combat.gender
        temporaryBattleForm = form
    }

    /// Applies a local KO reward without rerolling existing IVs/nature or healing damage.
    @discardableResult
    public mutating func grantBattleExperience(amount: Int) -> BattleExperienceAward? {
        guard amount > 0, hp > 0, serverStats == nil || serverStats?.catalogVersion == "local-v1" else { return nil }
        let suspended = suspendTemporaryBattleForm()
        defer { resumeTemporaryBattleForm(suspended) }
        let previousMaximum = maxHP
        progression.settleBattleLevelUps()
        let initialLevel = progression.profile.level
        let initialExperience = progression.profile.experience
        let awarded = progression.applyBattleExperience(amount)
        if serverStats?.catalogVersion == "local-v1" {
            var random = LocalBattleRandom(state:0)
            refreshLocalStats(random:&random)
        } else {
            hp = min(maxHP,hp + max(0,maxHP - previousMaximum))
            reconcileLocalMoves()
        }
        guard let awarded else { return nil }
        return BattleExperienceAward(pokemonID:id,rawExperience:awarded,
            initialNormalizedExperience:initialExperience,finalNormalizedExperience:progression.profile.experience,
            initialLevel:initialLevel,finalLevel:progression.profile.level)
    }

    mutating func reconcileLocalMoves() {
        guard serverStats == nil || serverStats?.catalogVersion == "local-v1",
              let dex = KantoSpecies.species(named: name)?.dexNumber,
              let species = LocalMoveCatalog.data.species.first(where: { $0.dexNumber == dex }) else { return }
        let eligible = species.learnset.filter { $0.level <= progression.profile.level }.map(\.moveId)
        var processed = learning?.processed ?? []
        var pending = learning?.pending ?? []
        if learning == nil {
            moves = eligible.reduce(into: [GameMove]()) { result, id in
                if let move = LocalMoveCatalog.data.moves.first(where: { $0.moveId == id }), !result.contains(where: { $0.moveId == id }) { result.append(move) }
            }.suffix(4).map { $0 }
            processed = eligible
        } else {
            for id in eligible where !processed.contains(id) && !pending.contains(where: { $0.moveId == id }) {
                if moves.contains(where: { $0.moveId == id }) {
                    processed.append(id)
                    continue
                }
                guard let move = LocalMoveCatalog.data.moves.first(where: { $0.moveId == id }) else { continue }
                pending.append(move)
            }
        }
        for index in moves.indices { moves[index].applyLocalSupport() }
        for index in pending.indices { pending[index].applyLocalSupport() }
        learning = MoveLearningState(catalogVersion: "hgss-local-v1", level: progression.profile.level,
                                    species: dex, processed: processed, pending: pending)
    }


}

public enum PokemonGender: String, Codable, Sendable { case male, female, genderless }

extension GamePokemon.ServerStats {
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        dexNumber = try fields.decode(Int.self, forKey: .dexNumber)
        catalogVersion = try fields.decode(String.self, forKey: .catalogVersion)
        ivs = try fields.decode([Int].self, forKey: .ivs)
        nature = try fields.decode(String.self, forKey: .nature)
        values = try fields.decode([Int].self, forKey: .values)
        captureRate = try fields.decodeIfPresent(Int.self, forKey: .captureRate)
            ?? KantoSpecies.species(dexNumber: dexNumber)?.captureRate ?? 120
    }
}
