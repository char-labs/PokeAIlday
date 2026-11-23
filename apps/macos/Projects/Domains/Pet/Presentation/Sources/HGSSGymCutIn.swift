import PetDomain
import SwiftUI

/// The HGSS Gym Leader cut-in before the battle (overlay 115, ov115_0225F220; matched state for state to Platinum
/// `EncounterEffect_GymLeader`). Original frames run at 30 Hz, two ticks each. See
/// docs/specs/2026-11-23-hgss-gym-leader-battle-start.md.
struct HGSSGymCutInTimeline {
    let reducedMotion: Bool

    struct Frame: Equatable {
        /// Master brightness toward white (0…1) for the flashes and the closing fade.
        var white = 0.0
        /// Left edge of the banner window; 256 keeps it hidden.
        var bannerEdge: CGFloat = 256
        var bannerScroll: CGFloat = 0
        /// Visible VS sprites: cell 1 plain, cell 0 with the spark.
        var vs: [VS] = []
        var mugshotX: CGFloat?
        var mugshotDark = true
        var nameVisible = false
    }
    struct VS: Equatable { let cell: Int; let scale: CGFloat }

    static let length = 113
    static let mugshotEndX: CGFloat = 214
    var totalFrames: Int { reducedMotion ? 60 : Self.length * 2 }

    func frame(at tick: Int) -> Frame {
        var result = Frame()
        if reducedMotion {
            result.bannerEdge = 0; result.vs = [VS(cell: 0, scale: 1)]
            result.mugshotX = Self.mugshotEndX; result.mugshotDark = false; result.nameVisible = true
            return result
        }
        let f = min(Self.length, max(0, tick / 2))
        // States 1–2: one white flash, three steps up and three down.
        if f < 6 { result.white = [1, 2, 3, 2, 1, 0][f] / 3 }
        // States 3–4: the banner is revealed right to left in six steps, then keeps scrolling 30 px per frame.
        if f >= 14 {
            result.bannerEdge = max(0, 256 - 256 * CGFloat(f - 13) / 6)
            result.bannerScroll = CGFloat((30 * (f - 14)) % 256)
        }
        // State 5: four VS sprites three frames apart shrink from 2× to 1× in six steps; only the last one stays.
        for index in 0..<4 {
            let step = f - (33 + 3 * index)
            guard step >= 0, index == 3 || step <= 6 else { continue }
            result.vs.append(VS(cell: index == 3 ? 0 : 1, scale: 2 - CGFloat(min(6, step)) / 6))
        }
        // States 6–7: the dark mugshot slides in with an overshoot.
        let slide: [CGFloat] = [272, 220.4, 193.5, 191.4]
        if f >= 49 { result.mugshotX = f - 49 < slide.count ? slide[f - 49] : Self.mugshotEndX }
        // States 8–11: a white flash reveals the colours and the name.
        if (65...70).contains(f) { result.white = Double(3 - abs(f - 67)) / 3 }
        if f >= 67 { result.mugshotDark = false; result.nameVisible = true }
        // States 13–14: fade to white before the battle screen.
        if f >= 98 { result.white = min(1, Double(f - 97) / 15) }
        return result
    }
}

struct HGSSGymCutInOverlay: View {
    let frame: HGSSGymCutInTimeline.Frame
    let gymId: String
    let leaderName: String
    let bundle: Bundle

    var body: some View {
        let artwork = HGSSGymLeaderArtwork.load(bundle: bundle)
        let leader = artwork?.leaders[gymId]
        ZStack(alignment: .topLeading) {
            // The app has no overworld behind the cut-in; the field is shown as it ends up, dimmed to black.
            Color.black
            if let artwork, let leader, frame.bannerEdge < 256 {
                banner(artwork.banners[min(artwork.banners.count - 1, leader.bannerSlot)])
            }
            if let artwork {
                ForEach(Array(frame.vs.enumerated()), id: \.offset) { _, vs in
                    if vs.cell < artwork.vs.cells.count {
                        HGSSArtworkCell(cell: artwork.vs.cells[vs.cell], x: 72, y: 74, bundle: bundle, scale: vs.scale)
                    }
                }
            }
            if let leader, let x = frame.mugshotX { mugshot(leader, x: x) }
            if frame.nameVisible {
                Text(leaderName).font(HGSS.text()).foregroundStyle(.white)
                    .shadow(color: Color(red: 9 / 31, green: 10 / 31, blue: 10 / 31), radius: 0, x: 2, y: 2)
                    .frame(width: 256, alignment: .leading).position(x: (122 + 64) * 2, y: 88 * 2)
            }
            Color.white.opacity(frame.white)
        }
        .frame(width: 512, height: 288, alignment: .topLeading)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("체육관 관장 {leaderName|이/가} 승부를 걸어왔다!", ["leaderName": leaderName]))
    }

    @ViewBuilder private func banner(_ banner: HGSSGymLeaderArtwork.Banner) -> some View {
        if let image = HGSSGymLeaderArtwork.image(banner.image, bundle: bundle) {
            let height = banner.height * 2, width = banner.width * 2
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { _ in
                        Image(nsImage: image).resizable().interpolation(.none).frame(width: width, height: height)
                    }
                }
                .offset(x: -frame.bannerScroll * 2)
            }
            .frame(width: 512, height: height, alignment: .topLeading)
            .clipped()
            .mask(alignment: .topLeading) {
                // Window edge with an 8-line, 16 px zigzag while it sweeps in.
                Path { path in
                    let edge = frame.bannerEdge * 2
                    path.move(to: CGPoint(x: 512, y: 0))
                    var y: CGFloat = 0
                    while y <= height {
                        let zig = edge == 0 ? 0 : CGFloat(abs(Int((banner.top * 2 + y) / 2) % 8 - 4)) * 8
                        path.addLine(to: CGPoint(x: edge + zig, y: y))
                        y += 2
                    }
                    path.addLine(to: CGPoint(x: 512, y: height))
                    path.closeSubpath()
                }
            }
            .offset(y: banner.top * 2)
        }
    }

    /// Koga and Giovanni have no HGSS cut-in picture; the export script crops their front picture (2026-11-23).
    @ViewBuilder private func mugshot(_ leader: HGSSGymLeaderArtwork.Leader, x: CGFloat) -> some View {
        if let cell = leader.mugshot?.cells.first {
            HGSSArtworkCell(cell: cell, x: x, y: 66, bundle: bundle).modifier(HGSSSilhouette(amount: frame.mugshotDark ? 14.0 / 16 : 0))
        }
    }
}

/// Palette blend toward black on the sprite's own pixels.
private struct HGSSSilhouette: ViewModifier {
    let amount: Double
    func body(content: Content) -> some View {
        content.overlay { if amount > 0 { Color.black.opacity(amount).mask(content) } }
    }
}
