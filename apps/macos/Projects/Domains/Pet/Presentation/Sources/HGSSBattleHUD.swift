import PetDomain
import SwiftUI

struct HGSSBattleHUD: View {
    let pokemon: GamePokemon
    let isPlayer: Bool
    var languageOverride: AppLanguage? = nil
    var experienceFractionOverride: Double? = nil
    var levelOverride: Int? = nil
    private var language: AppLanguage { languageOverride ?? L10n.language }
    private var displayName: String { PokemonDisplayName.markedName(of: pokemon, language: language) }

    private let cream = Color(white: 0.92)
    private let outline = Color(red: 64 / 255, green: 72 / 255, blue: 64 / 255)
    private var height: CGFloat { isPlayer ? 96 : 64 }

    private func nameRow(compact: Bool) -> some View {
        let level = levelOverride ?? pokemon.progression.profile.level
        // A long name trades level size for name size. Below 1 the pixel art drops rows and looks squashed.
        let levelScale: CGFloat = compact ? 1 : 1.125
        return HStack(spacing: compact ? 2 : 4) {
            Group {
                if compact {
                    Text(displayName).font(HGSS.font(22)).hgssFit(minimumScale: 0.4) // long nicknames: HGSS shrinks rather than truncates the HUD name
                } else {
                    Text(displayName).font(HGSS.font(22)).lineLimit(1).fixedSize()
                }
            }
            .shadow(color: Color(white: 0.65), radius: 0, x: 2, y: 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            if pokemon.gender != .genderless {
                Text(pokemon.gender == .female ? "♀" : "♂")
                    .font(HGSS.font(20))
                    .foregroundStyle(pokemon.gender == .female ? Color(red: 0.90, green: 0.36, blue: 0.30) : Color(red: 0.30, green: 0.46, blue: 0.78))
                    .frame(width: 16)
            }
            HStack(spacing: 0) {
                HGSSPartyArtwork(name: "party-number-level")
                    .frame(width: 32, height: 16)
                HGSSPartyNumber(value: level)
            }
            .colorInvert().colorMultiply(Color(white: 0.65))
            .scaleEffect(levelScale, anchor: .trailing)
            // The original row reserves 76pt; the compact one only what the scaled digits cover.
            .frame(width: compact ? CGFloat(32 + 16 * String(max(0, level)).count) * levelScale : 76, height: 24, alignment: .trailing)
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                let outer = panel(height: isPlayer ? 86 : 64, inset: 0)
                context.fill(outer.offsetBy(dx: 0, dy: 4), with: .color(Color(white: 0.35)))
                context.fill(outer, with: .color(.white))
                context.fill(panel(height: isPlayer ? 86 : 64, inset: 2), with: .color(outline))
                context.fill(panel(height: isPlayer ? 86 : 64, inset: 4), with: .color(cream))
                context.clip(to: panel(height: isPlayer ? 86 : 64, inset: 4))
                context.fill(Path(CGRect(x: 0, y: 4, width: 256, height: 10)), with: .color(Color(white: 0.35)))
                context.fill(Path(CGRect(x: 0, y: 48, width: 256, height: height)), with: .color(Color(white: 0.76)))
                context.fill(Path(CGRect(x: 0, y: 48, width: 256, height: 2)), with: .color(.white))

            }
            // A name that fits keeps the original row. A longer one pushes the gender mark right against
            // the level and shrinks only as far as it must, so a 10-character nickname is never cut.
            ViewThatFits(in: .horizontal) {
                nameRow(compact: false)
                // The compact row also takes the free strip left of the name (16pt for the player, 6pt for the opponent).
                Color.clear.overlay(alignment: .trailing) {
                    nameRow(compact: true).frame(width: 216)
                }
            }
            .frame(width: isPlayer ? 200 : 210, height: 26)
            .offset(x: isPlayer ? 48 : 18, y: isPlayer ? 18 : 14)
            healthBar.offset(x: isPlayer ? 116 : 70, y: isPlayer ? 46 : 44)
            if pokemon.hp <= 0 || pokemon.status != nil {
                HGSSStatusBadge(status: pokemon.status, fainted: pokemon.hp <= 0, language: language)
                    .offset(x: isPlayer ? 32 : 10, y: isPlayer ? 46 : 44)
            }
            if isPlayer {
                HStack(spacing: 0) {
                    HGSSPartyNumber(value: max(0, pokemon.hp))
                    HGSSPartyArtwork(name: "party-number-slash").frame(width: 16, height: 16)
                    HGSSPartyNumber(value: max(0, pokemon.maxHP))
                }
                .colorInvert().colorMultiply(Color(white: 0.65))
                .scaleEffect(1.125)
                .frame(width: 128, height: 18)
                .background(Color(white: 0.92))
                .clipShape(HGSSFrame(radius: 2, insetAmount: 0))
                .offset(x: 120, y: 64)
                Canvas { context, _ in
                    let rail = CGRect(x: 0, y: 0, width: 208, height: 12)
                    context.fill(HGSSFrame(radius: 2, insetAmount: 0).path(in: rail), with: .color(.white))
                    context.fill(Path(CGRect(x: 2, y: 0, width: 204, height: 10)), with: .color(Color(white: 0.30)))
                    context.fill(Path(CGRect(x: 4, y: 2, width: 200, height: 6)), with: .color(Color(white: 0.48)))
                    context.fill(Path(CGRect(x: 4, y: 2, width: 200, height: 2)), with: .color(Color(white: 0.70)))
                    context.fill(Path(CGRect(x: 4, y: 8, width: 200, height: 2)), with: .color(Color(white: 0.82)))
                    let width = experienceFractionOverride.map { Int(floor(min(1, max(0, $0)) * 100)) * 2 } ?? HGSSBattleHUDMetrics.experiencePixels(pokemon, width: 100) * 2
                    if width > 0 {
                        context.fill(Path(CGRect(x: 4, y: 2, width: width, height: 6)), with: .color(Color(red: 48 / 255, green: 112 / 255, blue: 224 / 255)))
                        context.fill(Path(CGRect(x: 4, y: 2, width: width, height: 2)), with: .color(Color(red: 128 / 255, green: 184 / 255, blue: 248 / 255)))
                        context.fill(Path(CGRect(x: 4, y: 6, width: width, height: 2)), with: .color(Color(red: 40 / 255, green: 88 / 255, blue: 184 / 255)))
                    }
                }
                .frame(width: 208, height: 12)
                .offset(x: 44, y: 84)
            }
        }
        .foregroundStyle(outline)
        .frame(width: 256, height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let health = isPlayer ? L10n.t("체력 {hp}, 최대 {maxHP}", ["hp": "\(pokemon.hp)", "maxHP": "\(pokemon.maxHP)"]) : L10n.t("체력 {percent}퍼센트", ["percent": "\(Int(Double(max(0, pokemon.hp)) / Double(max(1, pokemon.maxHP)) * 100))"])
        let name = PokemonDisplayName.name(of: pokemon, language: language)
        let accessibleName = pokemon.isShiny ? L10n.t("색이 다른 {pokemon}", in: language, ["pokemon": name]) : name
        return L10n.t("{pokemon}, 레벨 {level}, {health}, {status}", ["pokemon": accessibleName, "level": "\(pokemon.progression.profile.level)",
                                                                "health": health, "status": pokemon.status?.displayName ?? L10n.t("정상")])
    }

    private var healthBar: some View {
        ZStack(alignment: .leading) {
            Canvas { context, _ in
                context.fill(Path(CGRect(x: 0, y: 0, width: 134, height: 16)), with: .color(Color(white: 0.55)))
                context.fill(Path(CGRect(x: 2, y: 2, width: 130, height: 12)), with: .color(Color(white: 0.28)))
                context.fill(Path(CGRect(x: 32, y: 4, width: 98, height: 10)), with: .color(Color(white: 0.70)))
                context.fill(Path(CGRect(x: 34, y: 4, width: 96, height: 8)), with: .color(.white))
                let width = HGSSBattleHUDMetrics.healthPixels(current: pokemon.hp, maximum: pokemon.maxHP) * 2
                if width > 0 {
                    context.fill(Path(CGRect(x: 34, y: 4, width: width, height: 8)), with: .color(healthColor))
                    context.fill(Path(CGRect(x: 34, y: 4, width: width, height: 2)), with: .color(.white.opacity(0.4)))
                }
            }
            Canvas { context, _ in
                // Bold, integer-pixel HP: lettering matching the narrow original label.
                let rows = ["101011100", "101010101", "111011100", "101010001", "101010000"]
                for (y, row) in rows.enumerated() {
                    for (x, cell) in row.enumerated() where cell == "1" {
                        let rect = CGRect(x: 2 + x * 3, y: 2 + y * 3, width: 3, height: 3)
                        context.fill(Path(rect), with: .color(Color(red: 1, green: 0.84, blue: 0.20)))
                    }
                }
            }
            .frame(width: 32, height: 20)
        }
        .frame(width: 134, height: 20)
        .clipShape(HGSSFrame(radius: HGSS.Radius.bar, insetAmount: 0))
    }

    private var healthColor: Color {
        switch HGSSBattleHUDMetrics.healthTier(current: pokemon.hp, maximum: pokemon.maxHP) {
        case .green: Color(red: 72 / 255, green: 208 / 255, blue: 88 / 255)
        case .yellow: Color(red: 248 / 255, green: 200 / 255, blue: 48 / 255)
        case .red: Color(red: 248 / 255, green: 88 / 255, blue: 56 / 255)
        }
    }

    private func panel(height: CGFloat, inset: CGFloat) -> Path {
        // HGSS panels taper toward the battlefield; the lower tip stays on the pixel grid.
        let points: [CGPoint] = [
            CGPoint(x: 0, y: 0), CGPoint(x: 232, y: 0),
            CGPoint(x: 236, y: 4), CGPoint(x: 244, y: height - 10),
            CGPoint(x: 256, y: height - 4), CGPoint(x: 256, y: height),
            CGPoint(x: 0, y: height),
        ]
        return Path { path in
            for (index, point) in points.enumerated() {
                let x = inset + point.x * (256 - inset * 2) / 256
                let y = inset + point.y * (height - inset * 2) / height
                let mapped = CGPoint(x: isPlayer ? 256 - x : x, y: y)
                if index == 0 { path.move(to: mapped) } else { path.addLine(to: mapped) }
            }
            path.closeSubpath()
        }
    }
}

struct HGSSBattleMessageBox: View {
    let text: String
    var showsContinue = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for (rect, color) in [
                    (CGRect(x: 0, y: 0, width: 512, height: 96), Color(white: 0.22)),
                    (CGRect(x: 4, y: 4, width: 504, height: 88), Color(red: 216 / 255, green: 192 / 255, blue: 112 / 255)),
                    (CGRect(x: 6, y: 6, width: 500, height: 84), Color(white: 0.42)),
                    (CGRect(x: 14, y: 10, width: 484, height: 76), Color.white),
                ] {
                    context.fill(HGSSFrame(radius: 2, insetAmount: 0).path(in: rect), with: .color(color))
                }
            }
            Text(HGSS.dialogueLines(text)).hgssDialogue(window: true).lineLimit(2)
                .frame(width: 440, height: 64, alignment: .topLeading)
                .offset(x: 24, y: 16)
            if showsContinue {
                Text("▼").font(HGSS.text(.secondary)).foregroundStyle(HGSS.ink)
                    .offset(x: 480, y: 64)
            }
        }
        .frame(width: 512, height: 96)
        .background(Color(white: 0.22))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// Shared 24×10 DS-pixel status plate. Healthy Pokémon do not render a plate.
