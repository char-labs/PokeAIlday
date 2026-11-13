import PetDomain
import AppKit
import SwiftUI

/// Original trainer artwork; VS bands, throw arc and result placement are app-authored.
struct HGSSGymLeaderOverlay: View {
    let frame: GymLeaderFrame
    var bundle: Bundle = .main
    @Environment(\.hgssAssetBundle) private var environmentBundle

    var body: some View {
        ZStack(alignment: .topLeading) {
            if frame.phase == .vs {
                Color(red: 0.12, green: 0.19, blue: 0.29)
                Canvas { context, _ in
                    for y in stride(from: 16, to: 288, by: 24) {
                        let shift = frame.reducedMotion ? 0 : CGFloat(frame.tick * 12 % 96)
                        context.fill(Path(CGRect(x: -96 + shift, y: CGFloat(y), width: 608, height: 4)),
                            with: .color(Color(red: 0.27, green: 0.40, blue: 0.53)))
                    }
                    context.fill(Path(CGRect(x: 0, y: 196, width: 512, height: 64)), with: .color(HGSS.ballGold))
                    context.fill(Path(CGRect(x: 0, y: 196, width: 512, height: 4)), with: .color(.white))
                }
                Text("VS").font(HGSS.font(56, bold: true)).foregroundStyle(.white)
                    .position(x: 114, y: 112)
                Text(L10n.t("체육관 관장  {leaderName}", ["leaderName": frame.leaderName])).font(HGSS.text()).foregroundStyle(HGSS.ink)
                    .frame(width: 472, alignment: .leading).position(x: 256, y: 228)
                trainer(x: 362, baseline: 194)
            } else if frame.phase != .finished {
                trainer(x: trainerX, baseline: frame.phase == .result ? 236 : 190)
                    .opacity(trainerOpacity)
                if frame.phase == .throwBall { thrownBall }
                if frame.phase == .result {
                    Text(frame.playerWon == true ? L10n.t("{leaderName}에게 승리!", ["leaderName": frame.leaderName]) : L10n.t("다음 도전을 준비하자."))
                        .font(HGSS.text()).foregroundStyle(HGSS.ink)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(HGSS.paper)
                        .position(x: 256, y: 32)
                }
            }
        }
        .frame(width: 512, height: 288)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(frame.message)
    }

    private var trainerX: CGFloat {
        if frame.phase == .result { return 382 }
        guard !frame.reducedMotion else { return 382 }
        if frame.phase == .introduction {
            return pixel(382 + 160 * pow(1 - min(1, frame.progress * 3), 2))
        }
        return pixel(382 + 150 * min(1, frame.progress * 2))
    }
    private var trainerOpacity: Double {
        frame.phase == .throwBall ? max(0, 1 - frame.progress * 3) : 1
    }

    @ViewBuilder private func trainer(x: CGFloat, baseline: CGFloat) -> some View {
        let assetBundle = bundle.bundleURL == Bundle.main.bundleURL ? environmentBundle : bundle
        if let image = HGSSGymLeaderSpriteStore.image(gymId: frame.gymId,
            tick: frame.reducedMotion || frame.phase == .result ? 0 : frame.tick, bundle: assetBundle) {
            Image(nsImage: image).resizable().interpolation(.none)
                .frame(width: image.size.width * 2, height: image.size.height * 2)
                .position(x: pixel(x), y: pixel(baseline - image.size.height))
        } else {
            Text(frame.leaderName).font(HGSS.text()).foregroundStyle(HGSS.ink)
                .position(x: pixel(x), y: baseline - 80)
        }
    }

    private var thrownBall: some View {
        let progress = min(1, frame.progress / 0.8)
        let x = pixel(400 - 32 * progress)
        let y = pixel(104 + 70 * progress - 56 * sin(progress * .pi))
        return Canvas { context, _ in
            guard frame.progress < 0.8 else { return }
            let rect = CGRect(x: x - 8, y: y - 8, width: 16, height: 16)
            context.fill(Path(ellipseIn: rect), with: .color(HGSS.ink))
            context.fill(Path(ellipseIn: rect.insetBy(dx: 2, dy: 2)), with: .color(.white))
            context.fill(Path(CGRect(x: x - 4, y: y - 6, width: 8, height: 6)), with: .color(HGSS.coral))
            context.fill(Path(CGRect(x: x - 8, y: y - 2, width: 16, height: 4)), with: .color(HGSS.ink))
            context.fill(Path(CGRect(x: x - 2, y: y - 2, width: 4, height: 4)), with: .color(.white))
        }
    }
    private func pixel(_ value: CGFloat) -> CGFloat { floor(value / 2) * 2 }
}
