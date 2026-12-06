import PetDomain

/// The Lounge's first-visit note, once per Mac (docs/specs/2026-12-01-lounge-one-room.md D7).
enum LoungeIntro {
    static var pages: [String] {
        [L10n.t("라운지에서 회복·PC·상점·BP 교환·통신을\n한 곳에서 이용해요."),
         // Spec 2026-12-06-lounge-intro-and-counter-mats: where things are, and that the guests have tips.
         L10n.t("오른쪽은 상점, 왼쪽은 BP 교환소예요.\nPC는 회복 카운터 옆에 있어요."),
         L10n.t("라운지 사람들에게 말을 걸면\n꿀팁이나 조언을 들을 수 있어요."),
         L10n.t("통신은 안쪽 카운터에서\n접수하면 문 안으로 들어가요."),
         L10n.t("라운지를 사용하고 싶지 않다면\n설정에서 끌 수 있어요.")]
    }
    /// v2 since the settings page joined (spec 2026-12-03-lounge-setting), v3 since the places and guests pages
    /// (spec 2026-12-06-lounge-intro-and-counter-mats): a Mac that saw an older note sees this once.
    static let seenKey = "lounge-intro-seen-v3"
}
