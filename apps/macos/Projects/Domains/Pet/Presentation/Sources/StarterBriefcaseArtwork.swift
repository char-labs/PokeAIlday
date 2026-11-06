import SwiftUI

/// Authored fixed-view pixel artwork, not an imported Nintendo model or frame.
struct StarterBriefcaseArtwork: View {
    var selected: Int
    var elapsed: TimeInterval
    var reducedMotion: Bool

    var body: some View {
        Canvas { context, _ in
            context.scaleBy(x: 2, y: 2)
            func color(_ hex: UInt32) -> Color {
                Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
            }
            func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ hex: UInt32) {
                context.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(color(hex)))
            }
            func polygon(_ points: [(Int, Int)], _ hex: UInt32) {
                var path = Path()
                path.move(to: CGPoint(x: points[0].0, y: points[0].1))
                for point in points.dropFirst() { path.addLine(to: CGPoint(x: point.0, y: point.1)) }
                path.closeSubpath()
                context.fill(path, with: .color(color(hex)), style: FillStyle(antialiased: false))
            }
            box(0, 0, 256, 142, 0x9CB8B0)
            box(0, 0, 256, 35, 0xB8CCC0)
            box(0, 35, 256, 2, 0xA8C0B4)
            box(0, 126, 256, 16, 0x8CA89C)
            // A handle peeks behind the lid; stepped contours remain on the DS grid.
            box(105, 5, 46, 14, 0x383C38)
            box(110, 8, 36, 8, 0xB8CCC0)
            box(108, 5, 40, 2, 0xE8D898)
            polygon([(29, 131), (41, 139), (223, 139), (237, 127), (220, 120), (42, 120)], 0x6C887C)
            polygon([(37, 16), (219, 16), (229, 65), (27, 65)], 0x383C38)
            polygon([(40, 18), (216, 18), (225, 63), (31, 63)], 0xE0BC68)
            polygon([(45, 23), (211, 23), (218, 58), (38, 58)], 0x886C48)
            polygon([(47, 25), (209, 25), (215, 55), (41, 55)], 0xB0B098)
            // Folded research sheets and the inner lid pocket.
            polygon([(54, 30), (103, 28), (108, 52), (58, 53)], 0x686C60)
            polygon([(56, 29), (102, 27), (106, 49), (59, 51)], 0xF0E8C8)
            for y in [33, 37, 41] { box(63, y, 31, 1, 0xB8B098) }
            box(139, 28, 52, 24, 0x788878)
            box(141, 28, 48, 2, 0xD0D4B8)
            box(147, 33, 36, 2, 0x96A28C)
            box(151, 38, 28, 1, 0x96A28C)
            // Body, interior, and golden rim. The three recesses make each ball tangible.
            polygon([(27, 62), (229, 62), (240, 116), (224, 135), (32, 135), (16, 116)], 0x383C38)
            polygon([(29, 64), (227, 64), (237, 115), (222, 132), (34, 132), (19, 115)], 0xD0A450)
            polygon([(33, 68), (223, 68), (232, 113), (24, 113)], 0xF0D88C)
            polygon([(38, 72), (218, 72), (225, 108), (31, 108)], 0x606C60)
            polygon([(40, 74), (216, 74), (222, 105), (34, 105)], 0x96A890)
            box(26, 113, 204, 3, 0xF8E4A0)
            box(34, 119, 188, 9, 0xBC9044)
            box(36, 129, 184, 2, 0x886C38)
            for x in [48, 196] {
                box(x, 59, 12, 10, 0x504C38)
                box(x + 2, 60, 8, 8, 0xF0D88C)
                box(x + 2, 64, 8, 1, 0xA88848)
                box(x, 114, 12, 12, 0x504C38)
                box(x + 2, 115, 8, 9, 0xE8D088)
                box(x + 4, 118, 4, 3, 0x886C48)
            }
            box(108, 122, 40, 4, 0x685838)
            box(111, 122, 34, 2, 0xF0D88C)
            for index in 0..<3 {
                let center = 70 + index * 58
                let motion = StarterBallMotion.frame(elapsed: elapsed, selected: selected == index, reducedMotion: reducedMotion)
                box(center - 19, 91, 38, 10, 0x687C68)
                box(center - 15, 89, 30, 14, 0x687C68)
                box(center - 12, 96, 24, 5, 0x485C50)
                drawBall(context: &context, x: center, y: 85 - Int(motion.lift), tilt: motion.tilt)
                if selected == index {
                    // Stepped red selector, visible even when motion is disabled.
                    box(center - 6, 53, 12, 3, 0x383C38)
                    box(center - 5, 54, 10, 3, 0xF85848)
                    box(center - 4, 57, 8, 2, 0x383C38)
                    box(center - 3, 57, 6, 2, 0xF85848)
                    box(center - 2, 59, 4, 2, 0x383C38)
                    box(center - 1, 59, 2, 2, 0xF85848)
                }
            }
        }
        .frame(width: 512, height: 284)
        .accessibilityHidden(true)
    }

    private func drawBall(context: inout GraphicsContext, x: Int, y: Int, tilt: Double) {
        let angle = tilt * .pi / 180
        for row in -15...15 {
            for column in -15...15 {
                let distance = column * column + row * row
                guard distance <= 225 else { continue }
                let u = Double(column) * cos(angle) + Double(row) * sin(angle)
                let v = -Double(column) * sin(angle) + Double(row) * cos(angle)
                let shade: UInt32
                if distance > 190 { shade = 0x303838 }
                else if u * u + v * v < 20 { shade = u * u + v * v < 8 ? 0xFFFFFF : 0x303838 }
                else if abs(v) < 2 { shade = 0x303838 }
                else if v < 0 {
                    shade = u < -3 && v < -6 ? 0xFFB0A0 : (u > 7 ? 0xB83838 : 0xF85848)
                } else { shade = u > 5 || v > 10 ? 0xB0C0B8 : 0xF8F8E8 }
                let color = Color(red: Double((shade >> 16) & 255) / 255, green: Double((shade >> 8) & 255) / 255, blue: Double(shade & 255) / 255)
                context.fill(Path(CGRect(x: x + column, y: y + row, width: 1, height: 1)), with: .color(color))
            }
        }
    }
}
