import Foundation
import PetDomain

public struct BattlePresentation: Codable, Sendable, Identifiable {
    public let id: UUID
    public let player: GamePokemon
    public let opponent: GamePokemon
    public let events: [BattleVisualEvent]
    public let initialWeather: BattleWeatherState?
    public let gymId: String?

    public init(id: UUID, player: GamePokemon, opponent: GamePokemon, events: [BattleVisualEvent], initialWeather: BattleWeatherState? = nil, gymId: String? = nil) {
        self.id = id; self.player = player; self.opponent = opponent; self.events = events
        self.initialWeather = initialWeather
        self.gymId = gymId
    }

    public var isPlayable: Bool {
        !events.isEmpty && events.count <= 24 && events.allSatisfy {
            eventIsPlayable($0)
        }
    }

    private func eventIsPlayable(_ event: BattleVisualEvent) -> Bool {
        if ["weather-start", "weather-tick", "weather-end"].contains(event.kind) {
            guard ["player", "opponent", "field"].contains(event.side),
                  let kind = event.weather, ["sun", "rain", "sandstorm", "hail"].contains(kind),
                  let turns = event.weatherTurns else { return false }
            return event.kind == "weather-end" ? turns == 0 : (1...5).contains(turns)
        }
        if event.kind == "weather-damage",
           (!["sandstorm", "hail"].contains(event.weather ?? "") || event.hpAfter > event.hpBefore) { return false }
        if event.kind == "ability", event.abilityId.map({ $0 > 0 }) != true || event.abilityName?.isEmpty != false ||
            !["IMMUNE", "HEAL", "BOOST", "CRITICAL_BLOCK", "WEATHER_HEAL", "WEATHER_DAMAGE"].contains(event.abilityAction ?? "") { return false }
        return ["ability", "move", "capture", "recovery", "faint", "stat", "status", "weather-damage"].contains(event.kind)
            && ["player", "opponent"].contains(event.side)
            && event.maxHP > 0 && (0...event.maxHP).contains(event.hpBefore) && (0...event.maxHP).contains(event.hpAfter)
            && (event.kind != "capture" || (event.shakes.map { (0...4).contains($0) } == true && event.caught == (event.shakes == 4)))
    }
}

public struct BattleVisualEvent: Codable, Sendable {
    public let kind: String
    public let side: String
    public let hpBefore: Int
    public let hpAfter: Int
    public let maxHP: Int
    public let move: String?
    public let shakes: Int?
    public let caught: Bool?
    public let message: String?
    public let effectiveness: Int?
    public let critical: Bool?
    public let missed: Bool?
    public let stat: String?
    public let stages: Int?
    public let weather: String?
    public let weatherTurns: Int?
    public let abilityId: Int?
    public let abilityName: String?
    public let abilityAction: String?
    public init(kind: String, side: String, hpBefore: Int, hpAfter: Int, maxHP: Int,
                move: String? = nil, shakes: Int? = nil, caught: Bool? = nil,
                message: String? = nil, effectiveness: Int? = nil, critical: Bool? = nil, missed: Bool? = nil,
                stat: String? = nil, stages: Int? = nil, weather: String? = nil, weatherTurns: Int? = nil, abilityId: Int? = nil, abilityName: String? = nil, abilityAction: String? = nil) {
        self.kind = kind; self.side = side; self.hpBefore = hpBefore; self.hpAfter = hpAfter
        self.maxHP = maxHP; self.move = move; self.shakes = shakes; self.caught = caught
        self.message = message; self.effectiveness = effectiveness; self.critical = critical; self.missed = missed
        self.stat = stat; self.stages = stages
        self.weather = weather; self.weatherTurns = weatherTurns
        self.abilityId = abilityId; self.abilityName = abilityName; self.abilityAction = abilityAction
    }
}

public struct BattlePlaybackGate {
    private var seen: [UUID] = []
    public init() {}
    public mutating func claim(_ id: UUID) -> Bool {
        guard !seen.contains(id) else { return false }
        seen.append(id)
        if seen.count > 256 { seen.removeFirst() }
        return true
    }
}
