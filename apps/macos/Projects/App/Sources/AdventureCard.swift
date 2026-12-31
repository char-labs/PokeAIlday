import AppKit
import PetDomain
import PetPresentation
import SwiftUI
import UniformTypeIdentifiers

/// Only public game stats cross the rendering boundary. Never draw the trainer ID or a nickname.
struct AdventureCard {
    struct Opponent {
        let id: String
        let name: String?
        let cleared: Bool
    }

    let species: String
    let level: Int
    let registered: Int
    let johto: Set<JohtoGymBadge>
    let kanto: Set<GymBadge>
    let eliteFour: Int
    let opponents: [Opponent]

    init?(game: TrainerGame) {
        guard let pet = game.lead else { return nil }
        species = PokemonDisplayName.name(for: pet.name)
        level = pet.progression.profile.level
        registered = game.registeredSpeciesCount
        johto = Set(game.earnedJohtoBadges.map(\.badge))
        kanto = Set(game.earnedGymBadges.map(\.badge))
        eliteFour = JohtoBoss.league.filter { $0 != .lance && game.hasDefeated($0) }.count
        func opponent(_ id: String, _ name: String) -> Opponent {
            let cleared = game.defeatedSpecialTrainers.contains(id)
            let known = cleared || game.metSpecialTrainers.contains(id)
            return Opponent(id: id, name: known ? name : nil, cleared: cleared)
        }
        opponents = [JohtoBoss.lance, .silver].map { opponent($0.rawValue, $0.name) }
            + [SpecialTrainer.green, .red].map { opponent($0.rawValue, $0.name) }
    }

    @MainActor func png(sprite: NSImage, bundle: Bundle = .main) -> Data? {
        let art = AdventureAward(card: self, sprite: sprite, bundle: bundle)
            .frame(width: 600, height: 315)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: art)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}

private struct AdventureAward: View {
    let card: AdventureCard
    let sprite: NSImage
    let bundle: Bundle
    private let ink = Color(red: 0.08, green: 0.24, blue: 0.25)
    private let gold = Color(red: 0.78, green: 0.55, blue: 0.20)
    private let vermilion = Color(red: 0.65, green: 0.19, blue: 0.11)
    private let paper = Color(red: 1, green: 0.976, blue: 0.89)

    var body: some View {
        ZStack {
            frameArt
            label(L10n.t("모험 표창장"), 24).tracking(2).frame(width: 194).position(x: 300, y: 38)
            label(L10n.t("소중한 파트너와 함께 걸어온 모험을 기립니다."), 12, bold: false)
                .position(x: 300, y: 63)
            Image(nsImage: sprite).interpolation(.none).resizable().scaledToFit()
                .frame(width: 120, height: 120).position(x: 115, y: 129)
            label("\(card.species)  Lv.\(card.level)", 14).frame(width: 170).position(x: 115, y: 191)
            HStack(spacing: 28) {
                label("\(L10n.t("배지"))  \(card.johto.count + card.kanto.count) / 16", 14)
                label("\(L10n.t("포켓몬 도감"))  \(card.registered)", 14)
            }.foregroundStyle(vermilion).position(x: 387, y: 93)
            row("성도 배지", JohtoGymBadge.allCases, card.johto).position(x: 387, y: 133)
            row("관동 배지", GymBadge.allCases, card.kanto).position(x: 387, y: 177)
            VStack(spacing: 4) {
                label(L10n.t("사천왕"), 12)
                label("\(card.eliteFour) / 4", 16).foregroundStyle(vermilion)
            }.position(x: 76, y: 244)
            HStack(spacing: 0) {
                ForEach(card.opponents, id: \.id) { boss in
                    HStack(spacing: 0) {
                        if boss.name != nil {
                            asset("gym-front-\(boss.id)-0", size: 56)
                        } else {
                            asset("capture-pokeBall-00", size: 22).saturation(0).opacity(0.55).frame(width: 56)
                        }
                        VStack(spacing: 4) {
                            label(boss.name ?? L10n.t("미조우"), 12)
                            label(boss.name == nil ? "—" : boss.cleared ? L10n.t("격파") : L10n.t("도전 중"), 11)
                                .foregroundStyle(boss.cleared ? paper : ink)
                                .padding(.horizontal, 4).padding(.vertical, 1)
                                .background(boss.cleared ? vermilion : Color.clear)
                        }.frame(width: 56)
                    }
                }
            }.position(x: 346, y: 243)
            label("PokeAIlday   ·   pokeailday.com", 11).position(x: 300, y: 288)
        }.foregroundStyle(ink)
    }

    private func label(_ text: String, _ size: CGFloat, bold: Bool = true) -> some View {
        Text(verbatim: text).font(.custom(bold ? "Galmuri11-Bold" : "Galmuri11-Regular", fixedSize: size))
            .lineLimit(1).minimumScaleFactor(0.7)
    }

