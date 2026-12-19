import PetDomain
import SwiftUI

/// One layer of the HGSS Trainer Card artwork (`scripts/export-hgss-trainer-card-artwork.py`), drawn at DS pixel size.
struct HGSSTrainerCardArt: View {
    let name: String
    @Environment(\.hgssAssetBundle) private var bundle

    static func image(_ name: String, bundle: Bundle) -> NSImage? {
        (bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSTrainerCardArtwork")
            ?? bundle.url(forResource: name, withExtension: "png")).flatMap(NSImage.init(contentsOf:))
    }

    var body: some View {
        if let image = Self.image(name, bundle: bundle) {
            Image(nsImage: image).resizable().interpolation(.none)
        } else {
            Color.clear
        }
    }
}

/// HGSS Trainer Card (NARC a/0/4/9) on one menu-sized screen: the card, or the League Badges case from its button.
/// Layers are full 256×192 exports, so they stack at the original positions. Rows follow the card's printed bands;
/// labels are msg_0727 (ID No., NAME, MONEY, POKéDEX, SCORE, ADVENTURE STARTED). SCORE shows the badge count.
struct HGSSTrainerCardScreen: View {
    let game: TrainerGame
    let trainer: TrainerProfile
    let onEdit: () -> Void
    let onClose: () -> Void
    @State private var showsBack: Bool
    @State private var cursor: Int
    @State private var showsBadges: Bool
    @State private var squeeze: CGFloat = 1
    @State private var flipping = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hgssAssetBundle) private var bundle

    static let flipHalf = 0.14

    init(game: TrainerGame, trainer: TrainerProfile, startsOnBack: Bool = false, startsOnBadges: Bool = false,
         onEdit: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.game = game
        self.trainer = trainer
        self.onEdit = onEdit
        self.onClose = onClose
        _showsBack = State(initialValue: startsOnBack)
        _showsBadges = State(initialValue: startsOnBadges)
        _cursor = State(initialValue: startsOnBadges ? 1 : 0)
    }

    static let ink = Color(red: 72 / 255, green: 72 / 255, blue: 80 / 255)
    static let shadow = Color(red: 208 / 255, green: 160 / 255, blue: 150 / 255)

    static func badgeCount(_ game: TrainerGame) -> Int { game.earnedGymBadges.count + game.earnedJohtoBadges.count }

    /// The card prints dates like the original ("--- --, ----" until the day exists).
    static func dateText(_ date: Date?) -> String {
        guard let date else { return "--- --, ----" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: GameText.isTranslated() ? "en_US" : "ko_KR")
        formatter.dateFormat = GameText.isTranslated() ? "MMM d, yyyy" : "yyyy. M. d."
        return formatter.string(from: date)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HGSSTrainerCardArt(name: "lower-background")
            if showsBadges { badgeCase } else { card }
            controls
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .light)
        .gameKeyboard(priority: 20) { key in
            switch key {
            case .confirm: select(cursor)
            case .left: cursor = max(1, cursor - 1)
            case .right: cursor = cursor == 0 ? 1 : min(3, cursor + 1)
            case .up: if !showsBadges { cursor = 0 }
            case .down: if cursor == 0 { cursor = 1 }
            case .cancel, .back: onClose()
            default: return false
            }
            return true
        }
    }

    /// 0 the card (flip), 1 badges/card, 2 change, 3 back.
    private func select(_ index: Int) {
        switch index {
        case 0: flip()
        case 1: showsBadges.toggle(); cursor = 1
        case 2: onEdit()
        default: onClose()
        }
    }

    /// The original turns the card by squeezing it to an edge and opening the other side.
    private func flip() {
        guard !flipping else { return }
        guard !reduceMotion else { showsBack.toggle(); return }
        flipping = true
        withAnimation(.easeIn(duration: Self.flipHalf)) { squeeze = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.flipHalf) {
            showsBack.toggle()
            withAnimation(.easeOut(duration: Self.flipHalf)) { squeeze = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.flipHalf) { flipping = false }
        }
    }

    // MARK: Card

    private var card: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if showsBack {
                    HGSSTrainerCardArt(name: "card-back-0")
                    row(L10n.t("배지를 모두 모은 때"), Self.dateText(game.allBadgesEarnedAt), x: 22, y: 9, right: 242)
                    row(L10n.t("첫 배지를 받은 때"), Self.dateText(game.firstBadgeEarnedAt), x: 22, y: 25, right: 242)
                    linkBattlesRow
                } else {
                    HGSSTrainerCardArt(name: "card-front-0")
                    HGSSTrainerCardArt(name: trainer.appearance == .male ? "card-trainer-male" : "card-trainer-female")
                    row("ID No.", trainer.idText, x: 14, y: 24, right: 114)
                    row(L10n.t("이름"), trainer.name, x: 134, y: 24, right: 242)
                    row(L10n.t("용돈"), L10n.t("{money}원", ["money": "\(game.money)"]), x: 14, y: 49, right: 154)
                    row(L10n.t("포켓몬 도감"), "\(game.registeredSpeciesCount)", x: 14, y: 73, right: 154)
                    row(L10n.t("배지"), "\(Self.badgeCount(game))", x: 14, y: 105, right: 154)
                    row(L10n.t("모험을 시작한 때"), Self.dateText(game.adventureStartedAt), x: 14, y: 145, right: 242)
                }
            }
            .frame(width: 512, height: 384, alignment: .topLeading)
            .scaleEffect(x: squeeze, y: 1)
            Button(action: flip) { Color.clear.frame(width: 512, height: 336).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .onHover { if $0 { cursor = 0 } }
                .accessibilityLabel(L10n.t("카드를 뒤집기"))
            if cursor == 0 {
                HGSSFrame(radius: 6).stroke(Color.white, lineWidth: 2).frame(width: 504, height: 328).offset(x: 4, y: 4)
                    .allowsHitTesting(false)
            }
        }
    }

    /// The strip under the card (the card ends at y 168): the flip hint and the three buttons.
    private var controls: some View {
        HStack(spacing: 8) {
            if !showsBadges {
                Text(L10n.t("카드를 클릭하면 뒤집혀요.")).font(HGSS.font(HGSS.ds(9))).foregroundStyle(Color.white)
                    .shadow(color: Self.ink, radius: 0, x: 2, y: 2).hgssFit()
            }
            Spacer(minLength: 0)
            ForEach(Array([showsBadges ? L10n.t("카드") : L10n.t("배지"), L10n.t("이름 바꾸기", context: "trainer-card"), L10n.t("돌아가기")].enumerated()), id: \.offset) { index, title in
                Button(title) { select(index + 1) }
                    .buttonStyle(HGSSButtonStyle(selected: cursor == index + 1, minimumHeight: HGSS.ds(18)))
                    .onHover { if $0 { cursor = index + 1 } }
            }
        }
        .frame(width: 496, height: 40).offset(x: 8, y: 340)
    }

    /// A label at the left of a printed band and its value right-aligned to the band's end (DS pixels).
    private func row(_ label: String, _ value: String, x: CGFloat, y: CGFloat, right: CGFloat) -> some View {
        HStack(spacing: 8) {
            text(label)
            Spacer(minLength: 0)
            text(value)
        }
        .hgssFit()
        .frame(width: HGSS.ds(right - x), height: HGSS.ds(14))
        .offset(x: HGSS.ds(x), y: HGSS.ds(y))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label) \(value)")
        .allowsHitTesting(false)
    }

    /// The LINK BATTLES band: window 9 of overlay_trainer_card_main (tile 2, 8) prints "W" at +112 with the wins right
    /// to +160 and "L" at +176 with the losses right to +224, each capped at 9999 (ov51_021E7208, sub_020693AC).
    /// Moved by the same +2 as this side's value column; the label stays in this side's label column.
    private var linkBattlesRow: some View {
        let totals = game.linkBattleTotals
        let label = L10n.t("통신 배틀"), win = L10n.t("승"), loss = L10n.t("패")
        let wins = "\(min(totals.wins, 9999))", losses = "\(min(totals.losses, 9999))"
        return ZStack(alignment: .topLeading) {
            text(label).hgssFit().frame(width: HGSS.ds(104), alignment: .leading).offset(x: HGSS.ds(22))
            text(win).offset(x: HGSS.ds(130))
            text(wins).frame(width: HGSS.ds(36), alignment: .trailing).offset(x: HGSS.ds(142))
            text(loss).offset(x: HGSS.ds(194))
            text(losses).frame(width: HGSS.ds(36), alignment: .trailing).offset(x: HGSS.ds(206))
        }
        .frame(height: HGSS.ds(14))
        .offset(y: HGSS.ds(65))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(win) \(wins) \(loss) \(losses)")
        .allowsHitTesting(false)
    }

    private func text(_ value: String) -> some View {
        Text(value).font(HGSS.font(HGSS.ds(11))).foregroundStyle(Self.ink)
            .shadow(color: Self.shadow, radius: 0, x: 2, y: 2)
    }

    // MARK: Badge case

    /// The title (y 0…16) and the Kanto strip (y 104…192) of screen 52, with the strip moved up under the title.
    /// Once the Johto Gyms open, the Johto strip (y 16…104) and the Kanto strip stack from the top instead: the title
    /// makes way so the Kanto cells end above the buttons at 1× pixels.
    private var badgeCase: some View {
        ZStack(alignment: .topLeading) {
            if game.johtoGymsUnlocked() {
                HGSSTrainerCardArt(name: "badge-case-johto-kanto").frame(width: 512, height: 384)
                    .offset(y: -32).frame(width: 512, height: 352, alignment: .top).clipped()
                ForEach(Array(JohtoGymBadge.allCases.enumerated()), id: \.element) { index, badge in
                    badgeSlot(image: "gym-badge-\(badge.rawValue)", name: badge.displayName,
                              earnedAt: game.earnedJohtoBadges.first { $0.badge == badge }?.earnedAt, index: index, top: 6)
                }
                ForEach(Array(GymBadge.allCases.enumerated()), id: \.element) { index, badge in
                    badgeSlot(image: "gym-badge-\(badge.rawValue)", name: badge.displayName,
                              earnedAt: game.earnedGymBadges.first { $0.badge == badge }?.earnedAt, index: index, top: 94)
                }
            } else {
                HGSSTrainerCardArt(name: "badge-case-johto-kanto").frame(width: 512, height: 384)
                    .offset(y: -208).frame(width: 512, height: 176, alignment: .top).clipped().offset(y: 32)
                HGSSTrainerCardArt(name: "badge-case-johto-kanto").frame(width: 512, height: 384)
                    .frame(width: 512, height: 32, alignment: .top).clipped()
                ForEach(Array(GymBadge.allCases.enumerated()), id: \.element) { index, badge in
                    badgeSlot(image: "gym-badge-\(badge.rawValue)", name: badge.displayName,
                              earnedAt: game.earnedGymBadges.first { $0.badge == badge }?.earnedAt, index: index, top: 22)
                }
            }
        }
    }

    /// Screen 52 face cells: 40×36 at (56 + 48·column, 22 + 40·row) for Johto and 110 + 40·row for Kanto, `top` being
    /// that first row after the strips move. An earned badge sits on the lower right of its Gym Leader's cell.
    private func badgeSlot(image: String, name: String, earnedAt: Date?, index: Int, top: Int) -> some View {
        let x = HGSS.ds(CGFloat(56 + 48 * (index % 4))), y = HGSS.ds(CGFloat(top + 40 * (index / 4)))
        return Group {
            if earnedAt != nil, let url = bundle.url(forResource: image, withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.none).frame(width: 48, height: 48)
                    .frame(width: 80, height: 72, alignment: .bottomTrailing)
            } else {
                Color.clear.frame(width: 80, height: 72)
            }
        }
        .offset(x: x, y: y)
        .accessibilityElement()
        .accessibilityLabel(earnedAt.map { L10n.t("{badge}, {date}", ["badge": name, "date": Self.dateText($0)]) }
            ?? L10n.t("{badge}, 아직 없음", ["badge": name]))
    }
}
