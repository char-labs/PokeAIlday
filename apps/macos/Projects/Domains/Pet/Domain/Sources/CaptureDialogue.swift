/// HGSS msg0197: use857, escape863–866, capture867.
/// Korean wording is verified separately against recorded gameplay where available.
public enum CaptureDialogue {
    public static func use(_ ball: InventoryItem) -> String {
        "\(LearningText.object(ball.displayName)) 썼다!"
    }

    public static func result(_ result: CaptureResolution, pokemon: String) -> String {
        if result.success { return "신난다!\n\(LearningText.object(PokemonDisplayName.name(for: pokemon))) 붙잡았다!" }
        switch result.shakes {
        case 0: return "안돼! 포켓몬이\n볼에서 나와버렸다!"
        case 1: return "아쉽다!"
        // IDs865/866: semantic translation; Korean original wording not yet verified.
        case 2: return "아깝다!\n조금만 더 하면 잡을 수 있었는데!"
        default: return "분하다!\n조금만 더 하면 됐는데!"
        }
    }
}