    private func row<T: RawRepresentable & Hashable>(_ region: String, _ badges: [T], _ earned: Set<T>) -> some View {
        HStack(spacing: 6) {
            VStack(spacing: 2) {
                label(L10n.t(region), 11).frame(width: 58)
                label("\(earned.count) / \(badges.count)", 12)
            }.frame(width: 80)
            ForEach(badges, id: \.self) { badge in
                ZStack {
                    if earned.contains(badge) {
                        asset("gym-badge-\(badge.rawValue)", size: 28)
                    } else {
                        Circle().fill(gold.opacity(0.12)).overlay(Circle().strokeBorder(gold.opacity(0.5)))
                    }
                }.frame(width: 30, height: 30)
            }
        }
    }

    private func asset(_ name: String, size: CGFloat) -> some View {
        Group {
            if let url = bundle.url(forResource: name, withExtension: "png"), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
            }
        }.frame(width: size, height: size)
    }

    private var frameArt: some View {
        Canvas { context, _ in
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color) {
                context.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(color))
            }
            func diamond(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
                var path = Path()
                path.addLines([CGPoint(x: x, y: y-r), CGPoint(x: x+r, y: y),
                               CGPoint(x: x, y: y+r), CGPoint(x: x-r, y: y)])
                context.fill(path, with: .color(color))
            }
            for (inset, color) in [(0, ink), (4, gold), (6, ink), (10, paper), (13, gold), (14, paper)] {
                let d = CGFloat(inset)
                box(d, d, 600-2*d, 315-2*d, color)
            }
            for x: CGFloat in [16, 584] {
                for y: CGFloat in [16, 299] {
                    let dx: CGFloat = x < 300 ? 1 : -1
                    let dy: CGFloat = y < 150 ? 1 : -1
                    box(x, y, dx*32, dy*2, gold)
                    box(x, y, dx*2, dy*32, gold)
                    diamond(x, y, 14, ink)
                    diamond(x, y, 10, gold)
                    diamond(x, y, 7, paper)
                    diamond(x, y, 4, vermilion)
                    diamond(x+dx*13, y+dy*13, 4, gold)
                }
            }
            for x: CGFloat in [52, 420] {
                box(x, 37, 128, 1, gold)
                box(x+22, 40, 84, 1, gold)
                diamond(x, 37.5, 3, gold)
                diamond(x+128, 37.5, 3, gold)
            }
            for x: CGFloat in [192, 408] {
                diamond(x, 38, 7, gold)
                diamond(x, 38, 4, vermilion)
            }
            // Paired sprigs around the partner, with a clear opening above the sprite.
            for side: CGFloat in [-1, 1] {
                var branch = context
                branch.translateBy(x: 115, y: 121)
                branch.scaleBy(x: side, y: 1)
                for step in 0...8 {
                    var leaf = branch
                    leaf.rotate(by: .degrees(Double(step) * 9 - 23))
                    leaf.translateBy(x: 65, y: 0)
                    for direction: CGFloat in [-1, 1] {
                        var blade = leaf
                        blade.rotate(by: .degrees(32 * direction))
                        blade.fill(Path(ellipseIn: CGRect(x: -2, y: -11, width: 4, height: 12)), with: .color(gold))
                    }
                }
            }
            box(32, 211, 536, 1, gold)
            box(32, 275, 536, 1, gold)
            for x: CGFloat in [32, 568] {
                diamond(x, 211.5, 4, gold)
                diamond(x, 275.5, 4, gold)
            }
            box(118, 224, 1, 39, gold)
            box(208, 92, 1, 96, gold)
            diamond(208.5, 92, 3, gold)
            diamond(208.5, 188, 3, gold)
        }
    }
}

extension TokenUsageStore {
    func saveAdventureCard() {
        guard let pet = game.lead, let card = AdventureCard(game: game) else { return }
        guard let sprite = HGSSBattleSpriteStore.image(name: pet.appearanceName, back: false, shiny: pet.isShiny),
              let data = card.png(sprite: sprite) else {
            NSApp.presentError(CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: L10n.t("모험 카드를 만들지 못했어요.")]))
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "PokeAIlday.png"
        panel.message = L10n.t("카드에는 대표 펫과 레벨, 도감 수, 배지와 보스 기록이 담겨요.")
        let path = L10n.language == .korean ? "/" : "/en/"
        if let url = URL(string: "https://pokeailday.com\(path)#github-pet") {
            panel.accessoryView = NSHostingView(rootView: Link(L10n.t("GitHub 펫 사용법"), destination: url).padding(8))
        }
        panel.beginAboveGamePanel { url in
            do { try data.write(to: url, options: .atomic) }
            catch { NSApp.presentError(error) }
        }
    }
}
