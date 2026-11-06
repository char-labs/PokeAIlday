public struct BattleState: Codable, Equatable, Sendable {
    public var localRandomState: UInt64?
    public var gym: GymChallenge?
    public var weather: BattleWeatherState?
    public var opponentPolicy: String?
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

    private enum CodingKeys: String, CodingKey { case localRandomState, wild, log, captureAttempts, rulesVersion, playerStages, opponentStages, playerConditions, opponentConditions, weather, opponentPolicy, gym }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        localRandomState = try values.decodeIfPresent(UInt64.self, forKey: .localRandomState)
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
    }
}
