import SwiftUI

struct HGSSSwitchEffects: View {
    let visual: HGSSSwitchTimeline.Visual
    let bundle: Bundle
    var body: some View {
        ZStack(alignment: .topLeading) {
            if visual.ballOpacity > 0 {
                HGSSBattleBallSprite(ball: visual.ball, cell: visual.cell, bundle: bundle, whitened: visual.ballWhite)
                    .rotationEffect(.degrees(visual.rotation))
                    .opacity(visual.ballOpacity)
                    .position(x: HGSSBattleLayout.pixel(visual.point.x), y: HGSSBattleLayout.pixel(visual.point.y))
            }
            Canvas { context, _ in
                let center = visual.isPlayer ? HGSSBattleLayout.playerTarget : HGSSBattleLayout.opponentTarget
                if visual.recallBeam > 0 {
                    let end = CGPoint(x: visual.isPlayer ? 0 : 512, y: center.y + 12)
                    var path = Path(); path.move(to: center); path.addLine(to: end)
                    context.stroke(path, with: .color(Color(red: 1, green: 0.35, blue: 0.5).opacity(visual.recallBeam)), lineWidth: 4)
                }
                if visual.flash > 0 {
                    for index in 0..<10 {
                        let angle = Double(index) * .pi / 5
                        let distance = 16 + (1 - visual.flash) * 28
                        let point = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
                        context.fill(Path(CGRect(x: floor(point.x / 2) * 2, y: floor(point.y / 2) * 2, width: 6, height: 6)), with: .color(.white.opacity(visual.flash)))
                    }
                }
            }
        }.frame(width: 512, height: 288).allowsHitTesting(false)
    }
}
