import AppKit
import SwiftUI

struct HGSSCaptureEffects: View {
    let visual: HGSSCaptureTimeline.Visual
    let bundle: Bundle
    var body: some View {
        ZStack(alignment: .topLeading) {
            if visual.ballOpacity > 0 {
                Ellipse().fill(Color.black.opacity(0.22 * visual.ballOpacity))
                    .frame(width: 24, height: 6).position(x: visual.point.x, y: 184)
                HGSSBattleBallSprite(ball: visual.ball, cell: visual.cell, bundle: bundle, darkened: visual.locked)
                    .rotationEffect(.degrees(visual.angle), anchor: .bottom)
                    .opacity(visual.ballOpacity)
                    .position(x: HGSSBattleLayout.pixel(visual.point.x), y: HGSSBattleLayout.pixel(visual.point.y))
            }
            Canvas { context, _ in
                if visual.flash > 0 {
                    let center = CGPoint(x: 384, y: 120)
                    for index in 0..<8 {
                        let angle = Double(index) * .pi / 4
                        let distance = 18 + 26 * visual.flash
                        let point = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
                        context.fill(Path(CGRect(x: floor(point.x / 2) * 2, y: floor(point.y / 2) * 2, width: 6, height: 6)), with: .color(.white.opacity(visual.flash)))
                    }
                }
                if visual.sparkle > 0 {
                    for (x, y) in [(354.0, 140.0), (384.0, 128.0), (414.0, 140.0)] {
                        let rect = CGRect(x: x - 2, y: y - 6, width: 4, height: 12)
                        context.fill(Path(rect), with: .color(.yellow.opacity(visual.sparkle)))
                        context.fill(Path(CGRect(x: x - 6, y: y - 2, width: 12, height: 4)), with: .color(.yellow.opacity(visual.sparkle)))
                    }
                }
            }
        }.frame(width: 512, height: 288).allowsHitTesting(false)
    }
}
