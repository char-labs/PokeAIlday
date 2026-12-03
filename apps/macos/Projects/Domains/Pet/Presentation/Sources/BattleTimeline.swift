import Foundation
import PetDomain

struct BattleAnimationCatalog: Decodable {
    struct Profile: Decodable {
        let windup: Int, attack: Int, impact: Int, hp: Int, recovery: Int, lunge: Int
        let effect: String?
        var duration: Int { windup + attack + impact + hp + recovery }
        var valid: Bool { [windup, attack, impact, hp, recovery].allSatisfy { (1...120).contains($0) } && (0...32).contains(lunge) && [nil, "wing", "impact", "flame", "water", "electric", "leaf", "ice", "psychic"].contains(effect) }
    }
    let version: Int
    let moves: [String: String]
    let profiles: [String: Profile]
    static let fallback = Profile(windup: 6, attack: 6, impact: 6, hp: 18, recovery: 6, lunge: 0, effect: nil)
    static func load(bundle: Bundle = .main) -> Self? {
        guard let url = bundle.url(forResource: "BattleAnimationCatalog", withExtension: "json"),
              let data = try? Data(contentsOf: url), let catalog = try? JSONDecoder().decode(Self.self, from: data),
              catalog.version == 1, catalog.profiles.values.allSatisfy(\.valid) else { return nil }
        return catalog
    }
    func profile(for move: String?) -> Profile {
        profiles[moves[move ?? ""] ?? "fallback"] ?? Self.fallback
    }
}

struct BattleAnimationFrame {
    struct StatStage {
        let isPlayer: Bool
        let direction: HGSSStatStageEffects.Direction
        let frame: Int
    }
    var defeatSceneWhite = 0.0, defeatDialogueWhite = 0.0, defeatBlack = 0.0
    var statStage: StatStage?
    var capture: HGSSCaptureTimeline.Visual?
    var playerEntryTick: Int?
    var opponentEntryTick: Int?
    var pokemonTransition: HGSSSwitchTimeline.Visual?
    /// The player's back picture during the battle start; nil once it has left the screen.
    var playerTrainer: HGSSTrainerBackPose?
    /// Battle start: the platform OBJs' x (DS px) while they slide in over the BG3 without platforms.
    var introPlatforms: (opponent: CGFloat, player: CGFloat)?
    /// The Gym Leader's front picture: cell and DS centre (192, 50) plus the NANR offset.
    var opponentTrainer: (gymId: String, cell: Int, x: CGFloat, y: CGFloat)?
    var partyGauges: [HGSSPartyGauge.Side] = []
    /// Black palette fade on the incoming wild Pokémon (0…1).
    var opponentDarkness = 0.0
    var battleExitOpacity = 0.0
    var playerHUDPokemon: GamePokemon?
    var playerLevelOverride: Int?
    var playerExperienceFraction: Double?

    var player: GamePokemon
    var opponent: GamePokemon
    var playerX: CGFloat = 0, playerY: CGFloat = 0, opponentX: CGFloat = 0, opponentY: CGFloat = 0
    var playerOpacity = 1.0, opponentOpacity = 1.0
    var effect = "", target = "opponent", move = "", message = ""
    var originalBattleAnimationID: Int?
    var originalMoveID: Int?
    var originalPlayerActs: Bool?
    var originalAnimationVariant = 0
    var originalMovePower: Int?
    var originalFrame: Int?
    var originalVisuals: HGSSMoveTaskVisuals.Frame?
    var effectProgress = 0.0
    var captureShakeFrames = 0
    var statDelta = 0
    var spriteTick = 0
    var playerHUDX: CGFloat = 0, opponentHUDX: CGFloat = 0
    var weather: BattleWeatherState?
    var weatherMotion = true
}

