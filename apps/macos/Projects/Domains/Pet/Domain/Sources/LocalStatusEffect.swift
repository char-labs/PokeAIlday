import Foundation

/// HGSS status subscripts/msg0197. Korean is semantic localization, not verified Korean-ROM text.
enum LocalStatusEffect {
    static func name(_ pokemon: GamePokemon, isPlayer: Bool, wild: Bool) -> String {
        let name = PokemonDisplayName.name(of: pokemon)
        if isPlayer != LinkBattleViewpoint.mirrored { return name }
        return wild ? L10n.t("야생 {pokemon}", ["pokemon": name]) : L10n.t("상대 {pokemon}", ["pokemon": name])
    }

    static func abilityName(_ identifier: String) -> String {
        guard let entry = LocalBattleCatalog.abilities.abilities.first(where: { $0.identifier == identifier }) else { return L10n.t("특성") }
        return GameText.isTranslated() ? GameText.ability(id: entry.id)?.name ?? entry.displayName : entry.displayName
    }

    static func rejection(_ ailment: String, target: GamePokemon, ability: String?, conditions: [String: Int],
                          own: [String: Int], weather: String?, name: String) -> String? {
        let status = BattleStatus(rawValue: ailment)
        let prevents = status.map { LocalAbilityEffects.prevents($0, ability: ability) } ?? (ailment == "confusion" && ability == "own-tempo")
        if let ability, prevents || (ailment != "confusion" && ability == "leaf-guard" && weather == "sun") {
            return L10n.t("{name}의 {ability} 때문에\n{ailment} 상태가 되지 않는다!", ["name": name, "ability": abilityName(ability), "ailment": conditionName(ailment)])
        }
        if conditions["substitute-hp"] != nil { return L10n.t("그러나 실패했다!") }
        if ailment == "confusion" {
            if conditions["confusion"] != nil { return L10n.t("{name|은/는}\n이미 혼란에 빠져 있다!", ["name": name]) } //159
        } else {
            if target.status == status, let status { //57/76/98/133; no pure freeze move exists in Gen4.
                switch status {
                case .poison: return L10n.t("{name|은/는}\n이미 독에 걸려 있다!", ["name": name])
                case .burn: return L10n.t("{name|은/는}\n이미 화상을 입고 있다!", ["name": name])
                case .paralysis: return L10n.t("{name|은/는}\n이미 마비되어 있다!", ["name": name])
                case .sleep: return L10n.t("{name|은/는}\n이미 잠들어 있다!", ["name": name])
                case .freeze: return L10n.t("그러나 실패했다!")
                }
            }
            let types = LocalAdvancedSupportEffects.effectiveTypes(target, conditions: conditions)
            if status == .poison && (types.contains("poison") || types.contains("steel")) || status == .burn && types.contains("fire") || status == .freeze && types.contains("ice") {
                return unaffected(name) //27
            }
            // This Soundproof check is deliberately not Mold Breaker-ignored in sub0018.
            if status == .sleep, target.ability?.identifier != "soundproof", own["uproar-turns"] != nil || conditions["uproar-turns"] != nil {
                return L10n.t("{name|은/는}\n소란스러워 잠들 수 없다!", ["name": name])
            }
            if target.status != nil { return L10n.t("그러나 실패했다!") } //796
        }
        if conditions["safeguard"] != nil { return L10n.t("{name|은/는}\n신비의부적으로 보호받고 있다!", ["name": name]) } //200
        return nil
    }

    static func conditionName(_ ailment: String) -> String {
        ailment == "confusion" ? L10n.t("혼란") : BattleStatus(rawValue: ailment)?.displayName ?? L10n.t("상태이상")
    }

    static func unaffected(_ name: String) -> String { L10n.t("{name}에게는\n효과가 없는 것 같다…", ["name": name]) }

    static func inflicted(_ ailment: String, name: String, toxic: Bool = false) -> String {
        switch ailment {
        case "poison": return toxic ? L10n.t("{name|은/는}\n맹독에 걸렸다!", ["name": name]) : L10n.t("{name|은/는}\n독에 걸렸다!", ["name": name]) //63/79
        case "sleep": return L10n.t("{name|은/는}\n잠들어 버렸다!", ["name": name]) //47
        case "paralysis": return L10n.t("{name|은/는} 마비되어\n기술이 나오기 어려워졌다!", ["name": name]) //120
        case "burn": return L10n.t("{name|은/는}\n화상을 입었다!", ["name": name]) //85
        case "freeze": return L10n.t("{name|은/는}\n얼어붙었다!", ["name": name]) //101
        case "confusion": return L10n.t("{name|은/는}\n혼란에 빠졌다!", ["name": name]) //156
        default: return L10n.t("그러나 실패했다!")
        }
    }
}
