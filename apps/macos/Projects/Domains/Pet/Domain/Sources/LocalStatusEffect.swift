import Foundation

/// HGSS status subscripts/msg0197. Korean is semantic localization, not verified Korean-ROM text.
enum LocalStatusEffect {
    static func name(_ pokemon: GamePokemon, isPlayer: Bool, wild: Bool) -> String {
        let name = PokemonDisplayName.name(for: pokemon.name)
        return isPlayer ? name : "\(wild ? "야생" : "상대") \(name)"
    }

    static func abilityName(_ identifier: String) -> String {
        LocalBattleCatalog.abilities.abilities.first { $0.identifier == identifier }?.displayName ?? "특성"
    }

    static func rejection(_ ailment: String, target: GamePokemon, ability: String?, conditions: [String: Int],
                          own: [String: Int], weather: String?, name: String) -> String? {
        let status = BattleStatus(rawValue: ailment)
        let prevents = status.map { LocalAbilityEffects.prevents($0, ability: ability) } ?? (ailment == "confusion" && ability == "own-tempo")
        if let ability, prevents || (ailment != "confusion" && ability == "leaf-guard" && weather == "sun") {
            return "\(name)의 \(abilityName(ability)) 때문에\n\(conditionName(ailment)) 상태가 되지 않는다!"
        }
        if conditions["substitute-hp"] != nil { return "그러나 실패했다!" }
        if ailment == "confusion" {
            if conditions["confusion"] != nil { return "\(LearningText.subject(name))\n이미 혼란에 빠져 있다!" } //159
        } else {
            if target.status == status, let status { //57/76/98/133; no pure freeze move exists in Gen4.
                switch status {
                case .poison: return "\(LearningText.subject(name))\n이미 독에 걸려 있다!"
                case .burn: return "\(LearningText.subject(name))\n이미 화상을 입고 있다!"
                case .paralysis: return "\(LearningText.subject(name))\n이미 마비되어 있다!"
                case .sleep: return "\(LearningText.subject(name))\n이미 잠들어 있다!"
                case .freeze: return "그러나 실패했다!"
                }
            }
            let types = LocalAdvancedSupportEffects.effectiveTypes(target, conditions: conditions)
            if status == .poison && (types.contains("poison") || types.contains("steel")) || status == .burn && types.contains("fire") || status == .freeze && types.contains("ice") {
                return unaffected(name) //27
            }
            // This Soundproof check is deliberately not Mold Breaker-ignored in sub0018.
            if status == .sleep, target.ability?.identifier != "soundproof", own["uproar-turns"] != nil || conditions["uproar-turns"] != nil {
                return "\(LearningText.subject(name))\n소란스러워 잠들 수 없다!"
            }
            if target.status != nil { return "그러나 실패했다!" } //796
        }
        if conditions["safeguard"] != nil { return "\(LearningText.subject(name))\n신비의부적으로 보호받고 있다!" } //200
        return nil
    }

    static func conditionName(_ ailment: String) -> String {
        ailment == "confusion" ? "혼란" : BattleStatus(rawValue: ailment)?.displayName ?? "상태이상"
    }

    static func unaffected(_ name: String) -> String { "\(name)에게는\n효과가 없는 것 같다…" }

    static func inflicted(_ ailment: String, name: String, toxic: Bool = false) -> String {
        let subject = LearningText.subject(name)
        switch ailment {
        case "poison": return "\(subject)\n\(toxic ? "맹독" : "독")에 걸렸다!" //63/79
        case "sleep": return "\(subject)\n잠들어 버렸다!" //47
        case "paralysis": return "\(subject) 마비되어\n기술이 나오기 어려워졌다!" //120
        case "burn": return "\(subject)\n화상을 입었다!" //85
        case "freeze": return "\(subject)\n얼어붙었다!" //101
        case "confusion": return "\(subject)\n혼란에 빠졌다!" //156
        default: return "그러나 실패했다!"
        }
    }
}
