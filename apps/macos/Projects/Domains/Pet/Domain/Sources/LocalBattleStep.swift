import Foundation

/// One readable dialogue page and the state reached by that action, before the next actor acts.
public struct LocalBattleStep: Equatable, Sendable {
    public let id = UUID()
    /// Entry dialogue from a newly started battle must wait for its entrance animation.
    public let learningMove: GameMove?
    /// Keep post-evolution learning and its result pages together before the next evolution starts.
    public let followsEvolution: Bool
    public let levelUp: LocalBattleLevelUp?
    public enum TrainerAppearance: Sendable {
        /// `wonStanding`: the trainer who won stays in place of their Pokémon after `wonBattle` (BattleLose never slides them out).
        /// `leaving`: after a mid-battle line the trainer slides out and the page moves on by itself.
        case entering, standing, leaving, fieldDialogue, wonBattle, wonStanding

        public var slidesIn: Bool { self == .entering || self == .wonBattle }
    }
    public let trainerAppearance: TrainerAppearance?
    public let fadesBattleOut: Bool
    public let experienceRecipient: GamePokemon?
    public let experienceDisplayLevel: Int?
    public let startsBattle: Bool
    /// Ordered, already resolved hits on this dialogue page; children have no hitSteps.
    public private(set) var hitSteps: [LocalBattleStep]
    public let defeatStage: LocalDefeatStage?
    public let capture: LocalCaptureAttempt?
    public private(set) var pokemonTransition: LocalPokemonTransition?
    public let opponentCaptured: Bool
    public private(set) var initialPlayerSubstitute: Bool?
    public private(set) var initialOpponentSubstitute: Bool?
    public private(set) var initialPlayerHP: Int?
    public private(set) var initialOpponentHP: Int?
    public private(set) var player: GamePokemon
    public private(set) var opponent: GamePokemon
    public private(set) var message: String
    public let move: GameMove?
    public let playsMoveAnimation: Bool
    public private(set) var playerActs: Bool
    public let animationVariant: Int
    public let gymID: String?
    public private(set) var confusion: LocalBattleConfusion?
    public private(set) var weather: LocalBattleWeatherFeedback?
    public private(set) var residual: LocalBattleResidualFeedback?
    public private(set) var statChange: LocalBattleStatChange?
    public let experienceAward: BattleExperienceAward?
    public private(set) var faintedSideIsPlayer: Bool?

    public init(player: GamePokemon, opponent: GamePokemon, message: String, gymID: String? = nil, initialPlayerHP: Int? = nil, initialOpponentHP: Int? = nil, move: GameMove? = nil, playerActs: Bool = true, animationVariant: Int = 0, statChange: LocalBattleStatChange? = nil, experienceAward: BattleExperienceAward? = nil, faintedSideIsPlayer: Bool? = nil, initialPlayerSubstitute: Bool? = nil, initialOpponentSubstitute: Bool? = nil, playsMoveAnimation: Bool = true, capture: LocalCaptureAttempt? = nil, opponentCaptured: Bool = false, pokemonTransition: LocalPokemonTransition? = nil, defeatStage: LocalDefeatStage? = nil, startsBattle: Bool = false, fadesBattleOut: Bool = false, experienceRecipient: GamePokemon? = nil, experienceDisplayLevel: Int? = nil, hitSteps: [LocalBattleStep] = [], confusion: LocalBattleConfusion? = nil, weather: LocalBattleWeatherFeedback? = nil, residual: LocalBattleResidualFeedback? = nil, learningMove: GameMove? = nil, levelUp: LocalBattleLevelUp? = nil, followsEvolution: Bool = false, trainerAppearance: TrainerAppearance? = nil) {
        self.trainerAppearance = trainerAppearance
        self.learningMove = learningMove
        self.followsEvolution = followsEvolution
        self.levelUp = levelUp
        self.confusion = confusion
        self.weather = weather
        self.residual = residual
        self.fadesBattleOut = fadesBattleOut
        self.experienceRecipient = experienceRecipient
        self.experienceDisplayLevel = experienceDisplayLevel
        self.startsBattle = startsBattle
        self.hitSteps = hitSteps
        self.defeatStage = defeatStage
        self.pokemonTransition = pokemonTransition
        self.capture = capture
        self.opponentCaptured = opponentCaptured
        self.playsMoveAnimation = playsMoveAnimation
        self.initialPlayerSubstitute = initialPlayerSubstitute
        self.initialOpponentSubstitute = initialOpponentSubstitute
        self.faintedSideIsPlayer = faintedSideIsPlayer
        self.experienceAward = experienceAward
        self.statChange = statChange
        self.move = move; self.playerActs = playerActs; self.animationVariant = animationVariant
        self.initialPlayerHP = initialPlayerHP; self.initialOpponentHP = initialOpponentHP
        self.player = player; self.opponent = opponent; self.message = message; self.gymID = gymID
    }

    /// The same page seen from the other side (a nearby battle's accepter): every player/opponent
    /// pair and side flag swapped. The message is already written for that side (`LinkBattleViewpoint`).
    public func mirrored() -> LocalBattleStep {
        var step = self
        swap(&step.player, &step.opponent)
        swap(&step.initialPlayerHP, &step.initialOpponentHP)
        swap(&step.initialPlayerSubstitute, &step.initialOpponentSubstitute)
        step.playerActs.toggle()
        step.faintedSideIsPlayer = faintedSideIsPlayer.map { !$0 }
        step.hitSteps = hitSteps.map { $0.mirrored() }
        step.pokemonTransition = pokemonTransition.map { .init(kind: $0.kind, isPlayer: !$0.isPlayer, ball: $0.ball) }
        step.confusion = confusion.map { .init(isPlayer: !$0.isPlayer, phase: $0.phase) }
        step.residual = residual.map { .init(battleAnimationID: $0.battleAnimationID, isPlayer: !$0.isPlayer, order: $0.order) }
        step.statChange = statChange.map { .init(isPlayer: !$0.isPlayer, stat: $0.stat, amount: $0.amount) }
        step.weather = weather.map { weather in
            switch weather.phase {
            case let .damage(isPlayer): .init(kind: weather.kind, phase: .damage(isPlayer: !isPlayer))
            case let .heal(isPlayer): .init(kind: weather.kind, phase: .heal(isPlayer: !isPlayer))
            default: weather
            }
        }
        return step
    }

    /// This already-resolved page as shown after `evolved` evolved in the middle of the queue: its
    /// new species, name and the HP it gained, on top of the damage the page recorded.
    public func showing(evolved: GamePokemon, from previous: GamePokemon) -> LocalBattleStep {
        var step = self
        step.hitSteps = hitSteps.map { $0.showing(evolved: evolved, from: previous) }
        let oldName = PokemonDisplayName.name(of: previous), newName = PokemonDisplayName.name(of: evolved)
        if oldName != newName { step.message = message.replacingOccurrences(of: oldName, with: newName) }
        guard player.id == evolved.id, player.name == previous.name else { return step }
        let gained = evolved.maxHP - previous.maxHP
        var shown = evolved
        shown.hp = player.hp > 0 ? min(evolved.maxHP, player.hp + gained) : 0
        shown.status = player.status
        step.player = shown
        if let initial = initialPlayerHP, initial > 0 { step.initialPlayerHP = min(evolved.maxHP, initial + gained) }
        return step
    }
}
