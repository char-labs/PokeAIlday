import Foundation

/// One readable dialogue page and the state reached by that action, before the next actor acts.
public struct LocalBattleStep: Equatable, Sendable {
    public let id = UUID()
    /// Entry dialogue from a newly started battle must wait for its entrance animation.
    public let learningMove: GameMove?
    public let levelUp: LocalBattleLevelUp?
    public let fadesBattleOut: Bool
    public let experienceRecipient: GamePokemon?
    public let experienceDisplayLevel: Int?
    public let startsBattle: Bool
    /// Ordered, already resolved hits on this dialogue page; children have no hitSteps.
    public let hitSteps: [LocalBattleStep]
    public let defeatStage: LocalDefeatStage?
    public let capture: LocalCaptureAttempt?
    public let pokemonTransition: LocalPokemonTransition?
    public let opponentCaptured: Bool
    public let initialPlayerSubstitute: Bool?
    public let initialOpponentSubstitute: Bool?
    public let initialPlayerHP: Int?
    public let initialOpponentHP: Int?
    public let player: GamePokemon
    public let opponent: GamePokemon
    public let message: String
    public let move: GameMove?
    public let playsMoveAnimation: Bool
    public let playerActs: Bool
    public let animationVariant: Int
    public let gymID: String?
    public let confusion: LocalBattleConfusion?
    public let weather: LocalBattleWeatherFeedback?
    public let statChange: LocalBattleStatChange?
    public let experienceAward: BattleExperienceAward?
    public let faintedSideIsPlayer: Bool?

    public init(player: GamePokemon, opponent: GamePokemon, message: String, gymID: String? = nil, initialPlayerHP: Int? = nil, initialOpponentHP: Int? = nil, move: GameMove? = nil, playerActs: Bool = true, animationVariant: Int = 0, statChange: LocalBattleStatChange? = nil, experienceAward: BattleExperienceAward? = nil, faintedSideIsPlayer: Bool? = nil, initialPlayerSubstitute: Bool? = nil, initialOpponentSubstitute: Bool? = nil, playsMoveAnimation: Bool = true, capture: LocalCaptureAttempt? = nil, opponentCaptured: Bool = false, pokemonTransition: LocalPokemonTransition? = nil, defeatStage: LocalDefeatStage? = nil, startsBattle: Bool = false, fadesBattleOut: Bool = false, experienceRecipient: GamePokemon? = nil, experienceDisplayLevel: Int? = nil, hitSteps: [LocalBattleStep] = [], confusion: LocalBattleConfusion? = nil, weather: LocalBattleWeatherFeedback? = nil, learningMove: GameMove? = nil, levelUp: LocalBattleLevelUp? = nil) {
        self.learningMove = learningMove
        self.levelUp = levelUp
        self.confusion = confusion
        self.weather = weather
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
}
