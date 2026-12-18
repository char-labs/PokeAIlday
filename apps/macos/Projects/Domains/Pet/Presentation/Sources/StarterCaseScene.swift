import PetDomain
import SwiftUI

extension HGSS {
    /// Starter briefcase exception tokens (design-system.md "스타팅 가방 예외").
    enum StarterCase {
        /// Glow ring under the chosen case and the reward ball.
        static let caseRing = Color(red: 1, green: 0.89, blue: 0.47)
        /// Ring around the selected ball's loop inside the case.
        static let ballRing = Color(red: 0.62, green: 0.95, blue: 0.36)
        /// The reward ribbon's cloth and its shaded folds.
        static let ribbon = Color(red: 0.72, green: 0.13, blue: 0.16)
        static let ribbonShade = Color(red: 0.47, green: 0.07, blue: 0.12)
        /// Dex card number chip.
        static let dexChip = Color(red: 0.16, green: 0.55, blue: 0.24)
    }
}

/// The plates plus everything interactive the app draws on them: balls, the lifted ball's ring, the hand cursor and
/// the ring under the chosen case. Panel points (512×284 scene above the 100-point bottom window).
struct StarterCaseScene: View {
    let state: StarterSelectionState
    /// Seconds into the opening or closing (ignored outside them).
    let transitionElapsed: TimeInterval
    /// Seconds since the cursor last moved, for the selected ball's wobble and the cursor bob.
    let motionElapsed: TimeInterval
    let reducedMotion: Bool
    var onCase: (Int, _ open: Bool) -> Void = { _, _ in }
    var onBall: (Int, _ open: Bool) -> Void = { _, _ in }

    var frame: StarterCaseOpening {
        switch state.phase {
        case .choosingCase: StarterCaseOpening()
        case .opening: .frame(elapsed: transitionElapsed, reducedMotion: reducedMotion)
        case .closing:
            .frame(elapsed: StarterCaseOpening.duration(reducedMotion: reducedMotion) - transitionElapsed, reducedMotion: reducedMotion)
        case .choosing, .preview, .submitting: .finished
        }
    }

    var body: some View {
        let frame = frame
        let region = state.region
        let center = StarterCasePlates.caseCenter(region)
        let canvas = HGSS.Metrics.canvas
        let offset = frame.offset(region: region, canvas: canvas)
        // Each plate is opaque and full-bleed; a later plate only ever fades in on top of an earlier, opaque one.
        ZStack(alignment: .topLeading) {
            if frame.plate == .choose {
                StarterCasePlate(kind: .choose, region: region)
                    .scaleEffect(frame.plateScale, anchor: UnitPoint(x: center.x / canvas.width, y: center.y / canvas.height))
                    .offset(offset)
            } else {
                StarterCasePlate(kind: frame.plate, region: region)
            }
            if state.phase == .choosingCase {
                caseSelection
            } else if frame.plate == .open {
                StarterBallRow(loops: StarterCasePlates.openLoops, selected: state.phase == .choosing ? state.index : nil,
                               appear: frame.balls, motionElapsed: motionElapsed, reducedMotion: reducedMotion,
                               onBall: state.phase == .choosing ? onBall : nil)
            }
        }
        .overlay { if frame.bloom > 0 { StarterCaseBloom(amount: frame.bloom) } }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .clipped()
    }

    private var caseSelection: some View {
        ZStack(alignment: .topLeading) {
            let footprint = StarterCasePlates.caseFootprint(state.region)
            let base = StarterCasePlates.caseBase(state.region)
            // A full ring on the grass; the part behind the case is cut away so it passes behind it.
            StarterRing(color: HGSS.StarterCase.caseRing)
                .frame(width: HGSS.ds(116), height: HGSS.ds(36))
                .position(base)
                .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height, alignment: .topLeading)
                .mask {
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: HGSS.Metrics.canvas))
                        path.addRect(footprint.insetBy(dx: HGSS.ds(4), dy: 0))
                    }
                    .fill(style: FillStyle(eoFill: true))
                }
                .allowsHitTesting(false)
            let tip = StarterCasePlates.caseTop(state.region)
            StarterHandCursor(motionElapsed: motionElapsed, reducedMotion: reducedMotion)
                .position(x: tip.x - StarterHandCursor.fingertip.x, y: tip.y - StarterHandCursor.fingertip.y)
            ForEach(Array(state.regions.enumerated()), id: \.offset) { index, region in
                let box = StarterCasePlates.caseFootprint(region)
                Button { onCase(index, true) } label: {
                    Color.clear.frame(width: box.width, height: box.height).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { if $0 { onCase(index, false) } }
                .position(x: box.midX, y: box.midY)
                .accessibilityLabel(region == .kanto ? L10n.t("관동 가방") : L10n.t("성도 가방"))
                .accessibilityValue(state.regionIndex == index ? L10n.t("선택됨") : "")
            }
        }
    }
}

/// A glowing selection ring with a dark keyline, so it reads on grass, cloth, paper and snow alike.
struct StarterRing: View {
    let color: Color
    var body: some View {
        ZStack {
            Ellipse().stroke(HGSS.ink, lineWidth: HGSS.ds(3.5))
            Ellipse().stroke(color, lineWidth: HGSS.ds(1.5))
        }
        .shadow(color: color.opacity(0.8), radius: HGSS.ds(2))
        .accessibilityHidden(true)
    }
}

