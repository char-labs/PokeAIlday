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
    var player: GamePokemon
    var opponent: GamePokemon
    var playerX: CGFloat = 0, playerY: CGFloat = 0, opponentX: CGFloat = 0, opponentY: CGFloat = 0
    var playerOpacity = 1.0, opponentOpacity = 1.0
    var effect = "", target = "opponent", move = "", message = ""
    var effectProgress = 0.0
    var captureShakeFrames = 0
    var statDelta = 0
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
        case "faint", "recovery", "stat": return 30
        case "status": return 20
        default: return profile(event).duration
        }
    }
    var totalFrames: Int { presentation.events.reduce(0) { $0 + duration($1) } }

    func frame(at requested: Int) -> BattleAnimationFrame {
        var result = BattleAnimationFrame(player: presentation.player, opponent: presentation.opponent)
        var remaining = max(0, requested)
        for event in presentation.events {
            let count = duration(event)
            let completed = remaining >= count
            let local = min(count, remaining)
            let progress = Double(local) / Double(count)
            let target = event.kind == "move" ? (event.side == "player" ? "opponent" : "player") : event.side
            result.target = target; result.move = event.move ?? ""
            result.statDelta = event.stages ?? 0
            let actor = event.side == "player" ? result.player.name : result.opponent.name
            result.message = event.kind == "move" ? "\(actor)의 \(event.move ?? "기술")!" :
                event.kind == "faint" ? "\(actor)은 쓰러졌다!" :
                event.kind == "capture" ? (completed ? (event.caught == true ? "포켓몬을 잡았다!" : "포켓몬이 볼에서 나왔다!") : "\(InventoryItem(rawValue: event.move ?? "")?.displayName ?? "볼")을 던졌다!") : "\(actor)에게 도구를 사용했다!"
            if let message = event.message { result.message = message }
            if event.critical == true { result.message += " 급소에 맞았다!" }
            var hpProgress = progress
            if event.kind == "move", !reducedMotion {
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
                    if let effect = p.effect, ["flame", "water", "electric", "leaf", "ice", "psychic"].contains(effect),
                       local >= p.windup, local < p.windup + p.attack + p.impact, event.missed != true, event.effectiveness != 0 {
                        result.effect = effect
                        result.effectProgress = Double(local - p.windup) / Double(p.attack + p.impact)
                    }
                }
            } else if !completed && !reducedMotion {
                result.effect = event.kind; result.effectProgress = progress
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
