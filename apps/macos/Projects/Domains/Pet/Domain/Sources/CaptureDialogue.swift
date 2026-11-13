/// HGSS msg0197: use857, escape863–866, capture867.
/// Korean wording is verified separately against recorded gameplay where available.
public enum CaptureDialogue {
    public static func use(_ ball: InventoryItem) -> String {
        L10n.t("{ball|을/를} 썼다!", ["ball": ball.displayName])
    }

    public static func result(_ result: CaptureResolution, pokemon: String) -> String {
        if result.success { return L10n.t("신난다!\n{pokemon|을/를} 붙잡았다!", ["pokemon": PokemonDisplayName.name(for: pokemon)]) }
        switch result.shakes {
        case 0: return L10n.t("안돼! 포켓몬이\n볼에서 나와버렸다!")
        case 1: return L10n.t("아쉽다!")
        // IDs865/866: semantic translation; Korean original wording not yet verified.
        case 2: return L10n.t("아깝다!\n조금만 더 하면 잡을 수 있었는데!")
        default: return L10n.t("분하다!\n조금만 더 하면 됐는데!")
        }
    }
}
