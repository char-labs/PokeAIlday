import PetDomain
import SwiftUI

/// Small name and EXP bar drawn under the desktop pet, in the pet's unscaled surface.
struct PetNameplate: View {
    let pokemon: GamePokemon
    let showsName: Bool
    let showsExperience: Bool

    static let nameHeight: CGFloat = 11
    static let barHeight: CGFloat = 5
    static let barWidth: CGFloat = 64

    /// The desktop sprite sits this far below the surface centre: 8pt plus the whole alert headroom
    /// (half moves the centre, half the sprite), so the sprite keeps its distance from the bottom edge.
    static let spriteDrop: CGFloat = 8 + PetSurfaceMetrics.alertHeadroom / 2
    static let footGap: CGFloat = 4
    static let bottomMargin: CGFloat = 2

    static func height(showsName: Bool, showsExperience: Bool) -> CGFloat {
        (showsName ? nameHeight : 0) + (showsExperience ? barHeight : 0) + (showsName && showsExperience ? 1 : 0)
    }

    /// The nameplate sits just under the sprite's visible feet instead of the window bottom, so small
    /// sprites keep their name close. Only when it would run off the surface does the sprite move up.
    static func placement(footY: CGFloat, height: CGFloat, surfaceHeight: CGFloat) -> (spriteLift: CGFloat, top: CGFloat) {
        guard height > 0 else { return (0, surfaceHeight) }
        let top = footY + footGap
        let overflow = max(0, top + height - (surfaceHeight - bottomMargin))
        return (overflow, top - overflow)
    }

    /// Where the lowest opaque row of a sprite lands after `scaledToFit` into `canvas`, `scaleEffect(scale)`
    /// around the canvas centre, and centring the canvas in the surface moved down by `offset`.
    static func footY(imageSize: CGSize, footRow: CGFloat, scale: CGFloat, canvas: CGSize,
                      surfaceHeight: CGFloat, offset: CGFloat) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return surfaceHeight / 2 + canvas.height / 2 + offset }
        let fit = min(canvas.width / imageSize.width, canvas.height / imageSize.height)
        let imageTop = (canvas.height - imageSize.height * fit) / 2
        let centre = canvas.height / 2
        let foot = centre + (imageTop + footRow * fit - centre) * scale
        return (surfaceHeight - canvas.height) / 2 + offset + foot
    }

    var body: some View {
        VStack(spacing: 1) {
            if showsName {
                Text(PokemonDisplayName.name(of: pokemon, language: L10n.language))
                    .font(.custom("Galmuri9", fixedSize: 9))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .shadow(color: HGSS.ink, radius: 0, x: 1, y: 0)
                    .shadow(color: HGSS.ink, radius: 0, x: -1, y: 0)
                    .shadow(color: HGSS.ink, radius: 0, x: 0, y: 1)
                    .shadow(color: HGSS.ink, radius: 0, x: 0, y: -1)
                    .frame(height: Self.nameHeight)
            }
            if showsExperience {
                PetExperienceGauge(pokemon: pokemon)
                    .id(pokemon.id)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Fills toward the new EXP over 0.6s; a level-up fills to the end, then refills from empty.
private struct PetExperienceGauge: View {
    let pokemon: GamePokemon
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double

    init(pokemon: GamePokemon) {
        self.pokemon = pokemon
        _shown = State(initialValue: Double(pokemon.progression.profile.experience))
    }

    var body: some View {
        let target = pokemon.progression.profile.experience
        ZStack(alignment: .leading) {
            Rectangle().fill(HGSS.ink)
            Rectangle().fill(Color(white: 0.48)).padding(1)
            PetExperienceFill(experience: shown, target: target,
                              restFraction: HGSSBattleHUDMetrics.experienceFraction(pokemon))
                .fill(Color(red: 48 / 255, green: 112 / 255, blue: 224 / 255))
                .padding(1)
        }
        .frame(width: PetNameplate.barWidth, height: PetNameplate.barHeight)
        .onChange(of: target) { old, new in
            if new > old, !reduceMotion {
                withAnimation(.easeOut(duration: 0.6)) { shown = Double(new) }
            } else {
                shown = Double(new)
            }
        }
    }
}

/// Animates the total EXP, so the bar wraps through a full gauge when a level boundary is crossed.
struct PetExperienceFill: Shape {
    var experience: Double
    let target: Int
    let restFraction: Double

    var animatableData: Double {
        get { experience }
        set { experience = newValue }
    }

    /// At rest the bar matches the battle HUD (empty at Lv.100, full while evolution waits).
    /// Mid-animation it shows progress inside the level being passed through (100 EXP per level).
    static func fraction(experience: Double, target: Int, restFraction: Double) -> Double {
        if abs(experience - Double(target)) < 0.5 { return restFraction }
        return experience.truncatingRemainder(dividingBy: 100) / 100
    }

    func path(in rect: CGRect) -> Path {
        let fraction = min(1, max(0, Self.fraction(experience: experience, target: target, restFraction: restFraction)))
        return Path(CGRect(x: rect.minX, y: rect.minY, width: (rect.width * fraction).rounded(.down), height: rect.height))
    }
}
