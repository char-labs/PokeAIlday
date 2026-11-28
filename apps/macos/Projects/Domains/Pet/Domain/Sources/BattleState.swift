import Foundation

struct LocalOpponentStrategy: Codable, Equatable, Sendable {
    enum Style: String, Codable, Sendable { case pressure, disruption }

    let style: Style
    var randomState: UInt64
    var switchCooldown: Int? = nil
}

public struct BattleState: Codable, Equatable, Sendable {
    public var pendingPlayerSwitch: String?
    /// The trainer side's pause in a nearby battle ("faint" or "baton-pass"); the accepter picks the Pokémon.
    public var pendingOpponentSwitch: String?
    /// The accepter's received choice while the engine resolves it. Never encoded, so never in the digest.
    var linkOpponentChoice: BattleLinkAction? = nil
    public var awaitsPlayerSwitch: Bool { pendingPlayerSwitch != nil || gym?.awaitingSwitch == true }
    public var experienceParticipantsByOpponent: [UUID: Set<UUID>]?
    public var localRandomState: UInt64?
    public var experienceParticipantIDs: Set<UUID>?
    public var experienceAwardedOpponentIDs: Set<UUID>?
    public var gym: GymChallenge?
    /// Set only on a nearby battle's scratch game; never saved.
    public var link: LinkBattleContext?
    public var weather: BattleWeatherState?
    public var opponentPolicy: String?
    var opponentStrategy: LocalOpponentStrategy?
    public var rulesVersion: String?
    public var playerStages: [String: Int]?
    public var opponentStages: [String: Int]?
    public var playerConditions: [String: Int]?
    public var opponentConditions: [String: Int]?
    public var wild: GamePokemon
    public var log: String
    public var captureAttempts: Int

    public init(wild: GamePokemon, log: String, captureAttempts: Int = 0) {
        self.wild = wild
        self.log = log
        self.captureAttempts = captureAttempts
        rulesVersion = nil; playerStages = nil; opponentStages = nil; playerConditions = nil; opponentConditions = nil
    }

    private enum CodingKeys: String, CodingKey { case pendingPlayerSwitch, pendingOpponentSwitch, experienceParticipantsByOpponent, localRandomState, experienceParticipantIDs, experienceAwardedOpponentIDs, wild, log, captureAttempts, rulesVersion, playerStages, opponentStages, playerConditions, opponentConditions, weather, opponentPolicy, opponentStrategy, gym, link }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        pendingPlayerSwitch = try values.decodeIfPresent(String.self, forKey: .pendingPlayerSwitch)
        pendingOpponentSwitch = try values.decodeIfPresent(String.self, forKey: .pendingOpponentSwitch)
        experienceParticipantsByOpponent = try values.decodeIfPresent([UUID: Set<UUID>].self, forKey: .experienceParticipantsByOpponent)
        localRandomState = try values.decodeIfPresent(UInt64.self, forKey: .localRandomState)
        experienceParticipantIDs = try values.decodeIfPresent(Set<UUID>.self,forKey:.experienceParticipantIDs)
        experienceAwardedOpponentIDs = try values.decodeIfPresent(Set<UUID>.self,forKey:.experienceAwardedOpponentIDs)
        wild = try values.decode(GamePokemon.self, forKey: .wild)
        log = try values.decode(String.self, forKey: .log)
        captureAttempts = try values.decodeIfPresent(Int.self, forKey: .captureAttempts) ?? 0
        rulesVersion = try values.decodeIfPresent(String.self, forKey: .rulesVersion)
        playerStages = try values.decodeIfPresent([String: Int].self, forKey: .playerStages)
        opponentStages = try values.decodeIfPresent([String: Int].self, forKey: .opponentStages)
        playerConditions = try values.decodeIfPresent([String: Int].self, forKey: .playerConditions)
        opponentConditions = try values.decodeIfPresent([String: Int].self, forKey: .opponentConditions)
        gym = try values.decodeIfPresent(GymChallenge.self, forKey: .gym)
        weather = try values.decodeIfPresent(BattleWeatherState.self, forKey: .weather)
        opponentPolicy = try values.decodeIfPresent(String.self, forKey: .opponentPolicy)
        opponentStrategy = try values.decodeIfPresent(LocalOpponentStrategy.self, forKey: .opponentStrategy)
        link = try values.decodeIfPresent(LinkBattleContext.self, forKey: .link)
    }
}
