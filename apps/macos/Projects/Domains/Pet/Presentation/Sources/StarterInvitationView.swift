import PetDomain
import SwiftUI

public enum PetSurfaceMetrics {
    public static let spriteCanvas = CGSize(width: 120, height: 112)

    static func canvas(mini: Bool) -> CGSize {
        mini ? CGSize(width: spriteCanvas.width / 2, height: spriteCanvas.height / 2) : spriteCanvas
    }

    /// Extra room above the sprite so the encounter emote clears tall Pokémon.
    public static let alertHeadroom: CGFloat = 12

    public static func size(hasPokemon: Bool, mini: Bool = false) -> CGSize {
        guard hasPokemon else { return CGSize(width: 180, height: 136) }
        return mini ? CGSize(width: 84, height: 108) : CGSize(width: 144, height: 144 + alertHeadroom)
    }

    /// The pet window size after the user's 크게/작게 scale (clamped to the allowed range).
    public static func size(hasPokemon: Bool, scale: Double, mini: Bool = false) -> CGSize {
        let base = size(hasPokemon: hasPokemon, mini: mini)
        let clamped = min(max(scale, PetDisplayPreferences.petScaleRange.lowerBound), PetDisplayPreferences.petScaleRange.upperBound)
        return CGSize(width: base.width * clamped, height: base.height * clamped)
    }
}

struct StarterInvitationView: View {
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.hgssAssetBundle) private var bundle
    var johto = JohtoRelease.isEnabled
    @State private var motionStart = Date()

    var body: some View {
        if reducedMotion {
            invitation(elapsed: 0)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { clock in
                invitation(elapsed: max(0, clock.date.timeIntervalSince(motionStart)))
            }
        }
    }

    private func invitation(elapsed: TimeInterval) -> some View {
        let lift = reducedMotion ? 0 : (1 - cos(elapsed * .pi / 2)) * 1.5
        return VStack(spacing: 6) {
            picture(elapsed: elapsed)
                .frame(width: 160, height: 89)
                .shadow(color: .black.opacity(0.28 - lift * 0.02), radius: 3 + lift / 2, x: 1, y: 3 + lift)
                .offset(y: -lift)
            Text(L10n.t("첫 포켓몬 고르기"))
                .font(HGSS.font(14))
                .foregroundStyle(.white)
                .shadow(color: .black, radius: 1, x: -1, y: -1)
                .shadow(color: .black, radius: 1, x: 1, y: 1)
                .shadow(color: .black.opacity(0.8), radius: 2, x: 0, y: 2)
        }
        .frame(width: 180, height: 136)
    }

    /// With Johto on, the two cases of the starter screen (generated art, 640×360 at 1/4); otherwise, or without the
    /// art (public source), the HGSS briefcase.
    @ViewBuilder private func picture(elapsed: TimeInterval) -> some View {
        if johto, let image = StarterCasePlates.artwork("starter-case-invitation", folder: "StarterBriefcaseArtwork", bundle: bundle) {
            Image(nsImage: image).resizable().interpolation(.none).aspectRatio(contentMode: .fit)
        } else {
            StarterBriefcaseArtwork(selected: 0, elapsed: elapsed, reducedMotion: reducedMotion, showsBackdrop: false)
                .scaleEffect(0.3125)
        }
    }
}