struct HGSSStatusBadge: View {
    static let size = CGSize(width: 48, height: 20)
    let status: BattleStatus?
    var fainted = false
    var language = L10n.language

    /// Each language may supply plate abbreviations (`status-badge` context); English uses HGSS's.
    private var label: String {
        if fainted { return L10n.t("기절", in: language, context: "status-badge") }
        guard let status else { return "" }
        return switch status {
        case .sleep: L10n.t("잠듦", in: language, context: "status-badge")
        case .freeze: L10n.t("얼음", in: language, context: "status-badge")
        case .paralysis: L10n.t("마비", in: language, context: "status-badge")
        case .burn: L10n.t("화상", in: language, context: "status-badge")
        case .poison: L10n.t("독", in: language, context: "status-badge")
        }
    }
    private var color: Color {
        if fainted { return Color(red: 0.60, green: 0.24, blue: 0.20) }
        switch status {
        case .poison: return Color(red: 0.55, green: 0.24, blue: 0.66)
        case .paralysis: return Color(red: 0.48, green: 0.30, blue: 0.02)
        case .burn: return Color(red: 0.75, green: 0.23, blue: 0.13)
        case .freeze: return Color(red: 0.12, green: 0.38, blue: 0.52)
        case .sleep: return Color(white: 0.32)
        case nil: return .clear
        }
    }
    var body: some View {
        if fainted || status != nil {
            Text(label).font(.custom("Galmuri9", fixedSize: 18))
                .foregroundStyle(.white)
                .frame(width: Self.size.width, height: Self.size.height)
                .background(color)
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.35)).frame(height: 2) }
                .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.25)).frame(height: 2) }
                .clipShape(HGSSFrame(radius: 2, insetAmount: 0))
                .accessibilityLabel(fainted ? L10n.t("기절") : status?.displayName ?? "")
        }
    }
}
