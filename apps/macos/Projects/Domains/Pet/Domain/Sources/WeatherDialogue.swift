/// Weather pages following msg_0197 800-812 and 285. Korean wording is not verified against the Korean ROM.
public enum WeatherDialogue {
    public static func starts(_ kind: String) -> String {
        switch kind {
        case "rain": return "비가 내리기 시작했다!"
        case "sun": return "햇살이 강해졌다!"
        case "sandstorm": return "모래바람이 불기 시작했다!"
        case "hail": return "싸라기눈이 내리기 시작했다!"
        default: return "날씨가 바뀌었다!"
        }
    }

    public static func continues(_ kind: String) -> String {
        switch kind {
        case "rain": return "비가 계속 내리고 있다!"
        case "sun": return "햇살이 강하다!"
        case "sandstorm": return "모래바람이 불고 있다!"
        case "hail": return "싸라기눈이 내리고 있다!"
        default: return "날씨의 효과가 계속되고 있다."
        }
    }

    public static func ends(_ kind: String) -> String {
        switch kind {
        case "rain": return "비가 그쳤다!"
        case "sun": return "햇살이 약해졌다!"
        case "sandstorm": return "모래바람이 가라앉았다!"
        case "hail": return "싸라기눈이 그쳤다!"
        default: return "날씨가 원래대로 돌아왔다!"
        }
    }

    /// msg_0197_00285 "{1} is buffeted by the {0}!"
    public static func buffets(_ kind: String, pokemon: String) -> String {
        "\(BattleWeatherState(kind: kind, remainingTurns: 1).displayName)이 \(LearningText.object(pokemon)) 덮쳤다!"
    }
}
