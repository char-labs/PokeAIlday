import PetDomain
import SwiftUI

struct HGSSBattleHUD: View {
    let pokemon: GamePokemon
    let isPlayer: Bool

    private let cream = Color(red: 248 / 255, green: 248 / 255, blue: 216 / 255)
    private let outline = Color(red: 64 / 255, green: 72 / 255, blue: 64 / 255)
    private var height: CGFloat { isPlayer ? 96 : 64 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                let outer = panel(height: height - 6, inset: 0)
                context.fill(outer.offsetBy(dx: 0, dy: 6), with: .color(Color(red: 104 / 255, green: 112 / 255, blue: 104 / 255)))
                context.fill(outer, with: .color(outline))
                context.fill(panel(height: height - 6, inset: 4), with: .color(cream))
                // Two logical-pixel highlights/shadows, never a rounded modern card.
                context.fill(Path(CGRect(x: isPlayer ? 22 : 6, y: 4, width: isPlayer ? 230 : 224, height: 2)), with: .color(.white))
                context.fill(Path(CGRect(x: isPlayer ? 8 : 20, y: height - 12, width: 228, height: 2)), with: .color(Color(red: 184 / 255, green: 184 / 255, blue: 152 / 255)))
            }
            Text(PokemonDisplayName.name(for: pokemon.name))
                .font(HGSS.text(.secondary))
                .lineLimit(1).truncationMode(.tail)
                .frame(width: 140, height: 24, alignment: .leading)
                .offset(x: isPlayer ? 30 : 18, y: 6)
            Text("Lv\(pokemon.progression.profile.level)")
                .font(HGSS.text(.secondary))
                .frame(width: 66, height: 24, alignment: .trailing)
                .offset(x: 174, y: 6)
            healthBar.offset(x: 106, y: 34)
            if let status = pokemon.status {
                Text(status.displayName)
                    .font(HGSS.font(12, bold: true)).foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(width: 56, height: 18)
                    .background(Color(red: 176 / 255, green: 96 / 255, blue: 96 / 255))
                    .offset(x: isPlayer ? 32 : 20, y: 34)
            }
            if isPlayer {
                Text("\(max(0, pokemon.hp))/\(max(0, pokemon.maxHP))")
                    .font(HGSS.text(.secondary)).monospacedDigit()
                    .frame(width: 144, height: 24, alignment: .trailing)
                    .offset(x: 96, y: 52)
                Text("EXP").font(HGSS.font(10, bold: true))
                    .foregroundStyle(Color(red: 56 / 255, green: 104 / 255, blue: 176 / 255))
                    .frame(width: 28, height: 12).offset(x: 12, y: 78)
                Canvas { context, _ in
                    context.fill(Path(CGRect(x: 0, y: 0, width: 196, height: 8)), with: .color(outline))
                    context.fill(Path(CGRect(x: 2, y: 2, width: 192, height: 4)), with: .color(Color(red: 176 / 255, green: 184 / 255, blue: 168 / 255)))
                    let width = HGSSBattleHUDMetrics.experiencePixels(pokemon) * 2
                    if width > 0 {
                        context.fill(Path(CGRect(x: 2, y: 2, width: width, height: 4)), with: .color(Color(red: 64 / 255, green: 152 / 255, blue: 248 / 255)))
                        context.fill(Path(CGRect(x: 2, y: 2, width: width, height: 2)), with: .color(Color(red: 128 / 255, green: 208 / 255, blue: 248 / 255)))
                    }
                }
                .frame(width: 196, height: 8)
                .clipShape(HGSSFrame(radius: HGSS.Radius.bar, insetAmount: 0)).offset(x: 44, y: 80)
            }
        }
        .foregroundStyle(outline)
        .frame(width: 256, height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let health = isPlayer ? "체력 \(pokemon.hp), 최대 \(pokemon.maxHP)" : "체력 \(Int(Double(max(0, pokemon.hp)) / Double(max(1, pokemon.maxHP)) * 100))퍼센트"
        return "\(PokemonDisplayName.name(for: pokemon.name)), 레벨 \(pokemon.progression.profile.level), \(health), \(pokemon.status?.displayName ?? "정상")"
    }

    private var healthBar: some View {
        ZStack(alignment: .leading) {
            Canvas { context, _ in
                context.fill(Path(CGRect(x: 0, y: 0, width: 134, height: 16)), with: .color(outline))
                context.fill(Path(CGRect(x: 32, y: 2, width: 100, height: 12)), with: .color(.white))
                context.fill(Path(CGRect(x: 34, y: 4, width: 96, height: 8)), with: .color(Color(red: 64 / 255, green: 72 / 255, blue: 72 / 255)))
                let width = HGSSBattleHUDMetrics.healthPixels(current: pokemon.hp, maximum: pokemon.maxHP) * 2
                if width > 0 {
                    context.fill(Path(CGRect(x: 34, y: 4, width: width, height: 8)), with: .color(healthColor))
                    context.fill(Path(CGRect(x: 34, y: 4, width: width, height: 2)), with: .color(.white.opacity(0.7)))
                }
            }
            Text("HP").font(HGSS.font(14, bold: true)).foregroundStyle(Color(red: 248 / 255, green: 200 / 255, blue: 48 / 255))
                .frame(width: 30, height: 16)
        }
        .frame(width: 134, height: 16)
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
        let points: [CGPoint]
        if isPlayer {
            points = [CGPoint(x: 20 + inset, y: inset), CGPoint(x: 256 - inset, y: inset),
                      CGPoint(x: 256 - inset, y: height - inset), CGPoint(x: inset, y: height - inset),
                      CGPoint(x: inset, y: 20 + inset)]
        } else {
            points = [CGPoint(x: inset, y: inset), CGPoint(x: 232 - inset, y: inset),
                      CGPoint(x: 252 - inset, y: 20), CGPoint(x: 252 - inset, y: height - inset),
                      CGPoint(x: 20 + inset, y: height - inset), CGPoint(x: inset, y: height - 20)]
        }
        return Path { path in
            path.addLines(points)
            path.closeSubpath()
        }
    }
}

struct HGSSBattleMessageBox: View {
    let text: String

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for (rect, color) in [
                    (CGRect(x: 0, y: 0, width: 512, height: 96), Color(red: 64 / 255, green: 72 / 255, blue: 64 / 255)),
                    (CGRect(x: 4, y: 4, width: 504, height: 88), Color(red: 192 / 255, green: 144 / 255, blue: 32 / 255)),
                    (CGRect(x: 6, y: 6, width: 500, height: 84), Color(red: 248 / 255, green: 216 / 255, blue: 96 / 255)),
                    (CGRect(x: 10, y: 10, width: 492, height: 76), Color.white),
                ] {
                    context.fill(HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0).path(in: rect), with: .color(color))
                }
            }
            Text(text).font(HGSS.text()).foregroundStyle(HGSS.ink)
                .lineLimit(2).lineSpacing(2)
                .shadow(color: HGSS.slate.opacity(0.4), radius: 0, x: 2, y: 2)
                .frame(width: 464, height: 64, alignment: .topLeading)
                .offset(x: 24, y: 16)
        }
        .frame(width: 512, height: 96)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}
