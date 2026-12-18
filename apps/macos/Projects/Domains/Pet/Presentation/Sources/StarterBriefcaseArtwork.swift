import SwiftUI

/// Authored fixed-view pixel artwork, not an imported Nintendo model or frame.
struct StarterBriefcaseArtwork: View {
    var selected: Int
    var elapsed: TimeInterval
    var reducedMotion: Bool
    var showsBackdrop = true

    static let ballCenters: [CGPoint] = [CGPoint(x: 78, y: 96), CGPoint(x: 128, y: 118), CGPoint(x: 180, y: 94)]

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
            if showsBackdrop {
                box(0, 0, 256, 142, 0x193B30)
                box(0, 0, 256, 37, 0x173D16)
                polygon([(27, 112), (39, 101), (43, 108), (53, 93), (66, 111),
                         (194, 108), (208, 96), (214, 110), (228, 105), (239, 142), (17, 142)], 0x76985D)
            }
            // Upright leather-lined lid: a deep inset, warm brass bevel and silver clasps.
            polygon([(48, 8), (208, 8), (216, 16), (203, 78), (54, 78), (40, 16)], 0x514125)
            polygon([(49, 9), (207, 9), (213, 16), (201, 76), (56, 76), (43, 16)], 0xB29545)
            polygon([(49, 10), (207, 10), (210, 14), (46, 14)], 0xF3D98A)
            polygon([(46, 16), (209, 16), (198, 72), (59, 72)], 0x352420)
            polygon([(51, 18), (204, 18), (195, 68), (62, 68)], 0x59332C)
            polygon([(55, 20), (201, 20), (193, 65), (64, 65)], 0x693D33)
            polygon([(58, 23), (198, 23), (191, 62), (66, 62)], 0x714438)
            polygon([(47, 16), (52, 20), (62, 68), (59, 72)], 0x42261F)
            polygon([(62, 68), (195, 68), (198, 72), (59, 72)], 0x97624C)
            box(89, 39, 78, 23, 0x4C2A24)
            box(92, 41, 72, 18, 0x62382E)
            for x in stride(from: 94, through: 158, by: 9) {
                box(x, 43, 5, 14, 0x774B3B)
                box(x, 43, 2, 12, 0x8A5944)
                box(x + 5, 44, 2, 14, 0x512E26)
                box(x, 42, 4, 2, 0x9E7052)
            }
            for x in [54, 190] {
                polygon([(x, 9), (x + 2, 5), (x + 10, 4), (x + 15, 8), (x + 15, 10)], 0x68716A)
                box(x + 3, 6, 8, 2, 0xE8EBDC)
                box(x + 1, 9, 13, 2, 0x919C8D)
            }
            // Open lower shell, with taller rear walls and a foreshortened floor.
            polygon([(54, 77), (203, 77), (230, 132), (224, 141), (28, 141), (24, 132)], 0x59472B)
            polygon([(55, 78), (201, 78), (226, 131), (28, 131)], 0xD1B463)
            polygon([(57, 81), (199, 81), (219, 127), (35, 127)], 0x774438)
            polygon([(60, 83), (196, 83), (211, 119), (43, 119)], 0x4C302B)
            polygon([(64, 93), (192, 93), (207, 125), (47, 125)], 0x857D79)
            polygon([(60, 83), (64, 93), (47, 125), (35, 127)], 0x61382D)
            polygon([(196, 83), (192, 93), (207, 125), (219, 127)], 0x59332B)
            // Packed cloth, folded map, and teal field notebook from the reference composition.
            polygon([(62, 96), (118, 96), (111, 109), (55, 109)], 0xA3B9B7)
            for x in [70, 89, 108] {
                polygon([(x, 97), (x + 9, 97), (x + 5, 108), (x - 4, 108)], 0x478AA8)
            }
            polygon([(59, 111), (116, 110), (126, 127), (47, 127)], 0x676082)
            polygon([(61, 112), (112, 112), (119, 124), (53, 124)], 0x8A81A2)
            polygon([(122, 95), (175, 96), (186, 122), (116, 122)], 0xC0C5B7)
            for y in [99, 103, 107, 111] { box(128, y, 31, 1, 0x909E97) }
            polygon([(170, 99), (202, 108), (211, 126), (157, 127)], 0x315978)
            polygon([(166, 98), (200, 106), (181, 128), (144, 120)], 0x28565C)
            polygon([(165, 96), (199, 104), (180, 124), (144, 116)], 0x468084)
            polygon([(163, 98), (195, 105), (179, 120), (148, 114)], 0x548F91)
            polygon([(172, 102), (184, 105), (181, 108), (169, 105)], 0xC3D6CC)
            polygon([(151, 112), (180, 119), (179, 121), (149, 114)], 0x30646A)
            box(31, 130, 191, 3, 0xF2DA8B)
            polygon([(30, 134), (224, 134), (221, 139), (33, 139)], 0xA98B45)
            box(34, 134, 185, 2, 0xD2B566)
            // Back-row balls precede the foreground ball for correct depth ordering.
            for index in [0, 2, 1] {
                let center = Int(Self.ballCenters[index].x)
                let baseline = Int(Self.ballCenters[index].y)
                let motion = StarterBallMotion.frame(elapsed: elapsed, selected: selected == index, reducedMotion: reducedMotion)
                let inset = Int(motion.lift / 2)
                box(center - 10 + inset, baseline + 10, 23 - inset * 2, 4, 0x42504A)
                box(center - 6 + inset, baseline + 9, 16 - inset * 2, 6, 0x31433D)
                var ballContext = context
                ballContext.translateBy(x: CGFloat(center), y: CGFloat(baseline) - motion.lift)
                Self.drawBall(context: &ballContext, x: 0, y: 0, tilt: motion.tilt)
                if selected == index {
                    let tip = baseline - 19
                    polygon([(center - 5, tip - 5), (center + 5, tip - 5), (center + 5, tip - 2),
                             (center + 1, tip + 2), (center - 1, tip + 2), (center - 5, tip - 2)], 0x352420)
                    box(center - 4, tip - 4, 8, 2, 0xFFE59B)
                    box(center - 2, tip - 2, 4, 2, 0xF4C765)
                }
            }
        }
        .frame(width: 512, height: 284)
        .accessibilityHidden(true)
    }

    /// A 25-pixel shaded ball centred on (x, y), in the context's logical pixels (also drawn by the case scene).
    static func drawBall(context: inout GraphicsContext, x: Int, y: Int, tilt: Double) {
        let angle = tilt * .pi / 180
        for row in -12...12 {
            for column in -12...12 {
                let distance = Double(column * column + row * row) * 225 / 144
                guard distance <= 225 else { continue }
                let u = (Double(column) * cos(angle) + Double(row) * sin(angle)) * 1.25
                let v = (-Double(column) * sin(angle) + Double(row) * cos(angle)) * 1.25
                // Quantized Lambert lighting keeps a spherical volume on the pixel grid.
                let z = sqrt(max(0, 1 - Double(distance) / 225))
                let light = max(0, -0.45 * Double(column) / 12 - 0.55 * Double(row) / 12 + 0.7 * z)
                let reds: [UInt32] = [0x762E38, 0xAE3540, 0xDA4245, 0xF66058, 0xFF9180]
                let whites: [UInt32] = [0x657C80, 0x98ACA5, 0xC8D5BF, 0xEDF0D6, 0xFFFFEC]
                let band = v - 3.5 * z
                let buttonDistance = u * u + (v - 3.5) * (v - 3.5)
                let shade: UInt32
                if distance > 200 {
                    shade = column < 0 && row < 0 ? 0x63726A : 0x263C3D
                } else if buttonDistance < 25 {
                    if buttonDistance > 14 { shade = 0x293E40 }
                    else if buttonDistance > 7 { shade = v < 3.5 ? 0xFFFFFF : 0x91AAA7 }
                    else { shade = 0xE8F6E7 }
                } else if abs(band) < 1.7 {
                    shade = light > 0.7 ? 0x536A69 : 0x293E40
                } else if (column + 4) * (column + 4) + (row + 6) * (row + 6) < 5 {
                    shade = 0xFFF1D7
                } else {
                    let level = min(4, Int(light * 5))
                    shade = band < 0 ? reds[level] : whites[level]
                }
                let color = Color(red: Double((shade >> 16) & 255) / 255, green: Double((shade >> 8) & 255) / 255, blue: Double(shade & 255) / 255)
                context.fill(Path(CGRect(x: x + column, y: y + row, width: 1, height: 1)), with: .color(color))
            }
        }
    }
}