struct BattleTimeline {
    let presentation: BattlePresentation
    let catalog: BattleAnimationCatalog?
    let reducedMotion: Bool
    init(_ presentation: BattlePresentation, catalog: BattleAnimationCatalog?, reducedMotion: Bool) {
        self.presentation = presentation; self.catalog = catalog; self.reducedMotion = reducedMotion
    }
    private func profile(_ event: BattleVisualEvent) -> BattleAnimationCatalog.Profile {
        catalog?.profile(for: event.move) ?? BattleAnimationCatalog.fallback
    }
    func duration(_ event: BattleVisualEvent) -> Int {
        if reducedMotion { return 8 }
        switch event.kind {
        case "capture": return 18 + min(3, event.shakes ?? 0) * 12 + 18
        case "faint", "recovery", "stat", "ability": return 30
        case "status": return 20
        case "weather-start", "weather-tick", "weather-end", "weather-damage": return 36
        default: return profile(event).duration
        }
    }
    var totalFrames: Int { presentation.events.reduce(0) { $0 + duration($1) } }

    func frame(at requested: Int) -> BattleAnimationFrame {
        var result = BattleAnimationFrame(player: presentation.player, opponent: presentation.opponent)
        result.weather = presentation.initialWeather
        result.weatherMotion = !reducedMotion
        result.spriteTick = reducedMotion ? 0 : max(0, requested)
        var remaining = max(0, requested)
        for event in presentation.events {
            let count = duration(event)
            let completed = remaining >= count
            let local = min(count, remaining)
            let progress = Double(local) / Double(count)
            if ["weather-start", "weather-tick", "weather-end"].contains(event.kind) {
                if let kind = event.weather, let turns = event.weatherTurns {
                    if event.kind == "weather-end" {
                        if completed { result.weather = nil }
                    } else {
                        result.weather = BattleWeatherState(kind: kind, remainingTurns: turns)
                    }
                }
                result.message = event.message ?? (event.kind == "weather-end" ? L10n.t("날씨가 원래대로 돌아왔다!")
                    : L10n.t("{weather}의 효과가 계속되고 있다.", ["weather": result.weather?.displayName ?? L10n.t("날씨")]))
                if !completed { break }
                remaining -= count
                continue
            }
            let target = event.kind == "move" ? (event.side == "player" ? "opponent" : "player") : event.side
            result.target = target; result.move = event.move ?? ""
            result.statDelta = event.stages ?? 0
            let actorPokemon = event.side == "player" ? result.player : result.opponent
            let actor = PokemonDisplayName.name(of: actorPokemon)
            let technique = actorPokemon.moves.first { $0.name == event.move }.map { MoveDisplayName.name(for: $0) }
                ?? MoveDisplayName.name(for: event.move ?? "")
            result.message = event.kind == "move" ? L10n.t("{actor}의 {technique}!", ["actor": "\(actor)", "technique": "\(technique)"]) :
                event.kind == "faint" ? L10n.t("{actor|은/는} 쓰러졌다!", ["actor": "\(actor)"]) :
                event.kind == "weather-damage" ? L10n.t("{actor|은/는} {weather} 때문에 피해를 입었다!", ["actor": actor, "weather": result.weather?.displayName ?? L10n.t("날씨")]) :
                event.kind == "capture" ? (completed ? (event.caught == true ? L10n.t("포켓몬을 잡았다!") : L10n.t("포켓몬이 볼에서 나왔다!"))
                    : L10n.t("{ball|을/를} 던졌다!", ["ball": InventoryItem(rawValue: event.move ?? "")?.displayName ?? L10n.t("볼")]))
                    : L10n.t("{actor}에게 도구를 사용했다!", ["actor": actor])
            if let message = event.message {
                var localized = MoveDisplayName.localizeKnownNames(in: message)
                if event.kind == "move", let raw = event.move, !raw.isEmpty {
                    localized = localized.replacingOccurrences(of: raw, with: technique)
                }
                result.message = localized
            }
            if event.kind == "ability", let serverName = event.abilityName {
                let name = GameText.isTranslated() ? event.abilityId.flatMap { GameText.ability(id: $0)?.name } ?? serverName : serverName
                let detail: String
                switch event.abilityAction {
                case "HEAL": detail = event.hpAfter > event.hpBefore ? L10n.t("공격을 흡수해 HP를 회복했다!") : L10n.t("공격을 흡수했다!")
                case "BOOST": detail = L10n.t("불꽃의 힘이 강해졌다!")
                case "CRITICAL_BLOCK": detail = L10n.t("급소를 보호했다!")
                case "WEATHER_HEAL": detail = L10n.t("비를 맞아 HP를 회복했다!")
                case "WEATHER_DAMAGE": detail = L10n.t("강한 햇살 때문에 피해를 입었다!")
                default: detail = L10n.t("공격이 통하지 않았다!")
                }
                result.message = L10n.t("{actor}의 {name}! {detail}", ["actor": "\(actor)", "name": name, "detail": "\(detail)"])
            }
            if event.critical == true { result.message += L10n.t(" 급소에 맞았다!") }
            var hpProgress = progress
            let weatherMove = ["Sunny Day", "Rain Dance", "Sandstorm", "Hail", "쾌청", "비바라기", "모래바람", "싸라기눈"].contains(event.move ?? "")
            if event.kind == "move", !reducedMotion, !weatherMove {
                let p = profile(event)
                hpProgress = min(1, max(0, Double(local - p.windup - p.attack - p.impact) / Double(p.hp)))
                if !completed {
                    let attackStart = p.windup
                    if local >= attackStart && local < attackStart + p.attack, event.missed != true, event.effectiveness != 0 {
                        let dx = CGFloat(p.lunge * 2) * sin(.pi * Double(local - attackStart) / Double(p.attack))
                        if event.side == "player" { result.playerX = floor(dx / 2) * 2; result.playerY = -floor(dx / 4) * 2 }
                        else { result.opponentX = -floor(dx / 2) * 2; result.opponentY = floor(dx / 4) * 2 }
                    }
                    let hit = local - p.windup - p.attack
                    if (0..<p.impact).contains(hit), event.missed != true, event.effectiveness != 0 {
                        result.effect = p.effect ?? "impact"; result.effectProgress = Double(hit) / Double(p.impact)
                        let shake: CGFloat = hit % 4 < 2 ? -4 : 4
                        if target == "player" { result.playerX = shake } else { result.opponentX = shake }
                    }
                    if (0..<min(18, p.impact + p.hp)).contains(hit), event.hpAfter < event.hpBefore,
                       event.missed != true, event.effectiveness != 0 {
                        let opacity = hit % 6 < 3 ? 0.0 : 1.0
                        if target == "player" { result.playerOpacity = opacity } else { result.opponentOpacity = opacity }
                    }
                    if let effect = p.effect, ["flame", "water", "electric", "leaf", "ice", "psychic"].contains(effect),
                       local >= p.windup, local < p.windup + p.attack + p.impact, event.missed != true, event.effectiveness != 0 {
                        result.effect = effect
                        result.effectProgress = Double(local - p.windup) / Double(p.attack + p.impact)
                    }
                }
            } else if !completed && !reducedMotion {
                result.effect = weatherMove ? "" : event.kind; result.effectProgress = progress
                if event.kind == "ability" { result.effect = "" }
                if event.kind == "weather-damage" {
                    // Residual damage has no attacking actor or invented hit. HP comes only from the receipt.
                    result.effect = ""
                }
                if event.kind == "recovery", event.hpAfter < event.hpBefore { result.effect = "impact" }
                if event.kind == "capture" {
                    result.effectProgress = Double(local)
                    result.captureShakeFrames = min(3, event.shakes ?? 0) * 12
                }
            }
            let hp = event.hpBefore + Int((Double(event.hpAfter - event.hpBefore) * hpProgress).rounded())
            if target == "player" { result.player.hp = hp } else { result.opponent.hp = hp }
            if event.kind == "capture" {
                if event.caught == true && completed { result.opponentOpacity = 0 }
                else if !completed && !reducedMotion && local >= 18 { result.opponentOpacity = 0 }
            }
            if event.kind == "faint" {
                let opacity = reducedMotion ? (completed ? 0.0 : 1.0) : 1 - progress
                if target == "player" { result.playerOpacity = opacity; if !reducedMotion { result.playerY = floor(24 * progress / 2) * 2 } }
                else { result.opponentOpacity = opacity; if !reducedMotion { result.opponentY = floor(24 * progress / 2) * 2 } }
            }
            if !completed { break }
            remaining -= count
        }
        return result
    }
}
