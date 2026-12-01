import PetDomain

/// The Lounge's first-visit note, once per Mac (docs/specs/2026-12-01-lounge-one-room.md D7).
enum LoungeIntro {
    static var pages: [String] {
        [L10n.t("라운지에서 회복·PC·상점·BP 교환·통신을\n한 곳에서 이용해요."),
         L10n.t("통신은 안쪽 카운터에서\n접수하면 문 안으로 들어가요.")]
    }
    /// The key the wayfinding note used: a Mac that saw it does not see this one (spec constraints).
    static let seenKey = "lounge-intro-seen-v1"
}