/// Three balls on their loops; the selected one lifts with a ring under it (the card above leaves no room for the hand).
struct StarterBallRow: View {
    @Environment(\.hgssAssetBundle) private var bundle
    let loops: [CGPoint]
    let selected: Int?
    var appear: [Double] = [1, 1, 1]
    let motionElapsed: TimeInterval
    let reducedMotion: Bool
    var onBall: ((Int, _ open: Bool) -> Void)?

    /// Ball centre above its loop centre, so the ball sits in the leather loop.
    static let seat = HGSS.ds(6)
    /// The selected ball lifts only this much (plus a 4-point bob), so it still covers its loop; the ring and the
    /// name mark the selection.
    static let lift = HGSS.ds(2)
    /// The HGSS capture ball (16 px cell, 14 px ball) at 4× nearest-neighbour: 56 points, as in the concepts.
    static let size = HGSS.ds(32)

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let selected, loops.indices.contains(selected) {
                StarterRing(color: HGSS.StarterCase.ballRing)
                    .frame(width: HGSS.ds(36), height: HGSS.ds(10))
                    // Under the ball's lower edge, at the same distance on every screen.
                    .position(x: loops[selected].x, y: loops[selected].y - Self.seat - Self.lift + HGSS.ds(13))
            }
            let image = StarterCasePlates.artwork("capture-pokeBall-00", folder: "CaptureBalls", bundle: bundle)
            // Back balls first so the nearer (lower) ball overlaps them.
            ForEach(loops.indices.sorted(by: { loops[$0].y < loops[$1].y }), id: \.self) { index in
                let shown = appear.indices.contains(index) ? appear[index] : 1
                let isSelected = selected == index
                let motion = StarterBallMotion.frame(elapsed: motionElapsed, selected: isSelected, reducedMotion: reducedMotion)
                let pop = sin(shown * .pi) * HGSS.ds(3) // a small hop as it appears
                let lift = (isSelected ? Self.lift + motion.lift : 0) + pop
                ball(image)
                    .rotationEffect(.degrees(motion.tilt))
                    .opacity(min(1, shown * 2))
                    .position(x: loops[index].x, y: loops[index].y - Self.seat - lift)
            }
            .allowsHitTesting(false)
            if let onBall {
                ForEach(loops.indices, id: \.self) { index in
                    Button { onBall(index, true) } label: {
                        Color.clear.frame(width: Self.size, height: Self.size).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { if $0 { onBall(index, false) } }
                    .position(x: loops[index].x, y: loops[index].y - Self.seat)
                    .accessibilityLabel(L10n.t("{number}번째 몬스터볼", ["number": "\(index + 1)"]))
                    .accessibilityValue(selected == index ? L10n.t("선택됨") : "")
                }
            }
        }
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height, alignment: .topLeading)
    }

    /// Without the extracted sprite (public source) the app-drawn ball stands in.
    @ViewBuilder private func ball(_ image: NSImage?) -> some View {
        if let image {
            Image(nsImage: image).resizable().interpolation(.none).frame(width: Self.size, height: Self.size)
        } else {
            Canvas { context, _ in
                context.translateBy(x: Self.size / 2, y: Self.size / 2)
                context.scaleBy(x: 2, y: 2)
                StarterBriefcaseArtwork.drawBall(context: &context, x: 0, y: 0, tilt: 0)
            }
            .frame(width: Self.size, height: Self.size)
        }
    }
}

/// The HGSS PC box hand (pc-hand-open) pointing down at the chosen case. Without the art (public
/// source) nothing is drawn, as on the PC screen; the ring still marks the case.
struct StarterHandCursor: View {
    @Environment(\.hgssAssetBundle) private var bundle
    let motionElapsed: TimeInterval
    let reducedMotion: Bool

    /// pc-hand-open at 3×: its fingertip (art pixel 7.5, 23.5 of 32) from the frame centre.
    static let scale: CGFloat = 3
    static let fingertip = CGPoint(x: (7.5 - 16) * scale, y: (23.5 - 16) * scale)

    var body: some View {
        let bob = reducedMotion ? 0 : (sin(motionElapsed * .pi * 2) > 0 ? -HGSS.ds(1) : 0) // lifts off the case and back
        Group {
            if let image = StarterCasePlates.artwork("pc-hand-open", folder: "HGSSBoxArtwork", bundle: bundle) {
                Image(nsImage: image).resizable().interpolation(.none)
            }
        }
        .frame(width: 32 * Self.scale, height: 32 * Self.scale)
        .offset(y: bob)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The warm light that hides each plate cut: a soft glow spreading from the case while it rises and falls, and a
/// flat, fully opaque light over the whole panel at 1 (the only time a plate is swapped).
struct StarterCaseBloom: View {
    let amount: Double
    static let light = Color(red: 1, green: 0.95, blue: 0.84)

    var body: some View {
        Group {
            if amount >= 1 {
                Self.light
            } else {
                // Opaque at the centre, thinning to nothing at an edge that grows with the light.
                RadialGradient(colors: [Self.light, Self.light.opacity(0)], center: UnitPoint(x: 0.5, y: 0.52),
                               startRadius: 40 * amount, endRadius: 40 + 360 * amount)
                    .opacity(min(1, amount * 2))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
