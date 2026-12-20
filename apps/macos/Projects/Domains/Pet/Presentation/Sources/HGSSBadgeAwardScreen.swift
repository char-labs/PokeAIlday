import AppKit
import PetDomain
import SwiftUI

/// A first-win badge from either region (2026-12-20 request: Johto badges get the same award as Kanto ones).
enum AwardedBadge: Equatable {
    case kanto(GymBadge)
    case johto(JohtoGymBadge)

    var leaderName: String {
        switch self { case .kanto(let badge): badge.leaderName; case .johto(let badge): badge.leaderName }
    }

    var displayName: String {
        switch self { case .kanto(let badge): badge.displayName; case .johto(let badge): badge.displayName }
    }

    var imageName: String {
        switch self { case .kanto(let badge): "gym-badge-\(badge.rawValue)"; case .johto(let badge): "gym-badge-\(badge.rawValue)" }
    }

    var isJohto: Bool { if case .johto = self { true } else { false } }

    var symbolName: String {
        switch self { case .kanto(let badge): badge.symbolName; case .johto: "seal.fill" }
    }

    func progress(earnedCount: Int) -> String {
        switch self {
        case .kanto: L10n.t("관동 배지 {count}/8", ["count": "\(earnedCount)"])
        case .johto: L10n.t("성도 배지 {count}/8", ["count": "\(earnedCount)"])
        }
    }
}

/// Shown once after a gym victory: the badge lands on the upper screen, the lower screen returns to the gym list or menu.
struct HGSSBadgeAwardScreen: View {
    let badge: AwardedBadge
    let earnedCount: Int
    let partyCount: Int
    let onGyms: () -> Void
    let onMenu: () -> Void
    /// Fixes the animation frame for snapshots; nil plays from appearance.
    var fixedTick: Int? = nil
    @Environment(\.hgssAssetBundle) private var bundle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var cursor = 0

    var body: some View {
        VStack(spacing: 0) {
            TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { context in
                let tick = fixedTick ?? (reduceMotion ? BadgeAwardTimeline.settled : BadgeAwardTimeline.tick(since: start, now: context.date))
                upperScreen(tick: tick)
            }
            .frame(width: 512, height: 384)
            .clipped()
            HGSSBattleCommandScreen(mode: .badgeAwarded, selectedIndex: cursor, partyCount: partyCount,
                                    onStart: onGyms, onCancel: onMenu)
        }
        .frame(width: 512, height: 768)
        .onAppear { start = Date() }
        .gameKeyboard(priority: 120) { key in
            switch key {
            case .left, .up: cursor = 0
            case .right, .down: cursor = 1
            case .confirm: cursor == 0 ? onGyms() : onMenu()
            case .cancel, .back: onMenu()
            default: return false
            }
            return true
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(message.replacingOccurrences(of: "\n", with: " "))
    }

    private var message: String {
        L10n.t("{leaderName}에게서 {badge|을/를} 받았다!", ["leaderName": badge.leaderName, "badge": badge.displayName])
            + "\n" + badge.progress(earnedCount: earnedCount)
    }

    private func upperScreen(tick: Int) -> some View {
        ZStack(alignment: .topLeading) {
            HGSS.badgeCase
            BadgeAwardRays(step: tick / 8, opacity: BadgeAwardTimeline.raysOpacity(tick))
                .frame(width: 512, height: 288)
            badgeImage
                .frame(width: 144, height: 144)
                .scaleEffect(BadgeAwardTimeline.scale(tick))
                .opacity(tick < BadgeAwardTimeline.dropStart ? 0 : 1)
                .position(x: 256, y: 144)
            ForEach(Array(BadgeAwardTimeline.glints.enumerated()), id: \.offset) { _, glint in
                BadgeGlint(size: glint.size)
                    .opacity(BadgeAwardTimeline.glintOpacity(tick, delay: glint.delay))
                    .position(x: 256 + glint.x, y: 144 + glint.y)
            }
            Color.white.opacity(BadgeAwardTimeline.flash(tick))
                .frame(width: 512, height: 288)
                .allowsHitTesting(false)
            HGSSDialogueWindow(text: message)
                .offset(y: 288)
        }
    }

    @ViewBuilder private var badgeImage: some View {
        if let url = bundle.url(forResource: badge.imageName, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
        } else {
            Image(systemName: badge.symbolName).resizable().scaledToFit().foregroundStyle(HGSS.ballGold)
        }
    }
}

/// 60 Hz frame math, stepped so the motion reads as sprite animation rather than smooth tweening.
enum BadgeAwardTimeline {
    static let dropStart = 6
    static let landing = 24
    static let settled = 150
    /// Scale keyframes every 3 frames: grow past full size, then settle.
    private static let drop: [CGFloat] = [0.2, 0.4, 0.6, 0.8, 1.0, 1.15, 1.1, 1.0]
    static let glints: [(x: CGFloat, y: CGFloat, size: CGFloat, delay: Int)] = [
        (-50, -46, 32, 34), (58, -22, 24, 52), (-20, 58, 28, 70)
    ]

    static func tick(since start: Date, now: Date) -> Int { max(0, Int(now.timeIntervalSince(start) * 60)) }

    static func scale(_ tick: Int) -> CGFloat {
        guard tick >= dropStart else { return drop[0] }
        return drop[min(drop.count - 1, (tick - dropStart) / 3)]
    }

    /// One white flash as the badge lands.
    static func flash(_ tick: Int) -> Double {
        guard tick >= landing, tick < landing + 8 else { return 0 }
        return [0.7, 0.7, 0.45, 0.45, 0.2, 0.2, 0.1, 0.1][tick - landing]
    }

    static func raysOpacity(_ tick: Int) -> Double { tick < landing ? 0 : 0.12 }

    /// Each glint blinks in 4 steps, then repeats every 2 seconds like a polished badge catching the light.
    static func glintOpacity(_ tick: Int, delay: Int) -> Double {
        guard tick >= delay else { return 0 }
        let phase = (tick - delay) % 120
        return [1, 0.6, 1, 0.3][min(3, phase / 4)] * (phase < 16 ? 1 : 0)
    }
}

/// Twelve gold rays from the badge, turned one notch per step.
private struct BadgeAwardRays: View {
    let step: Int
    let opacity: Double

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = max(size.width, size.height)
            let offset = Double(step % 4) * (.pi / 24)
            for index in 0..<12 {
                let angle = Double(index) * .pi / 6 + offset
                var path = Path()
                path.move(to: center)
                path.addLine(to: CGPoint(x: center.x + radius * cos(angle - 0.12), y: center.y + radius * sin(angle - 0.12)))
                path.addLine(to: CGPoint(x: center.x + radius * cos(angle + 0.12), y: center.y + radius * sin(angle + 0.12)))
                path.closeSubpath()
                context.fill(path, with: .color(Color.white.opacity(opacity)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A four-point pixel star.
private struct BadgeGlint: View {
    let size: CGFloat

    var body: some View {
        let arm = (size / 4).rounded()
        ZStack {
            Rectangle().fill(Color.white).frame(width: arm, height: size)
            Rectangle().fill(Color.white).frame(width: size, height: arm)
            Rectangle().fill(HGSS.ballGold).frame(width: arm, height: arm)
        }
        .accessibilityHidden(true)
    }
}
